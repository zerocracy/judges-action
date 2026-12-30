# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'cgi'
require 'judges/options'
require 'loog'
require_relative '../../judges/quality-of-service/some_review_time'
require_relative '../fake_github'
require_relative '../test__helper'

class TestReviewPublication < Jp::Test
  def setup
    super
    @merged = Time.utc(2026, 9, 17, 19, 37, 44)
    @published = Time.utc(2026, 9, 18, 5, 58, 38)
    @reviews = [
      { id: 11, user: { id: 51 }, submitted_at: (@merged - 60).iso8601 },
      { id: 12, user: { id: 52 }, submitted_at: @published.iso8601 }
    ]
    @comments = [
      { id: 31, pull_request_review_id: 11, created_at: (@merged - 90).iso8601, updated_at: (@published + 1).iso8601 }
    ]
  end

  def test_drafted_lines_count_only_once_the_review_is_submitted
    25.times do |index|
      @comments << { id: 100 + index, pull_request_review_id: 12, created_at: (@published - 200 + index).iso8601 }
    end
    before = collect(@published - 1)
    assert_equal([1], before[:some_reviews_per_pull])
    assert_equal([1], before[:some_review_size])
    assert_equal([60], before[:some_review_time])
    after = collect(@published)
    assert_equal([2], after[:some_reviews_per_pull])
    assert_equal([26], after[:some_review_size])
    assert_equal([60], after[:some_review_time])
  end

  def test_keeps_unlinked_comments_and_omits_only_the_known_drafts
    @reviews << { id: 13, state: 'PENDING' }
    @comments << { id: 32, pull_request_review_id: 13, created_at: @merged.iso8601 }
    @comments << { id: 33, created_at: @merged.iso8601 }
    @comments << { id: 34, pull_request_review_id: 33, created_at: @merged.iso8601 }
    @comments << { id: 35, pull_request_review_id: 11, created_at: (@published + 1).iso8601 }
    assert_equal([3], collect(@published)[:some_review_size])
  end

  def test_an_earlier_submitted_copy_wins_over_a_pending_copy
    @reviews << { id: 11, state: 'PENDING' }
    assert_equal([1], collect(@published)[:some_review_size])
  end

  private

  def collect(cutoff)
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    $global = {}
    $loog = Loog::NULL
    $judge = 'quality-of-service'
    $epoch = $kickoff = Time.now
    Jp.qoreset
    fact = Struct.new(:since, :when).new(@merged - 86_400, cutoff)
    query = "repo:foo/foo type:pr is:merged closed:#{fact.since.iso8601}..#{fact.when.iso8601}"
    pull = { number: 7, created_at: fact.since.iso8601, pull_request: { merged_at: @merged.iso8601 } }
    routes = {
      'GET /rate_limit' => { rate: { remaining: 1000 }, resources: { search: { remaining: 30, limit: 30 } } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      "GET /search/issues?per_page=100&q=#{CGI.escape(query)}" => { total_count: 1, items: [pull] },
      'GET /repos/foo/foo/pulls/7/reviews?per_page=100' => @reviews,
      'GET /repos/foo/foo/pulls/7/comments?per_page=100' => @comments
    }
    server = Jp::FakeGithub.new(routes)
    result = server.run { some_review_time(fact) }
    assert_empty(server.requests - routes.keys)
    result
  end
end
