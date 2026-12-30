# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/pull_request'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPullRequestPaging < Jp::Test
  def test_stops_when_the_cursor_does_not_move
    assert_equal(1, resolved([nil]))
  end

  def test_counts_each_page_once_when_the_cursor_cycles
    assert_equal(2, resolved(%w[first second first]))
  end

  def test_counts_a_suggestion_beyond_both_first_pages
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    reviews = '/repos/foo/foo/pulls/7/reviews'
    comments = "#{reviews}/101/comments"
    author = { id: 7 }
    peer = { id: 8 }
    suggestion = "```suggestion\nnew line\n```"
    routes = {
      'GET /rate_limit' => { rate: { remaining: 999, limit: 1000 } },
      "GET #{reviews}?page=2&per_page=100" => [{ id: 101, user: peer, state: 'CHANGES_REQUESTED' }],
      "GET #{comments}?page=2&per_page=100" => [
        { id: 201, user: peer, body: suggestion },
        { id: 202, user: peer, body: suggestion, in_reply_to_id: 201 }
      ]
    }
    pages = {
      reviews => (1..100).map { |id| { id: id, user: author, state: 'COMMENTED' } },
      comments => (1..100).map { |id| { id: id, user: peer, body: 'Looks good' } }
    }
    server = Jp::FakeGithub.new(routes)
    server.run do |uri|
      pages.each do |path, items|
        routes["GET #{path}?per_page=100"] = [
          200, items, { 'Link' => %(<#{uri}#{path}?page=2&per_page=100>; rel="next") }
        ]
      end
      assert_equal(1, Jp.count_suggestions('foo/foo', 7, author[:id]))
    end
    paths = pages.keys.flat_map { |path| ["GET #{path}?per_page=100", "GET #{path}?page=2&per_page=100"] }
    assert_equal(paths, server.requests.grep(%r{/pulls/7/}))
  end

  private

  def resolved(cursors)
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    graph = Object.new
    graph.define_singleton_method(:query) do |_query|
      raise(RuntimeError, 'the paging loop never stopped') if cursors.empty?
      {
        'repository' => {
          'pullRequest' => {
            'reviewThreads' => {
              'pageInfo' => { 'hasNextPage' => true, 'endCursor' => cursors.shift },
              'nodes' => [{ 'isResolved' => true }]
            }
          }
        }
      }
    end
    routes = {
      'GET /repos/foo/foo/pulls/6/comments?per_page=100' => [],
      'GET /repos/foo/foo/issues/6/comments?per_page=100' => []
    }
    Jp::FakeGithub.new(routes).run do
      Fbe.stub(:octo, Octokit::Client.new(auto_paginate: true)) do
        Fbe.stub(:github_graph, graph) do
          pr = { number: 6, user: { id: 5 }, base: { repo: { full_name: 'foo/foo' } } }
          Jp.comments_info(pr)[:comments_resolved]
        end
      end
    end
  end
end
