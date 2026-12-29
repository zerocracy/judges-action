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

  def test_counts_only_human_reviewer_comments_at_or_before_the_cutoff
    fact = Factbase.new.insert
    fact.since = Time.parse('2025-01-01 00:00:00 UTC')
    fact.when = Time.parse('2025-02-01 00:00:00 UTC')
    $global = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    author = { id: 3, login: 'author', type: 'User' }
    human = { id: 7, login: 'reviewer', type: 'User' }
    bot = { id: 9, login: 'coderabbit', type: 'Bot' }
    ghost = { id: 10_137, login: 'ghost', type: 'User' }
    found = {
      items: [
        {
          id: 1, number: 10, user: author,
          pull_request: { merged_at: Time.parse('2024-09-04 00:00:00 UTC') }
        }
      ]
    }
    result =
      Jp::FakeGithub.new(
        'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
        'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
        'GET /repos/foo/foo/pulls/10/reviews?per_page=100' => [
          200,
          [{ id: 10, user: human, state: 'CHANGES_REQUESTED', submitted_at: '2024-09-03T00:00:00Z' }]
        ],
        'GET /repos/foo/foo/pulls/10/comments?per_page=100' => [
          200,
          [
            { id: 100, user: human, body: 'Please rename this.', created_at: '2025-01-15T00:00:00Z' },
            { id: 101, user: human, body: 'At the cutoff.', created_at: '2025-02-01T00:00:00Z' },
            { id: 102, user: human, body: 'After the cutoff.', created_at: '2025-02-01T00:00:01Z' },
            { id: 103, user: author, body: 'Done.', created_at: '2025-01-15T00:00:00Z' },
            { id: 104, user: bot, body: 'Summary by CodeRabbit ...', created_at: '2025-01-15T00:00:00Z' },
            { id: 105, user: human, body: 'No date.' },
            { id: 106, user: nil, body: 'Deleted user.', created_at: '2025-01-15T00:00:00Z' },
            { id: 107, user: ghost, body: 'Ghost user.', created_at: '2025-01-15T00:00:00Z' }
          ]
        ]
      ).run { Jp.stub(:qosearch, found) { some_review_time(fact) } }
    assert_equal(
      {
        some_review_time: [86_400],
        some_time_to_first_review: [],
        some_review_size: [2],
        some_reviewers_per_pull: [1],
        some_reviews_per_pull: [1]
      },
      result
    )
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

  def review_times(submitted, opened: Time.utc(2025, 1, 10, 8), metric: :some_review_time)
    fact = Factbase.new.insert
    fact.since = Time.parse('2025-01-01 00:00:00 UTC')
    fact.when = Time.parse('2025-02-01 00:00:00 UTC')
    $global = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    pull = { id: 1, number: 10, created_at: opened, pull_request: { merged_at: Time.utc(2025, 1, 10, 12) } }
    found = { items: [pull] }
    Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/pulls/10/reviews?per_page=100' =>
        [200, [{ id: 7, user: { id: 1 }, submitted_at: submitted.utc.iso8601(3) }]],
      'GET /repos/foo/foo/pulls/10/comments?per_page=100' => [200, []]
    ).run { Jp.stub(:qosearch, found) { some_review_time(fact)[metric] } }
  end
end
