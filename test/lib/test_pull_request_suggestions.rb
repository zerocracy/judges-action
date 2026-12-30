# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/pull_request'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPullRequestSuggestions < Jp::Test
  def test_counts_the_comment_that_suggests_a_change
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    count =
      Jp::FakeGithub.new(
        'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
        'GET /repos/foo/foo/pulls/77/reviews/1/comments?per_page=100' => [
          { id: 900, user: { id: 2 }, in_reply_to_id: nil, body: 'Looks good, nice change!' },
          { id: 901, user: { id: 2 }, in_reply_to_id: nil, body: "Try this:\n```suggestion\nx = 1\n```" }
        ]
      ).run do
        Jp.count_suggestions('foo/foo', 77, 1, [{ id: 1, user: { id: 2 } }])
      end
    assert_equal(1, count)
  end

  def test_keeps_linked_comments_when_a_fallback_review_is_missing
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    text = "```suggestion\nchange this\n```"
    known = { id: 91, user: { id: 2 }, body: text, pull_request_review_id: 50 }
    other = { id: 92, user: { id: 3 }, body: text, pull_request_review_id: nil }
    reviews = [{ id: 50, user: { id: 2 } }, { id: 51, user: { id: 3 } }]
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repos/foo/foo/pulls/77/reviews/50/comments?per_page=100' => 404,
      'GET /repos/foo/foo/pulls/77/reviews/51/comments?per_page=100' => 404
    )
    server.run do
      assert_equal(1, Jp.count_suggestions('foo/foo', 77, 1, reviews, comments: [known]))
      assert_equal(1, Jp.count_suggestions('foo/foo', 77, 1, reviews, comments: [other, known]))
      assert_equal(0, Jp.count_suggestions('foo/foo', 77, 1, reviews, comments: [other]))
    end
  end

  def test_uses_the_complete_review_once_when_the_fallback_succeeds
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    known = { id: 91, user: { id: 2 }, body: "```suggestion\nx\n```", pull_request_review_id: 50 }
    extra = known.merge(id: 92, pull_request_review_id: nil)
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repos/foo/foo/pulls/77/reviews/50/comments?per_page=100' => [known, extra]
    ).run do
      assert_equal(2, Jp.count_suggestions('foo/foo', 77, 1, [{ id: 50, user: { id: 2 } }], comments: [known, extra]))
    end
  end
end
