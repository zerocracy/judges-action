# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/github_graph'
require 'fbe/octo'
require_relative 'humans'
require_relative 'jp'

# @todo #2352:30min Forbidden is still swallowed as zero for reactions, resolved threads, runs and reviews

def Jp.comments_info(pr, repo: nil)
  repo = pr.dig(:base, :repo, :full_name) if repo.nil?
  return {} if repo.nil?
  ccomments =
    begin
      Fbe.octo.pull_request_comments(repo, pr[:number]).tap { |items| yield(items) if block_given? }
    rescue Octokit::NotFound, Octokit::Deprecated => e
      $loog.info("PR comments not found for #{repo}##{pr[:number]}: #{e.message}")
      []
    rescue Octokit::Forbidden => e
      $loog.warn(
        "[#{$judge}] Access forbidden to PR comments for #{repo}##{pr[:number]} " \
        "(transient, will retry next cycle): #{e.class}: #{e.message}"
      )
      raise
    end
  icomments =
    begin
      Fbe.octo.issue_comments(repo, pr[:number])
    rescue Octokit::NotFound, Octokit::Deprecated => e
      $loog.info("Issue comments not found for #{repo}##{pr[:number]}: #{e.message}")
      []
    rescue Octokit::Forbidden => e
      $loog.warn(
        "[#{$judge}] Access forbidden to issue comments for #{repo}##{pr[:number]} " \
        "(transient, will retry next cycle): #{e.class}: #{e.message}"
      )
      raise
    end
  ccomments = Jp.human_comments(ccomments)
  icomments = Jp.human_comments(icomments)
  org, rname = repo.split('/')
  uid = pr.dig(:user, :id)
  comments = ccomments + icomments
  authored = uid.nil? ? 0 : comments.count { |comment| comment.dig(:user, :id) == uid }
  {
    comments: comments.size,
    comments_to_code: ccomments.count,
    comments_by_author: authored,
    comments_by_reviewers: uid.nil? ? 0 : comments.size - authored,
    comments_appreciated: Jp.count_appreciated_comments(pr, icomments, ccomments, repo:),
    comments_resolved:
      begin
        if Fbe.github_graph
          total = 0
          cursor = nil
          seen = Set.new
          loop do
            data = Fbe.github_graph.query(
              <<~GRAPHQL
                {
                  repository(owner: "#{org}", name: "#{rname}") {
                    pullRequest(number: #{pr[:number]}) {
                      reviewThreads(first: 100#{%(, after: "#{cursor}") if cursor}) {
                        pageInfo {
                          hasNextPage
                          endCursor
                        }
                        nodes {
                          isResolved
                        }
                      }
                    }
                  }
                }
              GRAPHQL
            )&.to_h&.dig('repository', 'pullRequest', 'reviewThreads')
            break if data.nil? || data['nodes'].nil?
            cursor = data.dig('pageInfo', 'endCursor')
            break if cursor && !seen.add?(cursor)
            total += data['nodes'].count { |n| n['isResolved'] }
            break unless cursor && data.dig('pageInfo', 'hasNextPage')
          end
          total
        else
          0
        end
      rescue GraphQL::Client::Error, Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Resolved conversations not available for #{repo}##{pr[:number]}: #{e.message}")
        0
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to resolved conversations for #{repo}##{pr[:number]} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        0
      end
  }
end

Jp::APPRECIATIONS = %w[+1 heart hooray laugh rocket].freeze

def Jp.appreciated?(reaction, comment)
  return false if reaction.dig(:user, :id) == comment.dig(:user, :id)
  Jp::APPRECIATIONS.include?(reaction[:content].to_s)
end

def Jp.count_appreciated_comments(pr, issue_comments, code_comments, repo: nil)
  repo = pr.dig(:base, :repo, :full_name) if repo.nil?
  issue_comments.sum do |comment|
    Fbe.octo.issue_comment_reactions(repo, comment[:id])
      .count { |reaction| Jp.appreciated?(reaction, comment) }
  rescue Octokit::NotFound, Octokit::Deprecated => e
    $loog.info("Issue comment ##{comment[:id]} reactions don't exist in #{repo}: #{e.message}")
    0
  rescue Octokit::Forbidden => e
    $loog.warn(
      "Access forbidden to issue comment ##{comment[:id]} reactions in #{repo} " \
      "(transient, will retry next cycle): #{e.class}: #{e.message}"
    )
    0
  end + code_comments.sum do |comment|
    Fbe.octo.pull_request_review_comment_reactions(repo, comment[:id])
      .count { |reaction| Jp.appreciated?(reaction, comment) }
  rescue Octokit::NotFound, Octokit::Deprecated => e
    $loog.info("Code comment ##{comment[:id]} reactions don't exist in #{repo}: #{e.message}")
    0
  rescue Octokit::Forbidden => e
    $loog.warn(
      "Access forbidden to code comment ##{comment[:id]} reactions in #{repo} " \
      "(transient, will retry next cycle): #{e.class}: #{e.message}"
    )
    0
  end
end

def Jp.workflows(pr, repo)
  sha = pr.dig(:head, :sha)
  branch = pr.dig(:head, :ref)
  source = pr.dig(:head, :repo, :id)
  return unless sha && branch && source && pr[:number]
  listing = Fbe.octo.repository_workflow_runs(repo, event: 'pull_request', head_sha: sha)
  rows = listing[:workflow_runs] if listing.respond_to?(:to_hash)
  return unless rows.is_a?(Array) && rows.all? { |run| run.respond_to?(:to_hash) && run[:id] && run[:head_sha] == sha }
  runs = rows.uniq { |run| run[:id] }
  return unless runs.size == listing[:total_count]
  runs.select do |run|
    next true if run[:pull_requests]&.any? { |pull| pull[:number] }
    origin = run.dig(:head_repository, :id)
    break unless origin && run[:head_branch]
    next false unless origin == source && run[:head_branch] == branch
    stamp = run[:created_at]
    break if !stamp && (pr[:created_at] || pr[:closed_at])
    next false if pr[:created_at] && stamp < pr[:created_at]
    next false if pr[:closed_at] && stamp > pr[:closed_at]
    true
  end
rescue Octokit::NotFound, Octokit::Deprecated, Octokit::UnprocessableEntity, Octokit::ServerError,
  Faraday::ConnectionFailed, Faraday::TimeoutError => e
  $loog.info("Cannot list workflows for #{repo}@#{sha}, trying checks: #{e.message}")
  nil
end

def Jp.fetch_workflows(pr, repo: nil)
  succeeded = 0
  failed = 0
  repo = pr.dig(:base, :repo, :full_name) if repo.nil?
  return {} if repo.nil?
  listed = Jp.workflows(pr, repo)
  begin
    entries = listed ? {} : Fbe.octo.check_runs_for_ref(repo, pr.dig(:head, :sha))
  rescue Octokit::NotFound, Octokit::Deprecated => e
    $loog.info("Check runs not found for #{repo}@#{pr.dig(:head, :sha)}: #{e.message}")
    return { succeeded_builds: 0, failed_builds: 0 }
  rescue Octokit::Forbidden => e
    $loog.warn(
      "[#{$judge}] Access forbidden to check runs for #{repo}@#{pr.dig(:head, :sha)} " \
      "(transient, will retry next cycle): #{e.class}: #{e.message}"
    )
    raise
  end
  jobs = {}
  runs = {}
  (entries[:check_runs] || []).each do |run|
    next unless run.dig(:app, :slug) == 'github-actions'
    rid =
      jobs[run[:id]] ||=
        begin
          Fbe.octo.workflow_run_job(repo, run[:id])[:run_id]
        rescue Octokit::NotFound, Octokit::Deprecated => e
          $loog.info("Workflow run job not found for #{repo} job ##{run[:id]}: #{e.message}")
          nil
        rescue Octokit::Forbidden => e
          $loog.warn(
            "[#{$judge}] Access forbidden to workflow run job for #{repo} job ##{run[:id]} " \
            "(transient, will retry next cycle): #{e.class}: #{e.message}"
          )
          nil
        end
    next unless rid
    next if runs[rid]
    runs[rid] ||=
      begin
        Fbe.octo.workflow_run(repo, rid)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Workflow run not found for #{repo} run ##{rid}: #{e.message}")
        nil
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to workflow run for #{repo} run ##{rid} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        nil
      end
  end
  (listed || runs.values.compact).each do |workflow|
    linked = Array(workflow[:pull_requests]).filter_map { |pull| pull[:number] }
    next if pr[:number] && !linked.empty? && !linked.include?(pr[:number])
    next unless workflow[:event] == 'pull_request'
    case workflow[:conclusion]
    when 'success'
      succeeded += 1
    when nil, 'skipped'
      next
    else
      failed += 1
    end
  end
  { succeeded_builds: succeeded, failed_builds: failed }
end

def Jp.count_suggestions(repo, issue, author, reviews = nil, comments: nil)
  found =
    begin
      reviews || Fbe.octo.pull_request_reviews(repo, issue)
    rescue Octokit::NotFound, Octokit::Deprecated => e
      $loog.info("Pull request reviews not found for #{repo}##{issue}: #{e.message}")
      []
    rescue Octokit::Forbidden => e
      $loog.warn(
        "[#{$judge}] Access forbidden to pull request reviews for #{repo}##{issue} " \
        "(transient, will retry next cycle): #{e.class}: #{e.message}"
      )
      []
    end
  grouped = comments&.group_by { |comment| comment[:pull_request_review_id] }
  grouped = nil if grouped&.key?(nil)
  found.sum do |review|
    next 0 if review.dig(:user, :id) == author
    items =
      begin
        grouped ? grouped.fetch(review[:id], []) : Fbe.octo.pull_request_review_comments(repo, issue, review[:id])
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Review comments not found for #{repo}##{issue} review ##{review[:id]}: #{e.message}")
        []
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to review comments for #{repo}##{issue} review ##{review[:id]} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        []
      end
    items.count do |comment|
      comment.dig(:user, :id) != author && comment[:in_reply_to_id].nil? && Jp.suggests?(comment[:body])
    end
  end
end

def Jp.suggests?(body)
  fence = nil
  body.to_s.each_line do |line|
    match = line.chomp.match(/\A {0,3}(`{3,}|~{3,})(.*)\z/)
    next if match.nil?
    marker = match[1]
    info = match[2]
    if fence
      fence = nil if marker[0] == fence[0] && marker.length >= fence.length && info.strip.empty?
      next
    end
    next if marker.start_with?('`') && info.include?('`')
    return true if marker.start_with?('`') && info.lstrip.match?(/\Asuggestion(?::-\d+\+\d+)?(?:\s|\z)/i)
    fence = marker
  end
  false
end
