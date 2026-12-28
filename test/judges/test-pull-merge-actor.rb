# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/github_graph'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPullMergeActor < Jp::Test
  using SmartFactbase

  def test_records_the_merger_even_if_the_issue_endpoint_is_unavailable
    fb = scan({ merged_at: '2025-01-10T00:00:00Z', merged_by: { id: 6 } }, 403)
    assert(fb.one?(what: 'pull-was-merged', repository: 42, issue: 44, who: 6))
  end

  def test_keeps_the_closer_when_the_pull_does_not_identify_a_merger
    fb = scan({ merged_at: '2025-01-10T00:00:00Z', merged_by: nil }, { closed_by: { id: 8 } })
    assert(fb.one?(what: 'pull-was-merged', repository: 42, issue: 44, who: 8))
  end

  private

  def scan(merge, issue)
    fb = Factbase.new.with(what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    repository = { id: 42, full_name: 'foo/foo' }
    pull = {
      number: 44, state: 'closed', closed_at: '2025-01-10T00:00:00Z',
      base: { repo: repository }, head: { ref: 'feature', sha: 'abc123' }
    }
    routes = {
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repos/foo/foo' => repository, 'GET /repositories/42' => repository,
      'GET /repos/foo/foo/pulls/44' => pull.merge(merge), 'GET /repos/foo/foo/issues/44' => issue,
      'GET /repos/foo/foo/pulls/44/reviews?per_page=100' => [],
      'GET /repos/foo/foo/pulls/44/comments?per_page=100' => [],
      'GET /repos/foo/foo/issues/44/comments?per_page=100' => [],
      'GET /repos/foo/foo/commits/abc123/check-runs?per_page=100' => { check_runs: [] }
    }
    Jp::FakeGithub.new(routes).run do
      Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('pull-was-merged', fb) }
    end
    fb
  end
end
