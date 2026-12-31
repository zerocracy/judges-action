# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestAssignmentTimelines < Jp::Test
  using SmartFactbase

  def test_unassignment_fetches_the_history_once_per_issue_on_each_scan
    fb = Factbase.new
    start = Time.utc(2026, 1, 1)
    fields = { what: 'issue-was-assigned', where: 'github', repository: 42, when: start }
    fb.with(**fields, issue: 44, who: 12).with(**fields, issue: 44, who: 13).with(**fields, issue: 45, who: 12)
    page = 'GET /repos/foo/foo/issues/44/events?per_page=100'
    other = 'GET /repos/foo/foo/issues/45/events?per_page=100'
    events = [
      { event: 'unassigned', assignee: { id: 12 }, created_at: (start + 9).iso8601 },
      { event: 'unassigned', assignee: { id: 12 }, created_at: (start + 2).iso8601 }
    ]
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /user/12' => { id: 12, login: 'alice' },
      'GET /user/13' => { id: 13, login: 'bob' }, page => events, other => []
    )
    server.run do
      load_it('issue-was-unassigned', fb)
      assert_equal([start + 2], fb.pick(issue: 44, who: 12)['unassigned'])
      assert_nil(fb.pick(issue: 44, who: 13)['unassigned'])
      assert_nil(fb.pick(issue: 45, who: 12)['unassigned'])
      assert_equal(1, server.requests.count(page))
      events << { event: 'unassigned', assignee: { id: 13 }, created_at: (start + 10).iso8601 }
      load_it('issue-was-unassigned', fb)
      assert_equal(2, server.requests.count(page))
      assert_equal([start + 10], fb.pick(issue: 44, who: 13)['unassigned'])
    end
  end
end
