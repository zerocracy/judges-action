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
    next Jp.recovery(octo, repo, workflow, since, failed_at) if total > 1000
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
end

def Jp.recovery(octo, repo, workflow, since, failed_at)
  first = since.getutc.floor + 1
  span = 3600
  earliest = nil
  seen = Set.new
  remaining = 10
  while remaining.positive?
    remaining -= 1
    return if Fbe.octo.off_quota?
    last = first + span - 1
    listing = octo.workflow_runs(
      repo, workflow, status: 'success', created: "#{first.iso8601}..#{last.iso8601}", per_page: 100
    )
    rows = listing[:workflow_runs] if listing.respond_to?(:to_hash)
    return unless rows.is_a?(Array) && listing[:total_count].is_a?(Integer)
    if listing[:total_count] > 100
      span /= 2
      next
    end
    return unless rows.size == listing[:total_count]
    return unless rows.all? do |run|
      run.respond_to?(:to_hash) && run[:id] && run[:created_at]&.between?(first, last) &&
      run[:updated_at] && run[:updated_at] >= run[:created_at]
    end
    return unless rows.all? { |run| seen.add?(run[:id]) }
    rows.each do |run|
      finish = run[:updated_at]
      earliest = finish if finish >= failed_at && (!earliest || finish < earliest)
    end
    return earliest if earliest && earliest <= last
    first = last + 1
    span *= 2
  end
end
