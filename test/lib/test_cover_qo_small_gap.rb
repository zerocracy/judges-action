# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'loog'
require 'minitest/mock'
require_relative '../../lib/cover_qo'
require_relative '../test__helper'

class TestCoverQoSmallGap < Minitest::Test
  def test_reporting_gaps_keeps_the_stored_offsets
    windows = [
      ['2025-01-01T00:00:00Z', '2025-01-08T03:00:00+03:00'],
      ['2025-01-08T20:00:00-04:00', '2025-01-16T05:30:00+05:30'],
      ['2025-01-17T15:00:00-09:00', '2025-01-25T00:00:00Z']
    ]
    rows =
      windows.map do |start, finish|
        {
          'what' => ['test-judge'],
          'since' => [Time.iso8601(start)],
          'when' => [Time.iso8601(finish)]
        }
      end
    fb = Factbase.new(rows)
    before = fb.export
    log = Loog::Buffer.new
    Fbe.stub(:fb, fb) do
      Jp.cover_qo(7, judge: 'test-judge', loog: log, today: Time.utc(2025, 1, 25))
    end
    assert_includes(log.to_s, '2025-01-08T00:00:00Z..2025-01-09T00:00:00Z')
    assert_includes(log.to_s, '2025-01-16T00:00:00Z..2025-01-18T00:00:00Z')
    assert_equal(3, fb.size)
    assert_equal(windows, fb.each.map { |r| [r['since'].first.iso8601, r['when'].first.iso8601] })
    assert_equal(before, fb.export)
    rows.each { |row| row.values_at('since', 'when').each { |values| values.first.freeze } }
    Fbe.stub(:fb, fb) do
      Jp.cover_qo(7, judge: 'test-judge', loog: Loog::NULL, today: Time.utc(2025, 1, 25))
    end
    assert_equal(before, fb.export)
  end

  def test_reports_a_gap_shorter_than_one_window
    fb = Factbase.new
    first = fb.insert
    first.what = 'test-judge'
    first.since = Time.parse('2025-01-01 00:00:00 UTC')
    first.when = Time.parse('2025-02-02 00:00:00 UTC')
    second = fb.insert
    second.what = 'test-judge'
    second.since = Time.parse('2025-03-05 00:00:00 UTC')
    second.when = Time.parse('2025-03-20 00:00:00 UTC')
    log = Loog::Buffer.new
    Fbe.stub(:fb, fb) do
      Jp.cover_qo(32, judge: 'test-judge', loog: log, today: Time.parse('2025-03-20 00:00:00 UTC'))
    end
    assert_includes(log.to_s, 'left unmeasured')
    assert_includes(log.to_s, '2025-02-02T00:00:00Z..2025-03-05T00:00:00Z')
  end
end
