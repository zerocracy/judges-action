# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'faraday'
require 'fbe/octo'
require_relative 'jp'

def Jp.runs(listing, repo)
  runs = listing[:workflow_runs] if listing.respond_to?(:to_hash)
  unless runs.is_a?(Array)
    $loog.warn("Missing workflow runs for #{repo}, leaving the build sample pending")
    return
  end
  runs
end

def Jp.supplement(repo, branch, first, last, sample)
  defaults = sample.to_h { |run| [run[:id], run] }
  loop do
    return if Fbe.octo.off_quota?
    listing = Fbe.octo.repository_workflow_runs(repo, branch:, created: "#{first.iso8601}..#{last.iso8601}")
    runs = Jp.runs(listing, repo)
    return unless runs
    runs.each do |run|
      defaults[run[:id]] ||= run if yield(run)
      return defaults.values if defaults.size == 60
    end
    return defaults.values if runs.size >= (listing[:total_count] || 0)
    oldest = runs.filter_map { |run| run[:created_at] }.min&.getutc&.floor
    unless oldest && oldest >= first && oldest < last
      $loog.warn("Cannot page past #{last} on #{branch} in #{repo}, leaving the build success rate pending")
      return :truncated
    end
    last = oldest
  end
rescue Fbe::OffQuota, Octokit::NotFound, Octokit::Deprecated, Octokit::Forbidden, Octokit::ServerError,
  Faraday::ConnectionFailed, Faraday::TimeoutError => e
  $loog.warn("Cannot complete the build sample for #{repo} on #{branch}: #{e.message}")
  nil
rescue Octokit::ClientError => e
  raise unless e.response_status == 429
  $loog.warn("Rate limit reached while sampling builds for #{repo} on #{branch}: #{e.message}")
  nil
end
