# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/consider'
require 'fbe/issue'
require 'fbe/octo'
require 'fbe/who'
require 'tago'
require_relative '../../lib/issue_was_lost'
require_relative '../../lib/supervision'
require_relative '../../lib/unassignment'

histories = {}
Fbe.consider(
  "(and
    (eq what 'issue-was-assigned')
    (exists when)
    (exists repository)
    (exists issue)
    (exists who)
    (absent unassigned)
    (absent stale)
    (absent tombstone)
    (absent done)
    (empty
      (and
        (or
          (eq what 'issue-was-closed')
          (eq what 'pull-was-merged')
          (eq what 'pull-was-closed'))
        (eq issue $issue)
        (eq repository $repository)
        (eq where $where)))
    (eq where 'github'))"
) do |f|
  Jp.supervision({ 'repository' => f.repository, 'issue' => f.issue }) do
    repo =
      begin
        Fbe.octo.repo_name_by_id(f.repository)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Failed to find repository #{f.repository}: #{e.message}")
        f.stale = 'repository'
        next
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to repository #{f.repository} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        next
      end
    unassigned =
      begin
        history = histories[[repo, f.issue]] ||= Fbe.octo.issue_events(repo, f.issue)
        Jp.unassignment(history, f.who, f.when)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Not found issue events for issue ##{f.issue} in #{repo}: #{e.message}")
        Jp.issue_was_lost('github', f.repository, f.issue)
        next
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to issue events for issue ##{f.issue} in #{repo} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        next
      end
    next if unassigned.nil?
    f.unassigned = unassigned
    $loog.info("Github user #{Fbe.who(f)} was unassigned in #{Fbe.issue(f)} #{f.unassigned.ago} ago")
  end
end

Fbe.octo.print_trace!
