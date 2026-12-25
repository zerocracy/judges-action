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
    rescue Octokit::Forbidden => e
      $loog.warn(
        "[#{$judge}] Access forbidden to workflow runs for #{repo} " \
        "(transient, will retry next cycle): #{e.class}: #{e.message}"
      )
      next
    end
    earlier = Set.new
    begin
      workflows =
        workflows.map do |run|
          attempt = Jp.attempt(repo, run, fact.when)
          return {} unless attempt
          earlier.add(run[:id]) unless attempt.equal?(run)
          attempt
        end
    rescue Octokit::NotFound, Octokit::Deprecated, Octokit::Forbidden, Octokit::ServerError, Fbe::OffQuota => e
      $loog.warn("Cannot read earlier workflow attempts in #{repo}: #{e.message}")
      return {}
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
            earlier.include?(json[:id]) ? Jp.runtime(repo, json) : Jp.duration(repo, json)
          rescue Octokit::NotFound, Octokit::Deprecated => e
            $loog.info("Workflow run usage not found for #{repo}##{json[:id]}: #{e.message}")
            nil
          rescue Octokit::Forbidden => e
            $loog.warn(
              "[#{$judge}] Access forbidden to workflow run usage for #{repo}##{json[:id]} " \
              "(transient, will retry next cycle): #{e.class}: #{e.message}"
            )
            nil
          end
        return {} if secs.nil? && earlier.include?(json[:id])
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
