# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'fbe/over'
require 'fbe/unmask_repos'
require_relative '../../lib/first_pass_runs'
require_relative '../../lib/patches/unmask_repos'

def some_workflow_first_pass_rate(fact)
  outcomes = []
  conclusions = %w[success failure]
  Fbe.unmask_repos.each do |repo|
    runs = Jp.runs(repo, fact.since.utc.floor, fact.when.utc.floor)
    return {} if runs.nil?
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
