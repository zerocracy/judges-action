# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/pull_request'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPullRequestReactions < Jp::Test
  def test_repeated_comment_ids_do_not_inflate_metrics_or_reaction_lookups
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    review = { id: 51, user: { id: 10 } }
    issue = { id: 51, user: { id: 11 } }
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repos/foo/foo/pulls/6/comments?per_page=100' => [review, review, review.merge(id: 52)],
      'GET /repos/foo/foo/issues/6/comments?per_page=100' => [issue, issue],
      'GET /repos/foo/foo/issues/comments/51/reactions' => [{ user: { id: 12 }, content: 'heart' }],
      'GET /repos/foo/foo/pulls/comments/51/reactions' => [{ user: { id: 12 }, content: '+1' }],
      'GET /repos/foo/foo/pulls/comments/52/reactions' => []
    )
    yielded = []
    info =
      server.run do
        Fbe.stub(:github_graph, nil) do
          Jp.comments_info({ number: 6, user: { id: 11 } }, repo: 'foo/foo') { |items| yielded.concat(items) }
        end
      end
    assert_equal(3, info[:comments])
    assert_equal(2, info[:comments_to_code])
    assert_equal(1, info[:comments_by_author])
    assert_equal(2, info[:comments_by_reviewers])
    assert_equal(2, info[:comments_appreciated])
    assert_equal([51, 52], yielded.map { |item| item[:id] })
    assert_equal(3, server.requests.count { |path| path.end_with?('/reactions') })
  end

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
