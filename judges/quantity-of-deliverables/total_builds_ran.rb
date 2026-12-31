# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'fbe/unmask_repos'
require_relative '../../lib/patches/unmask_repos'

def total_builds_ran(fact)
  total = 0
  available = false
  Fbe.unmask_repos.each do |repo|
    response =
      Fbe.octo.with_disable_auto_paginate do |octo|
        octo.repository_workflow_runs(
          repo,
          created: "#{fact.since.getutc.iso8601}..#{fact.when.getutc.iso8601}",
          per_page: 1
        )
      end
    count = response[:total_count] if response.respond_to?(:to_hash)
    unless count.is_a?(Integer) && count >= 0
      $loog.warn("[#{$judge}] Missing or invalid workflow run total for #{repo}")
      next
    end
    total += count
    available = true
  rescue Octokit::NotFound, Octokit::Deprecated => e
    $loog.info(
      "[#{$judge}] Workflow runs of #{repo} are not readable, " \
      "no total_builds_ran reported: #{e.class}: #{e.message}"
    )
    next
  rescue Octokit::Forbidden => e
    $loog.warn(
      "[#{$judge}] Access forbidden to workflow runs of #{repo}, " \
      "no total_builds_ran reported (will retry next cycle): #{e.class}: #{e.message}"
    )
    next
  end
  available ? { total_builds_ran: total } : {}
end
