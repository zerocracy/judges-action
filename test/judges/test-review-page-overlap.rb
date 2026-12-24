# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../judges/quantity-of-deliverables/total_reviews_submitted'
require_relative '../test__helper'

class TestReviewPageOverlap < Jp::Test
  def test_counts_a_review_only_once_across_two_pages
    fact = Factbase.new.insert
    fact.since = Time.utc(2025, 1, 1)
    fact.when = Time.utc(2025, 2, 1)
    graph = Fbe::Graph.allocate
    listed = { 'number' => 4, 'timelineItems' => { 'nodes' => [{ 'id' => 'first' }] } }
    replies = [
      { 'repository' => { 'pullRequests' => { 'nodes' => [listed], 'pageInfo' => { 'hasNextPage' => false } } } },
      page(%w[first second], 'more'),
      page(%w[second third], nil)
    ]
    graph.stub(:query, ->(*) { replies.shift }) do
      Fbe.stub(:github_graph, graph) do
        Fbe.stub(:unmask_repos, ['foo/bar']) do
          assert_equal({ total_reviews_submitted: 3 }, total_reviews_submitted(fact))
        end
      end
    end
    assert_empty(replies)
  end

  private

  def page(ids, cursor)
    nodes = ids.map { |id| { 'id' => id, 'submittedAt' => '2025-01-15T10:00:00Z' } }
    info = { 'hasNextPage' => !cursor.nil?, 'endCursor' => cursor }
    pull = { 'number' => 4, 'reviews' => { 'nodes' => nodes, 'pageInfo' => info } }
    { 'repository' => { 'pr_4' => pull } }
  end
end
