# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'fbe/unmask_repos'
require_relative '../../lib/qos_search'

def some_merged_pulls(fact)
  pulls = []
  rejected = []
  Fbe.unmask_repos do |repo|
    break if Fbe.octo.off_quota?
    q = "repo:#{repo} type:pr is:merged closed:#{fact.since.utc.iso8601}..#{fact.when.utc.iso8601}"
    merged = Jp.qosearch(q)
    next if merged.nil?
    break if Fbe.octo.off_quota?
    q = "repo:#{repo} type:pr is:unmerged closed:#{fact.since.utc.iso8601}..#{fact.when.utc.iso8601}"
    found = Jp.qosearch(q)
    next if found.nil?
    pair = [merged[:total_count], found[:total_count]]
    return {} unless pair.all? { |count| count.is_a?(Integer) && !count.negative? }
    pulls << pair.first
    rejected << pair.last
  end
  {
    some_merged_pulls: pulls,
    some_unmerged_pulls: rejected
  }
end
