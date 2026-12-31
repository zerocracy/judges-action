# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'fbe/pmp'
require 'fbe/unmask_repos'
require_relative '../../lib/qos_search'

def some_backlog_size(fact)
  sample = Fbe.pmp.quality.qos_backlog_days.value || 7
  return {} if sample.negative? || Fbe.octo.off_quota?(resource: :search)
  issues = Hash.new(0)
  since = fact.since.getutc
  finish = fact.when.getutc
  return {} unless Fbe.unmask_repos do |repo|
    (since.to_date..finish.to_date).last(sample).each do |date|
      return {} if Fbe.octo.off_quota?(resource: :search)
      found = Jp.qosearch(
        "repo:#{repo} type:issue created:*..#{date == finish.to_date ? finish.iso8601 : date.iso8601} " \
        "(closed:>=#{date == since.to_date ? since.ceil.iso8601 : date.iso8601} OR state:open)",
        advanced_search: true
      )
      return {} if found.nil?
      issues[date] += found[:total_count]
    end
  end
  { some_backlog_size: issues.values }
end
