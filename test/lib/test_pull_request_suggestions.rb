# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/pull_request'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPullRequestSuggestions < Jp::Test
  def test_ignores_suggestions_in_html_comment_blocks
    reviews = [{ id: 1, user: { id: 2 } }]
    suggestion = "```suggestion\nchange\n```"
    hidden = "  <!-- draft\n#{suggestion}\n-->"
    comments =
      [hidden, "#{hidden}\n#{suggestion}"].map do |body|
        { pull_request_review_id: 1, user: { id: 2 }, body: }
      end
    assert_equal(1, Jp.count_suggestions('foo/foo', 77, 1, reviews, comments:))
  end

  def test_html_comment_markers_in_code_do_not_hide_later_suggestions
    assert(Jp.suggests?("```html\n<!--\n```\n```suggestion\nchange\n```"))
    assert(Jp.suggests?("<!-- note -->\n```suggestion\nchange\n```"))
  end

  def test_counts_distinct_suggestions_when_reviews_and_comments_overlap
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    review = { id: 1, user: { id: 2 } }
    suggestion = { id: 901, pull_request_review_id: 1, user: { id: 2 }, body: "```suggestion\nx = 1\n```" }
    comments = [suggestion, suggestion.dup, suggestion.merge(id: 902)]
    reviews = [review, review.dup]
    assert_equal(2, Jp.count_suggestions('foo/foo', 77, 1, reviews, comments:))
    count =
      Jp::FakeGithub.new(
        'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
        'GET /repos/foo/foo/pulls/77/reviews/1/comments?per_page=100' => comments
      ).run do
        Jp.count_suggestions('foo/foo', 77, 1, reviews)
      end
    assert_equal(2, count)
  end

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
end
