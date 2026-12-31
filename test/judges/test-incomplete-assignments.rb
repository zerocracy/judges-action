# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestIncompleteAssignments < Jp::Test
  using SmartFactbase

  def test_checks_the_next_assignment_after_rows_with_missing_identifiers
    fb = Factbase.new
    start = Time.utc(2026, 1, 1)
    fields = { what: 'issue-was-assigned', where: 'github', when: start }
    fb.with(**fields, who: 12, issue: 43)
    fb.with(**fields, who: 12, repository: 42)
    fb.with(**fields, repository: 42, issue: 44)
    fb.with(**fields, who: 12, repository: 42, issue: 45)
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /user/12' => { id: 12, login: 'alice' },
      'GET /repos/foo/foo/issues/45/events?per_page=100' => [
        { event: 'unassigned', assignee: { id: 12 }, created_at: (start + 10).iso8601 }
      ]
    )
    server.run { load_it('issue-was-unassigned', fb) }
    assert_equal([start + 10], fb.pick(issue: 45)['unassigned'])
    assert_equal(['GET /repos/foo/foo/issues/45/events?per_page=100'], server.requests.grep(%r{/events}))
    assert_equal(4, fb.size)
    assert(fb.none?(stale: 'issue'))
  end
end
