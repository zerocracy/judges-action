# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/github_graph'
require 'fbe/if_absent'
require 'fbe/iterate'
require 'fbe/octo'
require 'fbe/tombstone'
require 'fbe/who'
require 'tago'
require_relative '../../lib/approval'
require_relative '../../lib/fill_fact'
require_relative '../../lib/pull_request'
require_relative '../../lib/ref'
require_relative '../../lib/supervision'
require_relative '../../lib/twice'

Fbe.iterate do
  as 'events_were_scanned'
  by '(plus 0 $before)'
  def self.skip(json)
    $loog.debug(
      "Event ##{json[:id]} (#{json[:type]}) in #{json[:repo][:name]} " \
      "ignored (#{Time.parse(json[:created_at].iso8601).ago} ago)"
    )
    raise(Factbase::Rollback)
  end

  def self.tag(fact, repo)
    tag = fact&.all_properties&.include?('tag') ? fact.tag : nil
    if tag.nil? && fact&.all_properties&.include?('release')
      tag =
        begin
          Fbe.octo.release("repos/#{repo}/releases/#{fact.release}").fetch(:tag_name, nil)
        rescue Octokit::NotFound, Octokit::Deprecated => e
          $loog.info("Release ##{fact.release} not found in #{repo}: #{e.message}")
          nil
        rescue Octokit::Forbidden => e
          $loog.warn(
            "[#{$judge}] Access forbidden to release ##{fact.release} in #{repo} " \
            "(transient, will retry next cycle): #{e.class}: #{e.message}"
          )
          yield if block_given?
          nil
        end
      $loog.debug("The release ##{fact.release} has this tag: #{tag.inspect}")
    end
    tag
  end

  def self.previous(fact)
    Fbe.fb.query(
      "(and (eq where 'github') (eq repository #{fact.repository}) " \
      "(eq what '#{fact.what}') (lt when #{fact.when.utc.iso8601}))"
    ).each.max_by(&:when)
  end

  def self.contributors(fact, repo, since, compared)
    list = Set.new
    base = compared&.[](:base_commit)
    if since || (
      base && %w[ahead identical].include?(compared[:status]) &&
        compared[:commits].is_a?(Array) && compared[:commits].size == compared[:total_commits]
    )
      root = base&.dig(:author, :id)
      list << root if !since && root
      (compared || {}).fetch(:commits, []).each do |commit|
        author = commit.dig(:author, :id)
        list << author if author
      end
    else
      allcontributors(repo).each do |contributor|
        list << contributor[:id] unless contributor[:id].nil?
      end
    end
    $loog.debug("The repository ##{fact.repository} has #{list.count} contributors")
    list.to_a
  end

  def self.info(fact, json)
    return {} if json.nil?
    info = { commits: json[:total_commits], hoc: json[:files].sum { |f| f[:changes] } }
    last = json[:commits].last
    info[:last_commit] = last[:sha] unless last.nil?
    $loog.debug("The repository ##{fact.repository} has this: #{info.inspect}")
    info
  end

  def self.reviewed(repo, pull, payload)
    approved = payload.dig(:review, :commit_id)
    base = payload.dig(:pull_request, :base, :sha)
    head = pull.dig(:head, :sha)
    target = pull.dig(:base, :sha)
    unverified = base && approved && (!head || !target)
    unless unverified || (approved && head && approved != head) || (base && target && base != target)
      return {
        hoc: (pull[:additions] || 0) + (pull[:deletions] || 0), commits: pull[:commits], files: pull[:changed_files]
      }.compact
    end
    return {} unless base && approved
    diff = comparison(repo, base, approved) { return :deferred }
    return {} unless diff
    sizes = { commits: diff[:total_commits] }.compact
    files = diff[:files]
    return sizes unless files && files.size < 300
    sizes[:files] = files.size
    sizes[:hoc] = files.sum { |file| file[:changes] } if files.all? { |file| file[:changes] }
    sizes
  end

  def self.comparison(repo, since, tag)
    Fbe.octo.compare(repo, Jp.ref(since), Jp.ref(tag))
  rescue Octokit::NotFound, Octokit::Deprecated => e
    $loog.info("Compare API failed for #{repo} between #{since} and #{tag}: #{e.message}")
    nil
  rescue Octokit::Forbidden => e
    $loog.warn(
      "[#{$judge}] Access forbidden to compare #{repo} between #{since} and #{tag} " \
      "(transient, will retry next cycle): #{e.class}: #{e.message}"
    )
    yield if block_given?
    nil
  rescue Octokit::Conflict => e
    $loog.warn(
      "[#{$judge}] Compare API conflict for #{repo} between #{since} and #{tag} " \
      "(transient, will retry next cycle): #{e.class}: #{e.message}"
    )
    yield if block_given?
    nil
  end

  def self.allcontributors(repo)
    list = Fbe.octo.contributors(repo)
    list.is_a?(Array) ? list : []
  rescue Octokit::NotFound, Octokit::Deprecated => e
    $loog.info("Contributors API failed for #{repo}: #{e.message}")
    []
  rescue Octokit::Forbidden => e
    $loog.warn(
      "[#{$judge}] Access forbidden to contributors in #{repo} " \
      "(transient, will retry next cycle): #{e.class}: #{e.message}"
    )
    []
  end

  def self.earliest(repo)
    last =
      Fbe.octo.with_disable_auto_paginate do |octo|
        page = octo.commits(repo, per_page: 1)
        rel = octo.last_response.rels[:last]
        page = rel.get.data unless rel.nil?
        page.last
      end
    if last.nil?
      $loog.info("No commits found in #{repo}")
    else
      $loog.debug("The repo ##{repo} has this last commit: #{last}")
    end
    last
  rescue Octokit::NotFound, Octokit::Deprecated, Octokit::Conflict => e
    $loog.info("Commits not found for #{repo}: #{e.message}")
    nil
  rescue Octokit::Forbidden => e
    $loog.warn(
      "[#{$judge}] Access forbidden to commits for #{repo} " \
      "(transient, will retry next cycle): #{e.class}: #{e.message}"
    )
    nil
  end

  def self.seen?(fact)
    Fbe.fb.query(
      "(and
        (eq repository #{fact.repository})
        (eq issue #{fact.issue})
        (eq what '#{fact.what}')
        (not (eq event_id #{fact.event_id}))
        (eq where 'github'))"
    ).each.any?
  end

  def self.fill(fact, json, names)
    published = json.dig(:payload, :release, :published_at) if json[:type] == 'ReleaseEvent'
    if json[:type] == 'IssuesEvent' && json.dig(:payload, :action) == 'closed'
      closed = json.dig(:payload, :issue, :closed_at)
    end
    timestamp = published || closed || Time.parse(json[:created_at].iso8601)
    fact.when = timestamp unless json[:type] == 'PullRequestEvent' && json.dig(:payload, :action) == 'closed'
    fact.event_type = json[:type]
    fact.repository = Integer(json[:repo][:id])
    who = json.dig(:payload, :release, :author, :id) || json.dig(:actor, :id)
    fact.who = Integer(who) unless who.nil?
    begin
      rname = names[fact.repository] ||= Fbe.octo.repo_name_by_id(fact.repository)
    rescue Octokit::NotFound, Octokit::Deprecated => e
      $loog.info("Repository ##{fact.repository} not found by ID: #{e.message}")
      skip(json)
    rescue Octokit::Forbidden => e
      $loog.warn(
        "[#{$judge}] Access forbidden to repo name for ##{fact.repository} " \
        "(transient, will retry next cycle): #{e.class}: #{e.message}"
      )
      raise
    end
    case json[:type]
    when 'PushEvent'
      fact.what = 'git-was-pushed'
      fact.push_id = json[:payload][:push_id]
      fact.ref = json[:payload][:ref]
      fact.commit = json[:payload][:head]
      repo =
        begin
          Fbe.octo.repository(rname)
        rescue Octokit::NotFound, Octokit::Deprecated => e
          $loog.info("Repository #{rname} not found: #{e.message}")
          skip(json)
        rescue Octokit::Forbidden => e
          $loog.warn(
            "[#{$judge}] Access forbidden to #{rname} " \
            "(transient, will retry next cycle): #{e.class}: #{e.message}"
          )
          raise
        end
      fact.default_branch = repo[:default_branch]
      fact.to_master = fact.default_branch == fact.ref.sub('refs/heads/', '') ? 1 : 0
      fact.by_owner = 1 if repo.dig(:owner, :id) == fact.who
      if fact.to_master.zero?
        $loog.debug("Push #{fact.commit} to non-default branch #{fact.default_branch.inspect}, ignoring it")
        skip(json)
      end
      pulls =
        begin
          Fbe.octo.commit_pulls(rname, fact.commit)
        rescue Octokit::NotFound, Octokit::Deprecated => e
          $loog.info("Commit pulls not found for #{rname}@#{fact.commit}: #{e.message}")
          []
        rescue Octokit::Forbidden => e
          $loog.warn(
            "[#{$judge}] Access forbidden to commit pulls in #{rname} " \
            "(transient, will retry next cycle): #{e.class}: #{e.message}"
          )
          raise
        end
      unless pulls.empty?
        $loog.debug("Push #{fact.commit} inside #{pulls.size} pull request(s), ignoring it")
        skip(json)
      end
      fact.details =
        "A new Git push ##{json[:payload][:push_id]} has arrived to #{rname}, " \
        "made by #{Fbe.who(fact)} (default branch is #{fact.default_branch.inspect}), " \
        'not associated with any pull request.'
      $loog.debug("New PushEvent ##{json[:payload][:push_id]} recorded")
    when 'PullRequestEvent'
      fact.issue = json.dig(:payload, :pull_request, :number)
      ticket = "#{rname}##{fact.issue}"
      case json[:payload][:action]
      when 'opened'
        fact.what = 'pull-was-opened'
        pull = json[:payload][:pull_request]
        fact.branch = pull.dig(:head, :ref)
        Jp.fill_fact_by_hash(
          fact,
          {
            head_sha: pull.dig(:head, :sha), base_branch: pull.dig(:base, :ref), base_sha: pull.dig(:base, :sha)
          }.compact
        )
        fact.details = "The pull request #{ticket} has been opened by #{Fbe.who(fact)}."
        $loog.debug("New PR #{ticket} opened by #{Fbe.who(fact)}")
      when 'closed'
        pl =
          begin
            Fbe.octo.pull_request(rname, fact.issue)
          rescue Octokit::NotFound, Octokit::Deprecated => e
            $loog.info("The pull request ##{fact.issue} doesn't exist in #{rname}: #{e.message}")
            nil
          rescue Octokit::Forbidden => e
            $loog.warn(
              "[#{$judge}] Access forbidden to pull ##{fact.issue} in #{rname} " \
              "(transient, will retry next cycle): #{e.class}: #{e.message}"
            )
            nil
          end
        skip(json) if pl.nil?
        fact.when = pl[:merged_at] || pl[:closed_at] || timestamp
        fact.what = "pull-was-#{pl[:merged_at].nil? ? 'closed' : 'merged'}"
        skip(json) if seen?(fact)
        fact.hoc = (pl[:additions] || 0) + (pl[:deletions] || 0)
        fact.files = pl[:changed_files] unless pl[:changed_files].nil?
        Jp.fill_fact_by_hash(fact, Jp.comments_info(pl, repo: rname))
        Jp.fill_fact_by_hash(fact, Jp.fetch_workflows(pl, repo: rname))
        fact.branch = pl[:head][:ref]
        reviews =
          begin
            Fbe.octo.pull_request_reviews(rname, fact.issue)
          rescue Octokit::NotFound, Octokit::Deprecated => e
            $loog.info("The pull request ##{fact.issue} doesn't exist in #{rname}: #{e.message}")
            []
          rescue Octokit::Forbidden => e
            $loog.warn(
              "[#{$judge}] Access forbidden to reviews for pull ##{fact.issue} in #{rname} " \
              "(transient, will retry next cycle): #{e.class}: #{e.message}"
            )
            []
          end
        author = pl.dig(:user, :id)
        review = Jp.approval(reviews, pl[:closed_at], author)
        fact.review = review[:submitted_at] if review
        fact.suggestions = Jp.count_suggestions(rname, fact.issue, author) if author
        fact.details =
          "The pull request #{ticket} " \
          "has been #{json[:payload][:action]} by #{Fbe.who(fact)}, " \
          "with #{fact.hoc} HoC and #{fact.comments} comments."
        $loog.debug("PR #{ticket} closed by #{Fbe.who(fact)}")
      when 'reopened'
        Fbe.fb.query(
          "(and
            (eq where 'github')
            (eq repository #{fact.repository})
            (eq issue #{fact.issue})
            (eq what 'pull-was-closed'))"
        ).delete!
        $loog.info("The pull #{ticket} was reopened, its closure is forgotten")
        skip(json)
      else
        skip(json)
      end
    when 'PullRequestReviewEvent'
      fact.issue = json.dig(:payload, :pull_request, :number)
      ticket = "#{rname}##{fact.issue}"
      case json[:payload][:action]
      when 'created'
        skip(json) unless json.dig(:payload, :review, :state) == 'approved'
        if Fbe.fb.query(
          "(and (eq repository #{fact.repository}) " \
          '(eq what "pull-was-reviewed") ' \
          "(eq who #{fact.who}) " \
          "(eq issue #{fact.issue}))"
        ).each.any?
          skip(json)
        end
        pull =
          begin
            Fbe.octo.pull_request(rname, fact.issue)
          rescue Octokit::NotFound, Octokit::Deprecated => e
            $loog.warn("The pull request ##{fact.issue} doesn't exist in #{rname}: #{e.message}")
            skip(json)
          rescue Octokit::Forbidden => e
            $loog.warn(
              "[#{$judge}] Access forbidden to pull ##{fact.issue} in #{rname} " \
              "(transient, will retry next cycle): #{e.class}: #{e.message}"
            )
            skip(json)
          end
        skip(json) if pull.dig(:user, :id)&.then { |id| Integer(id) } == fact.who
        fact.what = 'pull-was-reviewed'
        approved = json.dig(:payload, :review, :commit_id)
        fact.commit = approved if approved
        sizes = reviewed(rname, pull, json[:payload])
        return :deferred if sizes == :deferred
        Jp.fill_fact_by_hash(fact, sizes)
        fact.comments = (pull[:comments] || 0) + (pull[:review_comments] || 0)
        fact.review_comments = pull[:review_comments] unless pull[:review_comments].nil?
        hoc = "#{sizes[:hoc]} HoC and " if sizes[:hoc]
        fact.details =
          "The pull request #{ticket} " \
          "has been reviewed by #{Fbe.who(fact)} " \
          "with #{hoc}#{fact.comments} comments."
        $loog.debug("PR #{ticket} was reviewed by #{Fbe.who(fact)}")
      else
        skip(json)
      end
    when 'IssuesEvent'
      fact.issue = json[:payload][:issue][:number]
      ticket = "#{rname}##{fact.issue}"
      case json[:payload][:action]
      when 'closed'
        fact.what = 'issue-was-closed'
        fact.details = "The issue #{ticket} has been closed by #{Fbe.who(fact)}."
        $loog.debug("Issue #{ticket} closed by #{Fbe.who(fact)}")
      when 'opened'
        fact.what = 'issue-was-opened'
        fact.details = "The issue #{ticket} has been opened by #{Fbe.who(fact)}."
        $loog.debug("Issue #{ticket} opened by #{Fbe.who(fact)}")
      else
        skip(json)
      end
      skip(json) if seen?(fact)
    when 'IssueCommentEvent'
      skip(json)
      fact.issue = json[:payload][:issue][:number]
      ticket = "#{rname}##{fact.issue}"
      case json[:payload][:action]
      when 'created'
        fact.what = 'comment-was-posted'
        fact.comment_id = json[:payload][:comment][:id]
        fact.comment_body = json[:payload][:comment][:body]
        fact.who = json[:payload][:comment][:user][:id]
        fact.details =
          "A new comment ##{json[:payload][:comment][:id]} has been posted " \
          "to #{ticket} by #{Fbe.who(fact)}."
        $loog.debug("Issue comment posted to #{ticket} by #{Fbe.who(fact)}")
      else
        skip(json)
      end
    when 'ReleaseEvent'
      fact.release = json[:payload][:release][:id]
      fact.tag = json[:payload][:release][:tag_name]
      case json[:payload][:action]
      when 'published'
        fact.what = 'release-published'
        since = tag(previous(fact), rname) { return :deferred }
        base = since || earliest(rname)&.[](:sha)
        compared = comparison(rname, base, fact.tag)
        contributors(fact, rname, since, compared).each { |c| fact.contributors = c }
        Jp.fill_fact_by_hash(fact, info(fact, compared))
        fact.details =
          "A new release #{json[:payload][:release][:name].inspect} has been published " \
          "in #{rname} by #{Fbe.who(fact)}."
        $loog.debug("Release published by #{Fbe.who(fact)}")
      else
        skip(json)
      end
    when 'CreateEvent'
      case json[:payload][:ref_type]
      when 'tag'
        fact.what = 'tag-was-created'
        fact.tag = json[:payload][:ref]
        fact.details = "A new tag #{fact.tag.inspect} has been created in #{rname} by #{Fbe.who(fact)}."
        $loog.debug("Tag #{fact.tag.inspect} created by #{Fbe.who(fact)}")
      else
        skip(json)
      end
    else
      skip(json)
    end
  rescue Octokit::Forbidden => e
    ref = rname || "##{json[:repo][:id]}"
    if $global[:forbidden_repos]&.include?(ref)
      $loog.warn(
        "[#{$judge}] Access forbidden to #{ref} " \
        "(transient, will retry next cycle): #{e.class}: #{e.message}"
      )
    else
      $global[:forbidden_repos] ||= Set.new
      $global[:forbidden_repos] << ref
      who =
        begin
          "@#{Fbe.octo.user[:login]}"
        rescue Octokit::NotFound, Octokit::Deprecated, Octokit::Forbidden
          'You'
        end
      $loog.error("[#{$judge}] #{who} doesn't have access to the #{ref} repository, maybe it is private")
    end
    skip(json)
  end
  over do |repository, latest|
    begin
      rname = Fbe.octo.repo_name_by_id(repository)
    rescue Octokit::NotFound, Octokit::Deprecated => e
      $loog.info("Repository ##{repository} not found by ID: #{e.message}")
      next latest
    rescue Octokit::Forbidden => e
      $loog.warn(
        "[#{$judge}] Access forbidden to repo name for ##{repository} " \
        "(transient, will retry next cycle): #{e.class}: #{e.message}"
      )
      next latest
    end
    $loog.info("Starting to scan repository #{rname} (##{repository}), the latest event_id was ##{latest}...")
    id = nil
    total = 0
    detected = 0
    first = nil
    rstart = Time.now
    names = { repository => rname }
    uniques = {
      'issue-was-opened' => %w[where repository issue who],
      'issue-was-closed' => %w[where repository issue who],
      'pull-was-opened' => %w[where repository issue],
      'pull-was-closed' => %w[where repository issue who],
      'pull-was-merged' => %w[where repository issue who],
      'pull-was-reviewed' => %w[where repository issue who],
      'label-was-attached' => %w[where repository issue label],
      'type-was-attached' => %w[where repository issue type]
    }
    capped = false
    deferred = false
    catch(:done) do
      events =
        begin
          Fbe.octo.repository_events(repository)
        rescue Octokit::NotFound, Octokit::Deprecated => e
          $loog.info("Events not found for repository ##{repository}: #{e.message}")
          []
        rescue Octokit::Forbidden => e
          $loog.warn(
            "[#{$judge}] Access forbidden to events for repository ##{repository} " \
            "(transient, will retry next cycle): #{e.class}: #{e.message}"
          )
          []
        end
      events.each_with_index do |json, idx|
        Jp.supervision({ 'repo' => rname, 'json' => json.to_h }) do
          if !$options.max_events.nil? && idx >= $options.max_events
            $loog.debug("Already scanned #{idx} events in #{rname}, stop now")
            capped = true
            throw :done
          end
          total += 1
          id = Integer(json[:id])
          first = id if first.nil?
          if id <= latest
            $loog.debug(
              "The event_id ##{id} (no.#{idx}) is not larger than ##{latest}, " \
              "good stop in #{json[:repo][:name]}"
            )
            throw :done
          end
          Fbe.fb.txn do |fbt|
            f =
              Fbe.if_absent(fb: fbt) do |n|
                n.event_id = Integer(json[:id])
                n.where = 'github'
              end
            if f.nil?
              $loog.debug("The event ##{id} just detected is already in the factbase")
              next
            end
            if fill(f, json, names) == :deferred
              deferred = true
              throw :rollback
            end
            uniques.each { |w, ff| throw :rollback if Jp.twice?(fbt, f, w, ff) }
            if f['issue']
              throw :rollback unless Fbe.fb.query(
                "(and
                  (eq where '#{f.where}')
                  (eq repository #{f.repository})
                  (eq issue #{f.issue})
                  (exists done))"
              ).each.none?
              throw :rollback if Fbe::Tombstone.new.has?(f.where, f.repository, f.issue)
            end
            $loog.info("Detected new event_id ##{id} (no.#{idx}) in #{json[:repo][:name]}: #{json[:type]}")
            detected += 1
          end
          throw :done if deferred
        end
      end
    end
    $loog.info("In #{rname}, detected #{detected} events out of #{total} scanned in #{rstart.ago}")
    next latest if deferred
    if id.nil?
      $loog.info("No events found in #{rname} in #{rstart.ago}, the latest event_id remains ##{latest}")
      latest
    elsif !capped && (id <= latest || latest.zero?)
      $loog.info("Finished scanning #{rname} correctly in #{rstart.ago}, next time will scan until ##{first}")
      first
    else
      $loog.info("Finished scanning #{rname} correctly in #{rstart.ago}, next time will scan until ##{id}")
      id
    end
  end
end

Fbe.octo.print_trace!
