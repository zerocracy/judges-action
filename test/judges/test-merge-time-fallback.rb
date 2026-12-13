# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/github_graph'
require_relative '../fake_github'
require_relative '../test__helper'

class TestMergeTimeFallback < Jp::Test
  using SmartFactbase

  def test_uses_the_known_merge_time_if_the_closure_timestamp_is_missing
    merged = Time.utc(2025, 10, 1, 12)
    pull = {
      id: 50, number: 44, user: { id: 421 }, state: 'closed',
      merged_at: merged.iso8601, merged_by: { id: 422 }, closed_at: nil,
      created_at: (merged - 3600).iso8601, head: { ref: '40', sha: 'aa123' },
      base: { repo: { id: 42, full_name: 'foo/foo' } }
    }
    routes = {
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/pulls/44' => pull,
      'GET /repos/foo/foo/pulls/44/reviews?per_page=100' => [
        { id: 7, user: { id: 142 }, state: 'APPROVED', submitted_at: (merged - 60).iso8601 },
        { id: 8, user: { id: 143 }, state: 'APPROVED', submitted_at: (merged + 60).iso8601 }
      ],
      'GET /repos/foo/foo/pulls/44/comments?per_page=100' => [],
      'GET /repos/foo/foo/issues/44/comments?per_page=100' => [],
      'GET /repos/foo/foo/commits/aa123/check-runs?per_page=100' => { check_runs: [] }
    }
    fb = Factbase.new
    fb.with(what: 'pull-was-opened', where: 'github', repository: 42, issue: 44)
    Jp::FakeGithub.new(routes).run do
      Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('pull-was-merged', fb) }
    end
    fact = fb.pick(what: 'pull-was-merged', issue: 44)
    assert_equal([merged, merged - 60], [fact.when, fact.review])
  end
end
