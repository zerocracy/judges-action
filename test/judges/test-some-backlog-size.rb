# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/fb'
require 'judges/options'
require 'loog'
require_relative '../test__helper'

require_relative '../../judges/quality-of-service/some_backlog_size'

class TestSomeBacklogSize < Jp::Test
  def test_samples_as_many_days_as_configured
    fb = Factbase.new
    pmp = fb.insert
    pmp.what = 'pmp'
    pmp.area = 'quality'
    pmp.qos_backlog_days = 3
    fact = fb.insert
    fact.since = Time.parse('2025-01-01 00:00:00 UTC')
    fact.when = Time.parse('2025-01-10 00:00:00 UTC')
    result = sample(fb, fact, { total_count: 4 })
    assert_equal([4, 4, 4], result[:some_backlog_size])
  end

  def test_clips_the_first_and_last_daily_search_to_the_window
    queries = []
    search =
      lambda do |query, advanced_search:|
        assert(advanced_search)
        queries << query
        { total_count: queries.size }
      end
    fact = Struct.new(:since, :when).new(
      Time.parse('2025-01-01T07:00:00.500-05:00'), Time.parse('2025-01-03T09:15:00-05:00')
    )
    assert_equal([1, 2, 3], sample(Factbase.new, fact, search)[:some_backlog_size])
    assert_equal(
      [
        'repo:foo/foo type:issue created:*..2025-01-01 (closed:>=2025-01-01T12:00:01Z OR state:open)',
        'repo:foo/foo type:issue created:*..2025-01-02 (closed:>=2025-01-02 OR state:open)',
        'repo:foo/foo type:issue created:*..2025-01-03T14:15:00Z (closed:>=2025-01-03 OR state:open)'
      ], queries
    )
  end

  def test_clips_both_bounds_when_the_window_fits_in_one_day
    fact = Struct.new(:since, :when).new(Time.utc(2025, 1, 1, 8), Time.utc(2025, 1, 1, 12))
    search =
      lambda do |query, **|
        assert_equal(
          'repo:foo/foo type:issue created:*..2025-01-01T12:00:00Z (closed:>=2025-01-01T08:00:00Z OR state:open)',
          query
        )
        { total_count: 3 }
      end
    assert_equal([3], sample(Factbase.new, fact, search)[:some_backlog_size])
  end

  private

  def sample(fb, fact, search)
    $judge = 'quality-of-service'
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { |**| false }
    Fbe.stub(:fb, fb) do
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, proc { |&b| b.call('foo/foo') }) do
          Jp.stub(:qosearch, search) { some_backlog_size(fact) }
        end
      end
    end
  end
end
