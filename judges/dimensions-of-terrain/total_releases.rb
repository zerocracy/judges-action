# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'fbe/unmask_repos'
require_relative '../../lib/patches/unmask_repos'

def total_releases(_fact)
  total = 0
  skipped = false
  Fbe.unmask_repos do |repo|
    releases =
      begin
        Fbe.octo.releases(repo)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Releases not found for #{repo}: #{e.message}")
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
          "[#{$judge}] Access forbidden to releases for #{repo} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        skipped = true
        break
      end
    return {} if releases == :retry
    next unless releases.is_a?(Array)
    releases.reject { |release| release[:draft] }.each do |_|
      total += 1
    end
  end
  return {} if skipped
  { total_releases: total }
end
