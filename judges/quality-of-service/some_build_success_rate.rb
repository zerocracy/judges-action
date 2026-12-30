# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'faraday'
require 'fbe/octo'
require 'fbe/unmask_repos'
require_relative '../../lib/recovered'
require_relative '../../lib/workflow_duration'
require_relative '../../lib/workflow_sample'
require 'octokit'

def some_build_success_rate(fact)
  success = []
  complete = true
  duration = []
  ttrs = []
  failed = {}
  conclusions = %w[success failure]
  finished = ->(json) { json[:status] == 'completed' && conclusions.include?(json[:conclusion]) }
  pulls = %w[pull_request pull_request_target]
  Fbe.unmask_repos do |repo|
    return {} if Fbe.octo.off_quota?
    begin
      repository = Fbe.octo.repository(repo)
      return {} if Fbe.octo.off_quota?
      first = fact.since.getutc.floor
      last = fact.when.getutc.floor
      listing = Fbe.octo.repository_workflow_runs(repo, created: "#{first.iso8601}..#{last.iso8601}")
    rescue Octokit::NotFound, Octokit::Deprecated => e
      $loog.info("Workflow runs not found for #{repo}: #{e.message}")
      next
    rescue Octokit::Forbidden => e
      $loog.warn(
        "[#{$judge}] Access forbidden to workflow runs for #{repo} " \
        "(transient, will retry next cycle): #{e.class}: #{e.message}"
      )
      next
    rescue Octokit::ServerError, Faraday::TimeoutError, Faraday::ConnectionFailed => e
      $loog.warn(
        "[#{$judge}] Transient error fetching the repository or workflow runs for #{repo} " \
        "(will retry next cycle): #{e.class}: #{e.message}"
      )
      next
    end
    eligible = listing[:workflow_runs].select(&finished)
    eligible.uniq! { |run| run[:id] }
    sample = eligible.first(60)
    branch = repository[:default_branch]
    own =
      lambda do |json|
        next false unless branch && json[:head_branch] == branch
        source = json[:head_repository]
        source ? source[:id] == repository[:id] : !pulls.include?(json[:event])
      end
    defaults = eligible.select(&own).first(60)
    if branch && defaults.size < 60 && (listing[:total_count] || 0) > 1_000
      defaults = Jp.supplement(repo, branch, first, last, defaults) { |run| finished.call(run) && own.call(run) }
      return {} if defaults.nil?
      if defaults == :truncated
        complete = false
        defaults = []
      else
        originals = sample.to_h { |run| [run[:id], run] }
        defaults.map! { |run| originals.fetch(run[:id], run) }
      end
    end
    runs =
      (sample | defaults).filter_map do |json|
        return {} if Fbe.octo.off_quota?
        secs =
          begin
            Jp.duration(repo, json)
          rescue Octokit::NotFound, Octokit::Deprecated => e
            $loog.info("Workflow run usage not found for #{repo}##{json[:id]}: #{e.message}")
            next
          rescue Octokit::Forbidden => e
            $loog.warn(
              "[#{$judge}] Access forbidden to workflow run usage for #{repo}##{json[:id]} " \
              "(transient, will retry next cycle): #{e.class}: #{e.message}"
            )
            next
          rescue Octokit::ServerError, Faraday::TimeoutError, Faraday::ConnectionFailed => e
            $loog.warn(
              "[#{$judge}] Transient error fetching workflow run duration for #{repo}##{json[:id]} " \
              "(will retry next cycle): #{e.class}: #{e.message}"
            )
            next
          end
        next if secs.nil?
        { json: json, secs: secs, completed: json[:run_started_at]&.+(secs) }
      end
    runs.sort_by! { |item| item[:completed] ? Rational(item[:completed]) : Float::INFINITY }
    runs.each do |item|
      item => { json:, secs:, completed: }
      success << (json[:conclusion] == 'success' ? 1 : 0) if defaults.include?(json)
      next unless sample.include?(json)
      duration << secs
      next unless completed
      wid = json[:workflow_id]
      if json[:conclusion] == 'failure' && failed[wid].nil?
        failed[wid] = completed
      elsif json[:conclusion] == 'success' && failed[wid]
        ttrs << (completed - failed[wid])
        failed.delete(wid)
      end
    end
    failed.each do |wid, broke|
      recovery = Jp.recovered(repo, wid, fact.when, failed_at: broke)
      next if recovery.nil?
      ttrs << (recovery - broke)
    end
    failed.clear
  end
  metrics = { some_build_duration: duration, some_build_mttr: ttrs }
  metrics[:some_build_success_rate] = success if complete
  metrics
end
