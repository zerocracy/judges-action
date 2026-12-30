# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/tombstone'
require_relative '../../lib/issue_was_lost'
require_relative '../fake_github'
require_relative '../test__helper'

class TestIssueBurial < Jp::Test
  using SmartFactbase

  def test_a_returning_actor_does_not_restart_polling_a_buried_issue
    check('who', 'revive-user')
  end

  def test_a_repository_lookup_does_not_reopen_a_buried_issue
    check('repository', 'revive-repository')
  end

  def test_a_second_burial_does_not_append_the_same_reason
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', where: 'github', repository: 42, issue: 44, stale: 'who')
    fb.with(_id: 2, what: 'issue-was-opened', where: 'gitlab', repository: 42, issue: 44, stale: 'who')
    fb.with(_id: 3, what: 'issue-was-opened', where: 'github', repository: 42, issue: 44, tombstone: 1)
    Fbe.stub(:fb, fb) do
      $loog = Loog::NULL
      Jp.issue_was_lost('github', 42, 44)
      assert_equal(1, fb.picks(what: 'issue-was-lost').size)
      Jp.issue_was_lost('github', 42, 44)
    end
    assert_equal(%w[who issue], fb.pick(_id: 1)['stale'])
    assert_equal(['who'], fb.pick(_id: 2)['stale'])
    assert_nil(fb.pick(_id: 3)['stale'])
    assert_equal(1, fb.picks(what: 'issue-was-lost').size)
  end

  private

  def check(reason, judge)
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', where: 'github', repository: 42, issue: 44, who: 7)
    fields = { what: 'issue-was-assigned', where: 'github', repository: 42, who: 421, when: Time.utc(2025, 10, 1) }
    fb.with(**fields, _id: 2, issue: 44, stale: reason).with(**fields, _id: 3, issue: 45, stale: reason)
    lost = 'GET /repos/foo/foo/issues/44/events?per_page=100'
    live = 'GET /repos/foo/foo/issues/45/events?per_page=100'
    routes = {
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44' => [404, { message: 'Not Found' }],
      'GET /user/421' => { id: 421, login: 'worker' },
      lost => [404, { message: 'Not Found' }],
      live => [{ event: 'unassigned', assignee: { id: 421 }, created_at: '2025-10-02T00:00:00Z' }]
    }
    server = Jp::FakeGithub.new(routes)
    after = nil
    server.run do
      load_it('issue-was-closed', fb)
      assert(Fbe::Tombstone.new(fb: fb).has?('github', 42, 44))
      assert_equal(['issue'], fb.pick(_id: 1)['stale'])
      load_it(judge, fb)
      after = fb.pick(_id: 2)['stale']
      assert_nil(fb.pick(_id: 3)['stale'])
      load_it('issue-was-unassigned', fb)
    end
    assert_empty(server.requests - routes.keys)
    assert_includes(server.requests, live)
    assert_equal(Time.utc(2025, 10, 2), fb.pick(_id: 3).unassigned)
    refute_includes(server.requests, lost)
    assert_equal(['issue'], after)
  end
end
