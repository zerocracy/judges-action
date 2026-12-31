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

  def test_counts_suggestions_on_a_shared_ghost_id
    ghost = { id: 10_137, login: 'ghost' }
    reviews = [{ id: 91, user: ghost, state: 'CHANGES_REQUESTED' }, { id: 92, user: ghost, state: 'APPROVED' }]
    suggestion = { user: ghost, body: "```suggestion\nnew text\n```" }
    first = suggestion.merge(id: 5, pull_request_review_id: 91)
    reply = suggestion.merge(id: 6, pull_request_review_id: 91, in_reply_to_id: 5)
    last = suggestion.merge(id: 7, pull_request_review_id: 92)
    assert_equal(2, Jp.count_suggestions('foo/foo', 77, ghost[:id], reviews, comments: [first, reply, last]))
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repos/foo/foo/pulls/77/reviews/91/comments?per_page=100' => [first, reply],
      'GET /repos/foo/foo/pulls/77/reviews/92/comments?per_page=100' => [last]
    ).run do
      assert_equal(2, Jp.count_suggestions('foo/foo', 77, ghost[:id], reviews))
    end
  end

  def test_keeps_the_filter_for_plain_comments
    [10_137, 42].each do |id|
      review = { id: 93, user: { id: id }, state: 'COMMENTED' }
      item = { user: { id: id }, pull_request_review_id: 93, body: "```suggestion\nx\n```" }
      assert_equal(0, Jp.count_suggestions('foo/foo', 77, id, [review], comments: [item]))
    end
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
