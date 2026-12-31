# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'fbe/unmask_repos'
require_relative '../../lib/patches/unmask_repos'

def total_contributors(_fact)
  contributors = Set.new
  measured = false
  skipped = false
  Fbe.unmask_repos do |repo|
    json =
      begin
        Fbe.octo.repository(repo)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Repository #{repo} not found: #{e.message}")
        next
      rescue Octokit::TooManyRequests => e
        $loog.warn("[#{$judge}] API rate limit exhausted, stopping the scan: #{e.class}: #{e.message}")
        skipped = true
        break
      rescue Octokit::ServerError => e
        $loog.warn("[#{$judge}] GitHub failed for #{repo}; leaving the metric for retry: #{e.class}: #{e.message}")
        :retry
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to #{repo} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        skipped = true
        break
      end
    return {} if json == :retry
    next if json[:size].nil? || json[:size].zero?
    list =
      begin
        Fbe.octo.contributors(repo)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Contributors not found for #{repo}: #{e.message}")
        next
      rescue Octokit::TooManyRequests => e
        $loog.warn("[#{$judge}] API rate limit exhausted, stopping the scan: #{e.class}: #{e.message}")
        skipped = true
        break
      rescue Octokit::ServerError => e
        $loog.warn("[#{$judge}] GitHub failed for #{repo}; leaving the metric for retry: #{e.class}: #{e.message}")
        :retry
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to contributors for #{repo} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        skipped = true
        break
      end
    return {} if list == :retry
    next unless list.is_a?(Array)
    measured = true
    list.each do |contributor|
      id = contributor[:id]
      contributors << id unless id.nil?
    end
  end
  return {} if skipped
  return {} unless measured
  { total_contributors: contributors.count }
end
