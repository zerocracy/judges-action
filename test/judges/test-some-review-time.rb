# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../fake_github'
require_relative '../test__helper'

require_relative '../../judges/quality-of-service/some_review_time'

class TestSomeReviewTime < Jp::Test
  def test_first_review_skips_preopening_entries_without_losing_the_next_review
    early = Time.utc(2025, 1, 10, 7)
    valid = Time.utc(2025, 1, 10, 9)
    wait = review_times(early, valid, metric: :some_time_to_first_review)
    assert_equal([[3600], [10_800]], [wait, review_times(valid, early)])
    assert_equal([2], review_times(early, valid, metric: :some_reviews_per_pull))
    assert_empty(review_times(early))
    assert_equal([0], review_times(early, valid, opened: valid, metric: :some_time_to_first_review))
  end

  def test_measures_the_gap_from_the_first_review_to_the_merge
    assert_equal([7200], review_times(Time.parse('2025-01-10 10:00:00 UTC')))
  end

  def test_skips_a_pull_that_is_not_merged
    fact = Factbase.new.insert
    fact.since = Time.parse('2025-01-01 00:00:00 UTC')
    fact.when = Time.parse('2025-02-01 00:00:00 UTC')
    $global = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    found = { items: [{ id: 1, number: 10, pull_request: {} }] }
    times =
      Jp::FakeGithub.new(
        'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
        'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
        'GET /repos/foo/foo/pulls/10/reviews?per_page=100' =>
          [200, [{ id: 7, user: { id: 1 }, submitted_at: Time.parse('2025-01-10 10:00:00 UTC').utc.iso8601 }]],
        'GET /repos/foo/foo/pulls/10/comments?per_page=100' => [200, []]
      ).run { Jp.stub(:qosearch, found) { some_review_time(fact)[:some_review_time] } }
    assert_empty(times)
  end

  def test_ignores_a_review_submitted_after_the_merge
    assert_empty(review_times(Time.parse('2025-01-10 14:00:00 UTC')))
    assert_empty(review_times(Time.parse('2025-01-11 12:00:00 UTC')))
  end

  def test_keeps_fractional_review_seconds
    assert_equal([1.75], review_times(Time.parse('2025-01-10 11:59:58.25 UTC')))
  end

  def test_first_review_wait_retains_fractional_seconds
    assert_equal([7200.25], review_times(Time.parse('2025-01-10 10:00:00.25 UTC'), metric: :some_time_to_first_review))
  end

  def test_first_review_wait_skips_missing_or_inconsistent_opening_dates
    submitted = Time.utc(2025, 1, 10, 10)
    assert_empty(review_times(submitted, opened: nil, metric: :some_time_to_first_review))
    assert_empty(review_times(submitted, opened: submitted + 1, metric: :some_time_to_first_review))
  end

  private

  def review_times(submitted, *others, opened: Time.utc(2025, 1, 10, 8), metric: :some_review_time)
    fact = Factbase.new.insert
    fact.since = Time.parse('2025-01-01 00:00:00 UTC')
    fact.when = Time.parse('2025-02-01 00:00:00 UTC')
    $global = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    pull = { id: 1, number: 10, created_at: opened, pull_request: { merged_at: Time.utc(2025, 1, 10, 12) } }
    found = { items: [pull] }
    reviews =
      [submitted, *others].each_with_index.map do |stamp, index|
        { id: index + 7, user: { id: 1 }, submitted_at: stamp.utc.iso8601(3) }
      end
    Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/pulls/10/reviews?per_page=100' =>
        [200, reviews],
      'GET /repos/foo/foo/pulls/10/comments?per_page=100' => [200, []]
    ).run { Jp.stub(:qosearch, found) { some_review_time(fact)[metric] } }
  end
end
