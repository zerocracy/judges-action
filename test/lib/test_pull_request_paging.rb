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
end
