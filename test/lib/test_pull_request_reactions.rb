# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/pull_request'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPullRequestReactions < Jp::Test
  def test_reads_positive_reactions_after_page_one_of_both_comment_types
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    routes = { 'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } } }
    first = (1..30).map { |i| { id: i, user: { id: i }, content: 'eyes' } }
    positive = { id: 31, user: { id: 31 }, content: 'heart' }
    %w[issues pulls].each do |path|
      url = "/repos/foo/foo/#{path}/comments/101/reactions"
      routes["GET #{url}"] = [200, first, { 'Link' => %(<#{url}?page=2>; rel="next") }]
      routes["GET #{url}?page=2"] = [positive, positive, positive.merge(id: 32, user: { id: 7 })]
    end
    server = Jp::FakeGithub.new(routes)
    comment = { id: 101, user: { id: 7 } }
    count = server.run { Jp.count_appreciated_comments({}, [comment], [comment], repo: 'foo/foo') }
    assert_equal(2, count)
    assert_equal(2, server.requests.count { |request| request.end_with?('reactions?page=2') })
  end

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
end
