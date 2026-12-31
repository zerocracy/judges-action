# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'fbe/unmask_repos'
require_relative '../../lib/qos_search'

def some_pull_hoc_size(fact)
  hocs = []
  files = []
  Fbe.unmask_repos do |repo|
    return {} if Fbe.octo.off_quota?
    found = Jp.qosearch("repo:#{repo} type:pr is:merged merged:#{fact.since.utc.iso8601}..#{fact.when.utc.iso8601}")
    return {} if found.nil?
    found[:items].each do |json|
      pull =
        begin
          Fbe.octo.pull_request(repo, json[:number])
        rescue Octokit::NotFound, Octokit::Deprecated => e
          $loog.info("Pull request ##{json[:number]} not found in #{repo}: #{e.message}")
          next
        rescue Octokit::TooManyRequests, Octokit::AbuseDetected => e
          $loog.warn("[#{$judge}] GitHub rate limit reached for #{repo}; leaving the metric for retry: #{e.message}")
          :retry
        rescue Octokit::Forbidden => e
          $loog.warn(
            "[#{$judge}] Access forbidden to pull request ##{json[:number]} in #{repo} " \
            "(skipping inaccessible data): #{e.class}: #{e.message}"
          )
          next
        end
      return {} if pull == :retry
      return {} if pull[:additions].nil? && pull[:deletions].nil?
      hocs << ((pull[:additions] || 0) + (pull[:deletions] || 0))
      files << (pull[:changed_files] || 0)
    end
  end
  {
    some_pull_hoc_size: hocs,
    some_pull_files_size: files
  }
end
