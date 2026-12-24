# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'fbe/unmask_repos'
require_relative '../../lib/recovered'
require_relative '../../lib/workflow_duration'
require 'octokit'

def some_build_success_rate(fact)
  success = []
  duration = []
  ttrs = []
  failed = {}
  conclusions = %w[success failure]
  pulls = %w[pull_request pull_request_target]
  Fbe.unmask_repos do |repo|
    return {} if Fbe.octo.off_quota?
    begin
      repository = Fbe.octo.repository(repo)
      return {} if Fbe.octo.off_quota?
      workflows = Fbe.octo.repository_workflow_runs(
        repo, created: "#{fact.since.utc.iso8601}..#{fact.when.utc.iso8601}"
      )[:workflow_runs]
    rescue Octokit::NotFound, Octokit::Deprecated => e
      $loog.info("Workflow runs not found for #{repo}: #{e.message}")
      next
    rescue Octokit::TooManyRequests, Octokit::AbuseDetected => e
      $loog.warn("[#{$judge}] GitHub rate limit reached for #{repo}; leaving the metric for retry: #{e.message}")
      return {}
    rescue Octokit::Forbidden => e
      $loog.warn(
        "[#{$judge}] Access forbidden to workflow runs for #{repo} " \
        "(skipping inaccessible data): #{e.class}: #{e.message}"
      )
      next
    end
    eligible = workflows.select { |json| json[:status] == 'completed' && conclusions.include?(json[:conclusion]) }
    sample = eligible.first(60)
    defaults =
      eligible.select do |json|
        next false unless repository[:default_branch] && json[:head_branch] == repository[:default_branch]
        source = json[:head_repository]
        source ? source[:id] == repository[:id] : !pulls.include?(json[:event])
      end.first(60)
    runs =
      (sample | defaults).filter_map do |json|
        return {} if Fbe.octo.off_quota?
        secs =
          begin
            Jp.duration(repo, json)
          rescue Octokit::NotFound, Octokit::Deprecated => e
            $loog.info("Workflow run usage not found for #{repo}##{json[:id]}: #{e.message}")
            next
          rescue Octokit::TooManyRequests, Octokit::AbuseDetected => e
            $loog.warn("[#{$judge}] GitHub rate limit reached for #{repo}; leaving the metric for retry: #{e.message}")
            :retry
          rescue Octokit::Forbidden => e
            $loog.warn(
              "[#{$judge}] Access forbidden to workflow run usage for #{repo}##{json[:id]} " \
              "(skipping inaccessible data): #{e.class}: #{e.message}"
            )
            next
          end
        return {} if secs == :retry
        next if secs.nil?
        { json: json, secs: secs, completed: json[:run_started_at] + secs }
      end
    runs.sort_by! { _1[:completed] }
    runs.each do |item|
      item => { json:, secs:, completed: }
      success << (json[:conclusion] == 'success' ? 1 : 0) if defaults.include?(json)
      next unless sample.include?(json)
      wid = json[:workflow_id]
      if json[:conclusion] == 'failure' && failed[wid].nil?
        failed[wid] = completed
      elsif json[:conclusion] == 'success' && failed[wid]
        ttrs << (completed - failed[wid])
        failed.delete(wid)
      end
      duration << secs
    end
    failed.each do |wid, broke|
      recovery = Jp.recovered(repo, wid, fact.when, failed_at: broke)
      next if recovery.nil?
      ttrs << (recovery - broke)
    end
    failed.clear
  end
  {
    some_build_success_rate: success,
    some_build_duration: duration,
    some_build_mttr: ttrs
  }
end
