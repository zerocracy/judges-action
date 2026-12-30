# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'octokit'
require_relative 'jp'

def Jp.recovered(repo, workflow, since, failed_at: nil, judge: $judge, loog: $loog)
  return if Fbe.octo.off_quota?
  query = { status: 'success', created: ">#{since.utc.iso8601}" }
  Fbe.octo.with_disable_auto_paginate do |octo|
    first = octo.workflow_runs(repo, workflow, **query, per_page: 1)
    finish = first[:workflow_runs]&.first&.[](:updated_at)
    next finish if finish.nil? || failed_at.nil? || finish == failed_at
    total = first[:total_count] || first[:workflow_runs].size
    next (finish if finish >= failed_at) if total == 1
    next if total > 1000
    pages = (total + 99) / 100
    (1..pages).flat_map do |page|
      break [] if Fbe.octo.off_quota?
      octo.workflow_runs(repo, workflow, **query, per_page: 100, page: page)[:workflow_runs]
    end.filter_map { |run| run[:updated_at] if run[:updated_at] >= failed_at }.min
  end
rescue Octokit::NotFound, Octokit::Deprecated => e
  loog.info("No later runs of workflow ##{workflow} in #{repo}: #{e.message}")
  nil
rescue Octokit::Forbidden => e
  loog.warn(
    "[#{judge}] Access forbidden to later runs of workflow ##{workflow} in #{repo} " \
    "(transient, will retry next cycle): #{e.class}: #{e.message}"
  )
  nil
rescue Octokit::TooManyRequests, Octokit::Unauthorized, Octokit::ServerError,
  Faraday::TimeoutError, Faraday::ConnectionFailed,
  Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNRESET, Errno::ETIMEDOUT => e
  loog.warn(
    "[#{judge}] Transient error reading later runs of workflow ##{workflow} in #{repo} " \
    "(will retry next cycle): #{e.class}: #{e.message}"
  )
  nil
end
