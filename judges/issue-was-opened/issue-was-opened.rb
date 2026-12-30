# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/conclude'
require 'fbe/issue'
require 'fbe/octo'
require 'fbe/tombstone'
require 'fbe/who'
require 'octokit'
require 'tago'
require_relative '../../lib/issue_was_lost'
require_relative '../../lib/who_of'

Fbe.conclude do
  on "(and
    (or
      (eq what 'dud-was-closed')
      (eq what 'issue-was-closed')
      (eq what 'issue-was-assigned')
      (eq what 'label-was-attached')
      (eq what 'bug-was-accepted')
      (eq what 'bug-was-resolved')
      (eq what 'enhancement-suggestion-was-rewarded')
      (eq what 'bug-report-was-rewarded')
      (eq what 'enhancement-was-accepted'))
    (exists repository)
    (exists issue)
    (absent stale)
    (absent tombstone)
    (absent done)
    (eq where 'github')
    (unique where repository issue)
    (empty
      (and
        (eq issue $issue)
        (eq repository $repository)
        (eq where $where)
        (or (eq what '#{$judge}') (eq what 'pull-was-opened')))))"
  follow 'where repository issue'
  draw do |n, f|
    repo =
      begin
        Fbe.octo.repo_name_by_id(f.repository)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Failed to find repository #{f.repository}: #{e.message}")
        throw(:rollback)
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to repository #{f.repository} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        throw(:rollback)
      rescue Octokit::ServerError, Faraday::TimeoutError, Faraday::ConnectionFailed => e
        $loog.warn("[#{$judge}] Transient error (will retry next cycle): #{e.class}: #{e.message}")
        throw(:rollback)
      end
    json =
      begin
        Fbe.octo.issue(repo, f.issue)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("The issue ##{f.issue} doesn't exist in #{repo}: #{e.message}")
        Jp.issue_was_lost(f.where, f.repository, f.issue)
        throw(:rollback)
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to issue ##{f.issue} in #{repo} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        throw(:rollback)
      rescue Octokit::ServerError, Faraday::TimeoutError, Faraday::ConnectionFailed => e
        $loog.warn("[#{$judge}] Transient error (will retry next cycle): #{e.class}: #{e.message}")
        throw(:rollback)
      end
    throw(:rollback) if json[:pull_request]
    n.what = $judge
    n.when = json[:created_at]
    Jp.author(n, json.dig(:user, :id))
    n.details = "The issue #{Fbe.issue(n)} has been opened earlier by #{Jp.mention(n)}."
    $loog.info("The issue #{Fbe.issue(n)} was opened by #{Jp.mention(n)} #{n.when.ago} ago")
  end
end

Fbe.octo.print_trace!
