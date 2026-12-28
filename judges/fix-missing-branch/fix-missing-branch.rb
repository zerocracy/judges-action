# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/consider'
require 'fbe/issue'
require 'fbe/octo'
require 'fbe/who'
require 'octokit'
require_relative '../../lib/issue_was_lost'
require_relative '../../lib/pull_repair'

Fbe.consider(
  "(and
    (eq what 'pull-was-opened')
    (absent branch)
    (or (absent stale) (eq stale 'branch'))
    (absent tombstone)
    (absent done)
    (exists issue)
    (exists repository)
    (eq where 'github'))"
) do |f|
  next unless Jp.repairable?(f, 'branch')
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
  json =
    begin
      Fbe.octo.pull_request(repo, f.issue)
    rescue Octokit::NotFound, Octokit::Deprecated => e
      $loog.info("#{Fbe.issue(f)} doesn't exist in #{repo}: #{e.message}")
      Jp.issue_was_lost(f.where, f.repository, f.issue)
      next
    rescue Octokit::Forbidden => e
      $loog.warn(
        "[#{$judge}] Access forbidden to #{Fbe.issue(f)} in #{repo} " \
        "(transient, will retry next cycle): #{e.class}: #{e.message}"
      )
      next
    rescue Octokit::TooManyRequests, Octokit::Unauthorized, Octokit::ServerError => e
      $loog.warn(
        "[#{$judge}] Transient error fetching #{Fbe.issue(f)} in #{repo} " \
        "(will retry next cycle): #{e.class}: #{e.message}"
      )
      next
    end
  ref = json.dig(:head, :ref)
  Jp.repair(f, 'branch', ref)
  if ref.nil?
    $loog.info("Branch is lost in #{Fbe.issue(f)}")
  else
    $loog.info("Branch is found in #{Fbe.issue(f)}: #{ref}")
  end
end

Fbe.octo.print_trace!
