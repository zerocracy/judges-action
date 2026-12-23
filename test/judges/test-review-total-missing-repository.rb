# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../judges/quantity-of-deliverables/total_reviews_submitted'
require_relative '../test__helper'

class TestReviewTotalMissingRepository < Jp::Test
  def test_a_missing_graphql_repository_keeps_reviews_from_a_readable_repository
    $loog = Loog::NULL
    graph = Fbe::Graph.allocate
    page = { 'hasNextPage' => false }
    listed = { 'number' => 4, 'timelineItems' => { 'nodes' => [{ 'id' => 'r' }] } }
    review = { 'id' => 'r', 'submittedAt' => '2025-01-15T10:00:00Z' }
    reviews = { 'number' => 4, 'reviews' => { 'nodes' => [review], 'pageInfo' => page } }
    replies = [
      { 'repository' => nil },
      { 'repository' => { 'pullRequests' => { 'nodes' => [listed], 'pageInfo' => page } } },
      { 'repository' => { 'pull4' => reviews } }
    ]
    graph.stub(:query, ->(*) { replies.shift }) do
      Fbe.stub(:github_graph, graph) do
        Fbe.stub(:unmask_repos, %w[foo/gone foo/available]) do
          assert_equal({ total_reviews_submitted: 1 }, total_reviews_submitted(window))
        end
      end
    end
    assert_empty(replies)
  ensure
    $loog = nil
  end

  def test_propagates_unrelated_graphql_errors
    graph = Fbe::Graph.allocate
    errors = Minitest::Mock.new
    errors.expect(:empty?, false)
    errors.expect(:messages, { 'query' => ['Unknown field'] })
    result = Struct.new(:errors).new(errors)
    client = Minitest::Mock.new
    client.expect(:parse, :parsed, [String])
    client.expect(:query, result, [:parsed])
    graph.stub(:client, client) do
      Fbe.stub(:github_graph, graph) do
        Fbe.stub(:unmask_repos, ['foo/gone']) do
          error = assert_raises(Fbe::Error) { total_reviews_submitted(window) }
          assert_includes(error.message, 'Unknown field')
        end
      end
    end
    client.verify
    errors.verify
  end

  private

  def window
    fact = Factbase.new.insert
    fact.since = Time.utc(2025, 1, 1)
    fact.when = Time.utc(2025, 2, 1)
    fact
  end
end
