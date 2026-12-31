# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestClosureOfPull < Jp::Test
  using SmartFactbase

  def test_skips_pulls_returned_by_the_issues_endpoint
    fb = Factbase.new
    fb.with(what: 'bug-was-resolved', repository: 42, issue: 44, where: 'github')
      .with(what: 'bug-was-resolved', repository: 42, issue: 45, where: 'github')
    closed = {
      repository_url: 'https://api.github.com/repos/foo/foo', state: 'closed',
      closed_by: { id: 421 }, closed_at: '2025-10-01T00:00:00Z'
    }
    pull = { url: 'https://api.github.com/repos/foo/foo/pulls/44' }
    timeline = 'GET /repos/foo/foo/issues/44/timeline?per_page=100'
    git = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44' => closed.merge(number: 44, pull_request: pull),
      'GET /repos/foo/foo/issues/45' => closed.merge(number: 45),
      timeline => [],
      'GET /repos/foo/foo/issues/45/timeline?per_page=100' => []
    )
    git.run { load_it('issue-was-closed', fb) }
    assert_equal([45], fb.picks(what: 'issue-was-closed').map(&:issue))
    refute_includes(git.requests, timeline)
  end
end
