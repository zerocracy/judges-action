# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require_relative '../../judges/quality-of-service/some_review_time'
require_relative '../fake_github'
require_relative '../test__helper'

class TestReviewSampleIdentities < Jp::Test
  def test_counts_overlapping_review_and_comment_pages_once_per_pull
    saved = [$global, $options, $loog]
    $global = {}
    $options = Judges::Options.new({})
    $loog = Loog::NULL
    window = Struct.new(:since, :when).new(Time.utc(2026, 7, 1), Time.utc(2026, 7, 8))
    time = window.since + 30
    pulls =
      [11, 12].map do |number|
        { number:, created_at: window.since, pull_request: { merged_at: time + 20 } }
      end
    routes = { 'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } } }
    endpoints = %w[reviews comments]
    [11, 12].each do |number|
      endpoints.each do |endpoint|
        row = { user: { id: 42 }, created_at: time.iso8601, submitted_at: time.iso8601 }
        path = "/repos/foo/foo/pulls/#{number}/#{endpoint}"
        routes["GET #{path}?per_page=100"] =
          [200, [row.merge(id: 1), row.merge(id: 2)], { 'Link' => %(<#{path}?page=2&per_page=100>; rel="next") }]
        routes["GET #{path}?page=2&per_page=100"] = [row.merge(id: 2, body: 'edited'), row.merge(id: 3), row, row]
      end
    end
    server = Jp::FakeGithub.new(routes)
    server.run do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        Jp.stub(:qosearch, { items: pulls }) do
          sample = some_review_time(window)
          assert_equal([5, 5], sample[:some_reviews_per_pull])
          assert_equal([5, 5], sample[:some_review_size])
          assert_equal([1, 1], sample[:some_reviewers_per_pull])
          assert_equal([20, 20], sample[:some_review_time])
          assert_equal([30, 30], sample[:some_time_to_first_review])
        end
      end
    end
    assert_equal(4, server.requests.count { |request| request.include?('page=2&') })
  ensure
    $global, $options, $loog = saved
  end
end
