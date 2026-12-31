# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../../judges/quality-of-service/some_release_hoc_size'
require_relative '../fake_github'
require_relative '../test__helper'

class TestReleaseCompareConflict < Jp::Test
  def test_second_compare_conflict_keeps_both_release_series_pending_for_retry
    previous = [$global, $options, $loog]
    $options = Judges::Options.new({})
    $loog = Loog::NULL
    start = Time.utc(2026, 2, 3)
    fact = Struct.new(:since, :when).new(start, start + 120)
    releases = [3, 2, 1].map { |n| { tag_name: "v#{n}", published_at: (start + ((n - 2) * 60)).iso8601 } }
    last = 'GET /repos/foo/bar/compare/v2...v3?per_page=100'
    routes = {
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repos/foo/bar/releases?per_page=100' => releases,
      'GET /repos/foo/bar/compare/v1...v2?per_page=100' => { total_commits: 2, files: [{ changes: 7 }] },
      last => [409, { message: 'Conflict' }]
    }
    Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/bar') }) do
      $global = {}
      server = Jp::FakeGithub.new(routes)
      server.run { assert_empty(some_release_hoc_size(fact)) }
      assert_includes(server.requests, last)
      $global = {}
      routes[last] = { total_commits: 3, files: [{ changes: 11 }] }
      Jp::FakeGithub.new(routes).run do
        assert_equal({ some_release_hoc_size: [7, 11], some_release_commits_size: [2, 3] }, some_release_hoc_size(fact))
      end
    end
  ensure
    $global, $options, $loog = previous
  end
end
