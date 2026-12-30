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

  def test_sums_resolved_threads_across_two_pages
    WebMock.disable_net_connect!
    rate_limit_up
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    stub_github('https://api.github.com/repos/foo/foo/pulls/7/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/issues/7/comments?per_page=100', body: [])
    pages =
      [
        {
          'pageInfo' => { 'hasNextPage' => true, 'endCursor' => 'first-page' },
          'nodes' => [{ 'isResolved' => true }, { 'isResolved' => false }]
        },
        {
          'pageInfo' => { 'hasNextPage' => false, 'endCursor' => 'second-page' },
          'nodes' => [{ 'isResolved' => true }]
        }
      ]
    asked = 0
    graph = Object.new
    graph.define_singleton_method(:query) do |_q|
      page = pages[asked]
      asked += 1
      raise(RuntimeError, 'a page that says it is the last one must end the walk') if page.nil?
      { 'repository' => { 'pullRequest' => { 'reviewThreads' => page } } }
    end
    Fbe.stub(:github_graph, graph) do
      pr = { number: 7, user: { id: 5 }, base: { repo: { full_name: 'foo/foo' } } }
      assert_equal(
        2, Jp.comments_info(pr)[:comments_resolved],
        'the resolved threads of both pages must be summed up'
      )
    end
    assert_equal(2, asked, 'exactly two pages must be asked for')
  end
end
