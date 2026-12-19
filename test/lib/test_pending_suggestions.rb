# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/pull_request'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPendingSuggestions < Jp::Test
  def test_counts_only_submitted_suggestions_in_a_shared_listing
    assert_equal(1, Jp.count_suggestions('foo/foo', 44, 7, reviews, comments: [comment(40), comment(41)]))
  end

  def test_does_not_fetch_comments_of_a_pending_review
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    pending = 'GET /repos/foo/foo/pulls/44/reviews/40/comments?per_page=100'
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repos/foo/foo/pulls/44/reviews?per_page=100' => reviews,
      pending => [comment(40)],
      'GET /repos/foo/foo/pulls/44/reviews/41/comments?per_page=100' => [comment(41)]
    )
    assert_equal(1, server.run { Jp.count_suggestions('foo/foo', 44, 7) })
    refute_includes(server.requests, pending)
  end

  private

  def reviews
    [
      { id: 40, state: 'PENDING', user: { id: 3 } },
      { id: 41, state: 'COMMENTED', user: { id: 5 }, submitted_at: '2025-01-15T15:00:00Z' }
    ]
  end

  def comment(rid)
    { id: rid + 10, pull_request_review_id: rid, body: "```suggestion\nfix\n```", user: { id: rid == 40 ? 3 : 5 } }
  end
end
