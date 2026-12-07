# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'fbe/over'
require 'fbe/unmask_repos'
require_relative '../../lib/patches/unmask_repos'

def some_workflow_first_pass_rate(fact)
  outcomes = []
  conclusions = %w[success failure]
  Fbe.unmask_repos.each do |repo|
    return {} if Fbe.over?(quota_aware: false) || Fbe.octo.off_quota?
    page = Fbe.octo.repository_workflow_runs(repo, created: "#{fact.since.utc.iso8601}..#{fact.when.utc.iso8601}")
    runs = page[:workflow_runs]
    return {} if runs.nil? || (page[:total_count] && page[:total_count] > runs.size)
    runs.each do |run|
      created = run[:created_at]
      next unless created && created >= fact.since && created < fact.when
      next unless run[:run_attempt]
      first =
        if run[:run_attempt] == 1
          run
        else
          return {} if Fbe.over?(quota_aware: false) || Fbe.octo.off_quota?
          Fbe.octo.get("repos/#{repo}/actions/runs/#{run[:id]}/attempts/1")
        end
      next unless first[:status] == 'completed' && conclusions.include?(first[:conclusion])
      outcomes << (first[:conclusion] == 'success' ? 1 : 0)
    end
  end
  { some_workflow_first_pass_rate: outcomes }
rescue Fbe::OffQuota, Octokit::NotFound, Octokit::Deprecated, Octokit::Forbidden, Octokit::ServerError,
  Faraday::ConnectionFailed, Faraday::TimeoutError => e
  $loog.warn("Cannot collect first workflow attempts for this window: #{e.message}")
  {}
end
