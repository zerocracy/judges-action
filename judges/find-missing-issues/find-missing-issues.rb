# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/consider'
require 'fbe/fb'
require 'fbe/if_absent'
require 'fbe/issue'
require 'fbe/octo'
require 'fbe/over'
require 'fbe/tombstone'
require 'fbe/who'
require 'joined'
require 'tago'
require 'time'
require_relative '../../lib/issue_was_lost'
require_relative '../../lib/who_of'

ts = Fbe::Tombstone.new

Fbe.consider(
  '(and (eq where "github") (exists repository) (absent stale) (absent tombstone) (unique repository))'
) do |r|
  repo =
    begin
      Fbe.octo.repo_name_by_id(r.repository)
    rescue Octokit::NotFound, Octokit::Deprecated => e
      $loog.info("Failed to find repository #{r.repository}: #{e.message}")
      marked =
        Fbe.fb.query(
          "(and
          (eq where 'github')
          (eq repository #{r.repository})
          (not (eq stale 'repository'))
          (absent tombstone))"
        ).each { |f| f.stale = 'repository' }
      $loog.info("Marked #{marked} facts of repository #{r.repository} as stale")
      next
    rescue Octokit::Forbidden => e
      $loog.warn(
        "[#{$judge}] Access forbidden to repository #{r.repository} " \
        "(transient, will retry next cycle): #{e.class}: #{e.message}"
      )
      next
    end
  issues = Fbe.fb.query(
    "(and (eq repository #{r.repository}) (exists issue) (eq where 'github') (unique issue))"
  ).each.map(&:issue)
  issues.sort!
  next if issues.empty?
  count = issues.last - issues.first + 1 - issues.size
  missing = issues.each_cons(2).lazy.flat_map { |a, b| ((a + 1)...b).lazy }
  buried = nil
  added = []
  checked = []
  missing.each do |i|
    buried ||= ts.issues('github', r.repository).to_set
    next if buried.include?(i)
    break if Fbe.over?
    json =
      begin
        Fbe.octo.issue(repo, i)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("The issue #{repo}##{i} doesn't exist: #{e.message}")
        Jp.issue_was_lost('github', r.repository, i)
        next
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to issue #{repo}##{i} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        next
      end
    checked << i
    matches =
      json.respond_to?(:to_hash) && json[:number] == i &&
      (!json[:repository_url] || json[:repository_url].split('/').last(2).join('/').casecmp?(repo))
    unless matches
      $loog.warn("The response for #{repo}##{i} does not identify the requested issue")
      Jp.issue_was_lost('github', r.repository, i)
      next
    end
    type = json[:pull_request] ? 'pull' : 'issue'
    ref = nil
    if type == 'pull'
      break if Fbe.over?
      failed = false
      ref =
        begin
          Fbe.octo.pull_request(repo, json[:number]).dig(:head, :ref)
        rescue Octokit::NotFound, Octokit::Deprecated => e
          $loog.info("The pull ##{json[:number]} doesn't exist in #{repo}: #{e.message}")
          Jp.issue_was_lost('github', r.repository, json[:number])
          failed = true
        rescue Octokit::Forbidden => e
          $loog.warn(
            "[#{$judge}] Access forbidden to pull ##{json[:number]} in #{repo} " \
            "(transient, will retry next cycle): #{e.class}: #{e.message}"
          )
          failed = true
        end
      next if failed
    end
    Fbe.fb.txn do |fbt|
      f =
        Fbe.if_absent(fb: fbt) do |n|
          n.issue = json[:number]
          n.what = "#{type}-was-opened"
          n.repository = r.repository
          n.where = 'github'
        end
      next if f.nil?
      f.when = json[:created_at]
      Jp.author(f, json.dig(:user, :id))
      if type == 'pull'
        if ref
          f.branch = ref
        else
          f.stale = 'branch'
        end
      end
      f.details = "The missing #{type} #{Fbe.issue(f)} has been opened by #{Jp.mention(f)}."
      $loog.info("The #{type} #{Fbe.issue(f)} is not tombstoned among #{buried.size}")
      $loog.info("Missing #{type} #{Fbe.issue(f)} was found opened #{f.when.ago} ago")
    end
    added << i
    break if added.size > 16
  end
  if count.zero?
    $loog.info("No missing issues in #{repo}")
  else
    $loog.info(
      [
        "Checked #{checked.size} out of #{count} missing issues",
        "in #{repo}, #{added.count} facts added:",
        added.joined(max: 8)
      ].join(' ')
    )
  end
end

Fbe.octo.print_trace!
