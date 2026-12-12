# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'faraday'
require 'fbe/conclude'
require 'fbe/delete'
require 'fbe/github_graph'
require 'fbe/issue'
require 'fbe/iterate'
require 'fbe/octo'
require 'fbe/overwrite'
require 'fbe/who'
require 'octokit'
require 'tago'
require_relative '../../lib/approval'
require_relative '../../lib/fill_fact'
require_relative '../../lib/issue_was_lost'
require_relative '../../lib/pull_request'

Fbe.iterate do
  as 'merges_were_scanned'
  sort_by 'issue'
  by "
    (and
      (eq repository $repository)
      (gt issue $before)
      (empty
        (and
          (eq repository $repository)
          (eq issue $issue)
          (eq what 'pull-was-closed')
          (eq where $where)))
      (empty
        (and
          (eq repository $repository)
          (eq issue $issue)
          (eq what 'pull-was-merged')
          (eq where $where)))
      (or
        (eq what 'pull-was-reviewed')
        (eq what 'pull-was-opened')
        (eq what 'code-was-contributed')
        (eq what 'code-was-reviewed')
        (eq what 'code-contribution-was-rewarded')
        (eq what 'code-review-was-rewarded'))
      (absent stale)
      (absent tombstone)
      (absent done)
      (eq where 'github')
      (unique repository issue))"
  repeats 50
  over do |repository, issue|
    repo =
      begin
        Fbe.octo.repo_name_by_id(repository)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Repository ##{repository} not found: #{e.message}")
        next issue
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to repository ##{repository} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        next issue
      rescue Octokit::Unauthorized => e
        $loog.error("[#{$judge}] Not authorized to fetch repository ##{repository}: #{e.class}: #{e.message}")
        next issue
      rescue Octokit::TooManyRequests, Octokit::ServerError,
        Net::OpenTimeout, Net::ReadTimeout, SocketError,
        Errno::ECONNRESET, Errno::ETIMEDOUT => e
        $loog.warn(
          "[#{$judge}] Transient error fetching repository ##{repository} " \
          "(will retry next cycle): #{e.class}: #{e.message}"
        )
        next issue
      end
    json =
      begin
        Fbe.octo.pull_request(repo, issue)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("The pull ##{issue} doesn't exist in #{repo}: #{e.message}")
        Jp.issue_was_lost('github', repository, issue)
        next issue
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to pull ##{issue} in #{repo} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        next issue
      rescue Octokit::Unauthorized => e
        $loog.error("[#{$judge}] Not authorized to fetch pull ##{issue} in #{repo}: #{e.class}: #{e.message}")
        next issue
      rescue Octokit::TooManyRequests, Octokit::ServerError,
        Faraday::TimeoutError, Faraday::ConnectionFailed => e
        $loog.warn(
          "[#{$judge}] Transient error fetching pull ##{issue} in #{repo} " \
          "(will retry next cycle): #{e.class}: #{e.message}"
        )
        next issue
      end
    unless json[:state] == 'closed'
      $loog.debug("Pull #{repo}##{issue} is not closed: #{json[:state].inspect}")
      next issue
    end
    actor =
      begin
        if json[:merged_at] && json.dig(:merged_by, :id)
          json[:merged_by]
        else
          Fbe.octo.issue(repo, issue)[:closed_by]
        end
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("The issue ##{issue} doesn't exist in #{repo}: #{e.message}")
        Jp.issue_was_lost('github', repository, issue)
        next issue
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to issue ##{issue} in #{repo} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        next issue
      rescue Octokit::Unauthorized => e
        $loog.error("[#{$judge}] Not authorized to fetch issue ##{issue} in #{repo}: #{e.class}: #{e.message}")
        next issue
      rescue Octokit::TooManyRequests, Octokit::ServerError,
        Faraday::TimeoutError, Faraday::ConnectionFailed => e
        $loog.warn(
          "[#{$judge}] Transient error fetching issue ##{issue} in #{repo} " \
          "(will retry next cycle): #{e.class}: #{e.message}"
        )
        next issue
      end
    reviews =
      begin
        Fbe.octo.pull_request_reviews(repo, issue)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("The reviews of pull ##{issue} don't exist in #{repo}: #{e.message}")
        Jp.issue_was_lost('github', repository, issue)
        next issue
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to reviews of pull ##{issue} in #{repo} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        next issue
      rescue Octokit::Unauthorized => e
        $loog.error(
          "[#{$judge}] Not authorized to fetch reviews of pull ##{issue} in #{repo}: #{e.class}: #{e.message}"
        )
        next issue
      rescue Octokit::TooManyRequests, Octokit::ServerError,
        Faraday::TimeoutError, Faraday::ConnectionFailed => e
        $loog.warn(
          "[#{$judge}] Transient error fetching reviews of pull ##{issue} in #{repo} " \
          "(will retry next cycle): #{e.class}: #{e.message}"
        )
        next issue
      end
    stats =
      begin
        comments = nil
        Jp.comments_info(json) { |items| comments = items }.merge(
          Jp.fetch_workflows(json),
          suggestions: Jp.count_suggestions(repo, issue, json.dig(:user, :id), reviews, comments:)
        )
      rescue Octokit::Forbidden
        next issue
      end
    Fbe.fb.txn do |fbt|
      nn =
        Fbe.if_absent(fb: fbt) do |n|
          n.issue = issue
          n.what = "pull-was-#{json[:merged_at].nil? ? 'closed' : 'merged'}"
          n.repository = repository
          n.where = 'github'
        end
      if nn.nil?
        $loog.warn("Pull already merged in #{repo}##{issue}, skipping duplicate")
        next issue
      end
      nn.hoc = (json[:additions] || 0) + (json[:deletions] || 0)
      nn.files = json[:changed_files] if json[:changed_files]
      nn.branch = json[:head][:ref]
      Jp.fill_fact_by_hash(nn, stats)
      if actor && actor[:id]
        nn.who = Integer(actor[:id])
      else
        nn.stale = 'who'
      end
      nn.when = json[:closed_at] ? Time.parse(json[:closed_at].iso8601) : Time.now
      review = Jp.approval(reviews, json[:closed_at], json.dig(:user, :id))
      nn.review = review[:submitted_at] if review
      nn.details = "Apparently, #{Fbe.issue(nn)} has been #{nn.what.inspect}."
      $loog.info("The pull #{Fbe.issue(nn)} was #{nn.what.inspect} #{nn.when.ago} ago")
    end
    issue
  end
end

Fbe.octo.print_trace!
