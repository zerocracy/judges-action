# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'fbe/unmask_repos'
require_relative '../../lib/blobs'
require_relative '../../lib/patches/unmask_repos'
require_relative '../../lib/ref'

def total_files(_fact)
  files = 0
  measured = false
  skipped = false
  Fbe.unmask_repos do |repo|
    info =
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
    return {} if info == :retry
    next if info[:size].nil? || info[:size].zero?
    tree =
      begin
        Fbe.octo.tree(repo, Jp.ref(info[:default_branch]), recursive: true)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Tree not found for #{repo}@#{info[:default_branch]}: #{e.message}")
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
          "[#{$judge}] Access forbidden to tree for #{repo} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        skipped = true
        break
      end
    return {} if tree == :retry
    count =
      if tree[:truncated]
        begin
          Jp.blobs(repo, tree)
        rescue Octokit::NotFound, Octokit::Deprecated, Octokit::Forbidden, Octokit::ServerError,
          Faraday::ConnectionFailed, Faraday::TimeoutError, Fbe::OffQuota => e
          $loog.info("Cannot read a subtree of #{repo}@#{tree[:sha]}: #{e.message}")
          nil
        end
      else
        next unless tree[:tree].is_a?(Array)
        tree[:tree].count { |item| item[:type] == 'blob' }
      end
    unless count
      $loog.info("Tree for #{repo}@#{info[:default_branch]} is incomplete, so total_files is not reported")
      return {}
    end
    measured = true
    files += count
  end
  return {} if skipped
  return {} unless measured
  { total_files: files }
end
