# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'faraday'
require 'fbe/octo'
require_relative 'jp'

def Jp.attempt(repo, run, cutoff)
  number = run[:run_attempt]
  return run unless number && run[:run_started_at]
  while run[:run_started_at] > cutoff
    return :outside if number == 1
    return if number < 1 || Fbe.octo.off_quota?
    number -= 1
    prior = Fbe.octo.get("repos/#{repo}/actions/runs/#{run[:id]}/attempts/#{number}")
    return unless prior && prior[:id] == run[:id] && prior[:run_attempt] == number && prior[:run_started_at]
    run = prior
  end
  run
rescue Octokit::NotFound, Octokit::Deprecated, Octokit::Forbidden, Octokit::ServerError, Fbe::OffQuota,
  Faraday::ConnectionFailed, Faraday::TimeoutError => e
  $loog.warn("Cannot read earlier workflow attempts in #{repo}: #{e.message}")
  nil
rescue Octokit::ClientError => e
  raise unless e.response_status == 429
  $loog.warn("Rate limit reached reading earlier workflow attempts in #{repo}: #{e.message}")
  nil
end

def Jp.duration(repo, run, historical: false)
  attempt = run[:run_attempt] if run[:run_started_at]
  begin
    usage = Fbe.octo.workflow_run_usage(repo, run[:id]) unless historical
    ms = usage[:run_duration_ms] if usage.respond_to?(:to_hash)
    return ms.fdiv(1000) if ms
  rescue Octokit::NotFound, Octokit::Deprecated
    raise unless attempt
  end
  return unless attempt
  listing = Fbe.octo.workflow_run_attempt_jobs(repo, run[:id], attempt)
  jobs = listing[:jobs] if listing.respond_to?(:to_hash)
  return if jobs.nil? || jobs.empty? || jobs.size != listing[:total_count]
  endings = jobs.map { |job| job[:completed_at] }
  return if endings.any?(&:nil?)
  completed = endings.max
  completed - run[:run_started_at] if completed >= run[:run_started_at]
end
