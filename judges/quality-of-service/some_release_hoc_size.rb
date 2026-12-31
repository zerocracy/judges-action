# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'fbe/unmask_repos'
require_relative '../../lib/ref'

def some_release_hoc_size(fact)
  grouped = {}
  hocs = []
  commits = []
  Fbe.unmask_repos do |repo|
    return {} if Fbe.octo.off_quota?
    releases =
      begin
        Fbe.octo.releases(repo)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Releases not found for #{repo}: #{e.message}")
        next
      rescue Octokit::TooManyRequests, Octokit::AbuseDetected => e
        $loog.warn("[#{$judge}] GitHub rate limit reached for #{repo}; leaving the metric for retry: #{e.message}")
        :retry
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to releases for #{repo} " \
          "(skipping inaccessible data): #{e.class}: #{e.message}"
        )
        next
      end
    return {} if releases == :retry
    releases.each do |json|
      next if json[:published_at].nil?
      next if json[:published_at] >= fact.when
      (grouped[repo] ||= []) << json
      break if json[:published_at] < fact.since
    end
  end
  grouped.each do |repo, releases|
    releases.reverse.each_cons(2) do |first, last|
      compare =
        begin
          Fbe.octo.compare(repo, Jp.ref(first[:tag_name]), Jp.ref(last[:tag_name]))
        rescue Octokit::NotFound, Octokit::Deprecated => e
          $loog.info("Compare not found for #{repo}@#{first[:tag_name]}..#{last[:tag_name]}: #{e.message}")
          next
        rescue Octokit::TooManyRequests, Octokit::AbuseDetected => e
          $loog.warn("[#{$judge}] GitHub rate limit reached for #{repo}; leaving the metric for retry: #{e.message}")
          :retry
        rescue Octokit::Forbidden => e
          $loog.warn(
            "[#{$judge}] Access forbidden to compare for #{repo} " \
            "(skipping inaccessible data): #{e.class}: #{e.message}"
          )
          next
        end
      return {} if compare == :retry
      return {} if compare[:files].nil?
      hocs << compare[:files].sum { |file| file[:changes] }
      commits << compare[:total_commits]
    rescue Octokit::Conflict => e
      $loog.warn("Cannot compare #{repo}@#{first[:tag_name]}..#{last[:tag_name]} yet: #{e.message}")
      return {}
    end
  end
  {
    some_release_hoc_size: hocs,
    some_release_commits_size: commits
  }
rescue Fbe::OffQuota => e
  $loog.info("GitHub quota ran out while measuring releases, leaving the window for a later cycle: #{e.message}")
  {}
end
