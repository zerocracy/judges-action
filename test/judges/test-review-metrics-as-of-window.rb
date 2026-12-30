# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../../judges/quality-of-service/some_review_time'
require_relative '../fake_github'
require_relative '../test__helper'

class TestReviewMetricsAsOfWindow < Jp::Test
  def test_comments_and_reviews_after_the_window_do_not_change_historical_counts
    merged = Time.utc(2025, 5, 15, 13)
    fact = Struct.new(:since, :when).new(merged - 86_400, merged + 3600)
    pull = { number: 7, user: { id: 10, login: 'author', type: 'User' }, pull_request: { merged_at: merged } }
    routes = {
      'GET /repos/foo/foo/pulls/7/reviews?per_page=100' => [
        { id: 1, user: { id: 11 }, submitted_at: (merged - 600).iso8601 },
        { id: 2, user: { id: 12 }, submitted_at: fact.when.iso8601 },
        { id: 3, user: { id: 13 }, submitted_at: (merged + 7200).iso8601 },
        { id: 4, state: 'PENDING', user: { id: 14 } }
      ],
      'GET /repos/foo/foo/pulls/7/comments?per_page=100' => [
        {
          id: 21, user: { id: 11, login: 'reviewer', type: 'User' },
          created_at: fact.when.iso8601, updated_at: (merged + 7200).iso8601
        },
        { id: 22, user: { id: 11, login: 'reviewer', type: 'User' }, created_at: (merged + 7200).iso8601 },
        { id: 23, user: { id: 11, login: 'reviewer', type: 'User' } }
      ]
    }
    Jp::FakeGithub.new(routes).run do
      octo = Octokit::Client.new(auto_paginate: true)
      octo.define_singleton_method(:off_quota?) { false }
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
          Jp.stub(:qosearch, { items: [pull] }) do
            metrics = some_review_time(fact)
            assert_equal([600], metrics[:some_review_time])
            assert_equal([2], metrics[:some_reviewers_per_pull])
            assert_equal([2], metrics[:some_reviews_per_pull])
            assert_equal([1], metrics[:some_review_size])
          end
        end
      end
    end
  end
end
