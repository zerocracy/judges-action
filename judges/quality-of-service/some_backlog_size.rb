# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'fbe/pmp'
require 'fbe/unmask_repos'
require_relative '../../lib/qos_search'

def some_backlog_size(fact)
  return {} if Fbe.octo.off_quota?(resource: :search)
  issues = Hash.new(0)
  sample = Fbe.pmp.quality.qos_backlog_days.value || 7
  return {} unless Fbe.unmask_repos do |repo|
    (fact.since.utc.to_date..fact.when.utc.to_date).last(sample).each do |date|
      return {} if Fbe.octo.off_quota?(resource: :search)
      found = Jp.qosearch(
        "repo:#{repo} type:issue created:*..#{date.iso8601[0..9]} (closed:>=#{date.iso8601[0..9]} OR state:open)",
        advanced_search: true
      )
      return {} if found.nil?
      count = found[:total_count]
      return {} unless count.is_a?(Integer) && !count.negative?
      issues[date] += count
    end
  end
  { some_backlog_size: issues.values }
end
