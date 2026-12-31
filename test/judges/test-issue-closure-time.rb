# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestIssueClosureTime < Jp::Test
  using SmartFactbase

  def test_missing_closure_time_uses_the_replay_clock_only_as_a_fallback
    previous = ENV.fetch('TODAY', nil)
    ENV['TODAY'] = '2025-03-10T04:00:00+03:00'
    fb = Factbase.new
    fields = { what: 'issue-was-opened', repository: 42, where: 'github' }
    fb.with(**fields, issue: 44).with(**fields, issue: 45)
    closed = { repository_url: 'https://api.github.com/repos/foo/foo', state: 'closed', closed_by: { id: 8 } }
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44' => closed.merge(number: 44, closed_at: nil),
      'GET /repos/foo/foo/issues/45' => closed.merge(number: 45, closed_at: '2025-03-09T15:01:02Z'),
      'GET /repos/foo/foo/issues/44/timeline?per_page=100' => [],
      'GET /repos/foo/foo/issues/45/timeline?per_page=100' => []
    )
    server.run { load_it('issue-was-closed', fb) }
    assert_equal(Time.utc(2025, 3, 10, 1), fb.pick(what: 'issue-was-closed', issue: 44).when)
    assert_equal(Time.utc(2025, 3, 9, 15, 1, 2), fb.pick(what: 'issue-was-closed', issue: 45).when)
  ensure
    ENV['TODAY'] = previous
  end
end
