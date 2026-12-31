# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'faraday'
require 'fbe/issue'
require 'fbe/iterate'
require 'fbe/octo'
require 'fbe/overwrite'
require 'octokit'
require_relative '../../lib/issue_was_lost'

Fbe.iterate do
  as 'closures_were_checked'
  sort_by 'issue'
  by "
    (and
      (eq repository $repository)
      (gt issue $before)
      (eq what 'pull-was-closed')
      (eq where 'github')
      (absent stale)
      (absent tombstone)
      (absent done)
      (unique issue))"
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
      rescue Octokit::TooManyRequests, Octokit::Unauthorized, Octokit::ServerError,
        Faraday::TimeoutError, Faraday::ConnectionFailed => e
        $loog.warn(
          "[#{$judge}] Transient error resolving repository ##{repository} " \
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
      rescue Octokit::TooManyRequests, Octokit::Unauthorized, Octokit::ServerError,
        Net::OpenTimeout, Net::ReadTimeout, SocketError,
        Errno::ECONNRESET, Errno::ETIMEDOUT => e
        $loog.warn(
          "[#{$judge}] Transient error fetching pull ##{issue} in #{repo} " \
          "(will retry next cycle): #{e.class}: #{e.message}"
        )
        next issue
      end
    next issue if json[:merged_at].nil? && json[:state] != 'open'
    fb = Fbe.fb
    pull = "(eq where 'github') (eq repository #{repository}) (eq issue #{issue})"
    closures = "(and #{pull} (eq what 'pull-was-closed'))"
    if json[:merged_at] && fb.query("(and #{pull} (eq what 'pull-was-merged'))").each.none?
      live = fb.query(closures).each.reject { |f| f['stale'] || f['tombstone'] || f['done'] }
      latest = live.max_by { |f| [f['when']&.first || Time.at(0), f['_id']&.first || 0] }
      next issue unless latest
      id = latest['_id']&.first
      unless id && fb.query("(eq _id #{id})").each.take(2).one?
        $loog.warn("Cannot identify the final closure of #{repo}##{issue} by a unique fact ID")
        next issue
      end
      fields = { 'what' => 'pull-was-merged', 'when' => json[:merged_at] }
      fields['hoc'] = json[:additions] + json[:deletions] if json[:additions] && json[:deletions]
      fields['files'] = json[:changed_files] if json[:changed_files]
      if latest['details'] == [%(Apparently, #{repo}##{issue} has been "pull-was-closed".)]
        fields['details'] = %(Apparently, #{repo}##{issue} has been "pull-was-merged".)
      end
      Fbe.overwrite(latest, fields, fb:)
      $loog.info("The closure of #{repo}##{issue} is wrong, it was merged at #{json[:merged_at]}, converted")
    else
      $loog.info("The obsolete closure of #{repo}##{issue} is forgotten")
    end
    fb.txn do |fbt|
      fbt.query(closures).each.to_a.each do |f|
        id = f['_id']&.first
        if id && fbt.query("(eq _id #{id})").each.take(2).one?
          fbt.query("(and #{pull} (eq what 'pull-was-closed') (eq _id #{id}))").delete!
        elsif !f['stale'] && !f['tombstone'] && !f['done']
          f.stale = 'closure'
        end
      end
    end
    issue
  end
end

Fbe.octo.print_trace!
