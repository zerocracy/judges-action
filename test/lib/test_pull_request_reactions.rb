# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/pull_request'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPullRequestReactions < Jp::Test
  def test_counts_only_the_positive_reactions
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    count =
      Jp::FakeGithub.new(
        'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
        'GET /repos/foo/foo/issues/comments/101/reactions' => [
          { user: { id: 42 }, content: '-1' },
          { user: { id: 43 }, content: 'confused' },
          { user: { id: 44 }, content: 'heart' }
        ]
      ).run do
        Jp.count_appreciated_comments({ base: { repo: { full_name: 'foo/foo' } } }, [{ id: 101, user: { id: 7 } }], [])
      end
    assert_equal(1, count)
  end

  def test_counts_the_reactions_on_both_comment_routes
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    expected = {
      '+1' => 1, 'heart' => 1, 'hooray' => 1, 'laugh' => 1,
      'rocket' => 1, '-1' => 0, 'confused' => 0, 'eyes' => 0
    }
    routes = { 'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } } }
    expected.each_key.with_index do |name, idx|
      response = [{ user: { id: 42 }, content: name }]
      routes["GET /repos/foo/foo/issues/comments/#{100 + idx}/reactions"] = response
      routes["GET /repos/foo/foo/pulls/comments/#{200 + idx}/reactions"] = response
    end
    server = Jp::FakeGithub.new(routes)
    server.run do
      expected.each_with_index do |(name, count), idx|
        issue = { id: 100 + idx, user: { id: 7 } }
        code = { id: 200 + idx, user: { id: 7 } }
        assert_equal(
          count, Jp.count_appreciated_comments({}, [issue], [], repo: 'foo/foo'),
          "Issue comment reaction #{name}"
        )
        assert_equal(
          count, Jp.count_appreciated_comments({}, [], [code], repo: 'foo/foo'),
          "Review comment reaction #{name}"
        )
      end
    end
    assert_equal(16, server.requests.count { |path| path.end_with?('/reactions') })
  end
end
