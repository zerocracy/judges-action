# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/issue'
require 'fbe/iterate'
require 'fbe/octo'
require 'fbe/who'
require 'tago'
require_relative '../../lib/issue_was_lost'

repos = {}
Fbe.iterate do
  as 'assignees_were_scanned'
  sort_by 'issue'
  by "
    (and
      (gt issue $before)
      (eq what 'issue-was-opened')
      (eq repository $repository)
      (absent stale)
      (absent tombstone)
      (absent done)
      (empty
        (and
          (eq issue $issue)
          (eq repository $repository)
          (eq what '#{$judge}')
          (eq where $where)
          (absent unassigned)))
      (eq where 'github'))"
  repeats 64
  over do |repository, issue|
    repo =
      repos[repository] ||=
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
        end
    events =
      begin
        Fbe.octo.issue_events(repo, issue).select { |e| e[:event] == 'assigned' }
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Not found issue events for issue ##{issue} in #{repo}: #{e.message}")
        Jp.issue_was_lost('github', repository, issue)
        next issue
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to issue events for issue ##{issue} in #{repo} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        next issue
      end
    events.each do |event|
      if event[:created_at].nil?
        $loog.debug("Assigned event without a timestamp in #{repo}##{issue}, skipping")
        next
      end
      who = event.dig(:assignee, :id)
      if who.nil?
        $loog.debug("Assigned event without assignee in #{repo}##{issue}, skipping")
        next
      end
      Fbe.fb.txn do |fbt|
        unless fbt.query(
          "(and (eq issue #{issue}) (eq who #{who}) (eq what '#{$judge}') " \
          "(eq repository #{repository}) (eq where 'github') (absent unassigned))"
        ).each.to_a.empty?
          $loog.warn("Assignee already exists in #{repo}##{issue}")
          next
        end
        nn = fbt.insert
        nn.issue = issue
        nn.who = who
        nn.what = $judge
        nn.repository = repository
        nn.where = 'github'
        assigner = event.dig(:assigner, :id)
        nn.assigner = assigner unless assigner.nil?
        nn.when = event[:created_at]
        by = assigner ? Fbe.who(nn, :assigner) : 'a user who has deleted the account'
        nn.details = "#{Fbe.issue(nn)} was assigned to #{Fbe.who(nn)} by #{by}."
        $loog.info("The issue #{Fbe.issue(nn)} was assigned to #{Fbe.who(nn)} #{nn.when.ago} ago (fact ##{nn._id})")
      end
    end
    issue
  end
end

Fbe.octo.print_trace!
