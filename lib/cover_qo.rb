# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'fbe/if_absent'
require_relative 'jp'
require_relative 'today'

def Jp.qowindows(judge, today, coverage: false)
  "(and (eq what '#{judge}') (absent stale) (absent tombstone) (exists since) (exists when) (gt when since)
    (#{coverage ? 'lt since' : 'lte when'} (to_time '#{today.iso8601(9)}')))"
end

def Jp.cover_qo(days, judge: $judge, loog: $loog, today: nil)
  today = (today || Jp.today).getutc
  slice = days * 24 * 60 * 60
  return unless slice.positive?
  facts = Fbe.fb.query(Jp.qowindows(judge, today, coverage: true)).each.sort_by(&:since)
  last = facts.map(&:when).max
  if last.nil?
    Fbe.fb.insert.then do |n|
      n.what = judge
      n.when = today
      n.since = n.when - slice
      loog.info("First #{judge} inserted: #{n.since.utc.iso8601}..#{n.when.utc.iso8601}")
    end
    return
  end
  fresh = last < today - slice
  if fresh
    Fbe.fb.insert.then do |n|
      n.what = judge
      n.since = last
      n.when = today
      loog.info("Fresh #{judge} added: #{n.since.utc.iso8601}..#{n.when.utc.iso8601}")
      facts << n
    end
  end
  prev = facts.min_by(&:since)
  gaps = []
  facts.each do |f|
    gaps << { since: prev.when, when: f.since } if f.since > prev.when
    prev = f if f.when > prev.when
  end
  small, large = gaps.partition { |g| g[:when] - g[:since] < slice }
  small.each do |g|
    loog.info(
      "Gap of #{judge} left unmeasured, it is shorter than one window of #{days} days: " \
      "#{g[:since].utc.iso8601}..#{g[:when].utc.iso8601}"
    )
  end
  large.each do |g|
    next if fresh && g[:since] < today && g[:when] > last
    Fbe.fb.insert.then do |n|
      n.what = judge
      n.since = g[:since]
      n.when = g[:when]
      loog.info("Missing gap of #{judge} filled up: #{n.since.utc.iso8601}..#{n.when.utc.iso8601}")
    end
  end
end
