# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/tombstone'
require_relative '../../lib/today'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPullRepair < Jp::Test
  using SmartFactbase

  PULL = 'GET /repos/foo/foo/pulls/44'
  START = Time.utc(2026, 1, 1)

  def test_recovers_an_opening_recorded_without_a_branch
    fb = seed('pull-was-reviewed', _id: 1)
    @routes['GET /user/421'] = { id: 421, login: 'user' }
    @routes['GET /repos/foo/foo/issues/44'] = { number: 44, user: { id: 421 }, created_at: '2025-09-30T15:35:30Z' }
    @routes[PULL] = { number: 44, head: { ref: nil } }
    @server.run { load_it('pull-was-opened', fb) }
    assert_equal(['branch'], fb.pick(what: 'pull-was-opened')['stale'])
    @routes[PULL] = { number: 44, head: { ref: '41' } }
    scan('branch', fb, 0)
    opening = fb.pick(what: 'pull-was-opened')
    assert_equal(['41'], opening['branch'])
    assert_nil(opening['stale'])
    assert_equal(421, opening.who)
    assert_equal(2, fb.size)
  end

  def test_recovers_a_branch_after_the_retry_interval
    fb = seed('pull-was-opened')
    @routes[PULL] = { number: 44, head: { ref: nil } }
    scan('branch', fb, 0)
    assert_equal(['branch'], fb.pick(issue: 44)['stale'])
    @routes[PULL] = { number: 44, head: { ref: '41' } }
    scan('branch', fb, 4)
    assert_equal(1, @server.requests.count(PULL))
    scan('branch', fb, 5)
    scan('branch', fb, 6)
    assert_equal(['41'], fb.pick(issue: 44)['branch'])
    assert_nil(fb.pick(issue: 44)['stale'])
    assert_nil(fb.pick(issue: 44)['pull_revival_checked'])
    assert_equal(2, @server.requests.count(PULL))
  end

  def test_retries_an_incomplete_size_without_accumulating_markers
    fb = seed('pull-was-merged')
    @routes[PULL] = { number: 44, changed_files: 2 }
    [0, 5, 9].each { |day| scan('hoc', fb, day) }
    assert_equal(['hoc'], fb.pick(issue: 44)['stale'])
    @routes[PULL] = { number: 44, additions: 7, deletions: 4 }
    scan('hoc', fb, 10)
    assert_equal([11], fb.pick(issue: 44)['hoc'])
    assert_nil(fb.pick(issue: 44)['stale'])
    assert_nil(fb.pick(issue: 44)['pull_revival_checked'])
    assert_equal(3, @server.requests.count(PULL))
  end

  def test_recovers_a_legacy_closure_and_retries_a_forbidden_lookup
    fb = seed('pull-was-closed', stale: 'hoc')
    @routes[PULL] = [403, { message: 'Forbidden' }]
    scan('hoc', fb, 0)
    assert_equal(['hoc'], fb.pick(issue: 44)['stale'])
    @routes[PULL] = { number: 44, additions: 0, deletions: 0 }
    scan('hoc', fb, 0)
    assert_equal([0], fb.pick(issue: 44)['hoc'])
    assert_nil(fb.pick(issue: 44)['stale'])
    assert_equal(2, @server.requests.count(PULL))
  end

  def test_recovers_multiple_facts_and_ignores_a_check_after_the_scan
    fb = seed('pull-was-merged', _id: 4, stale: 'hoc', pull_revival_checked: START + 60)
    fb.with(what: 'pull-was-closed', where: 'github', repository: 42, issue: 45, stale: 'hoc')
    @routes[PULL] = { number: 44, additions: 7 }
    @routes['GET /repos/foo/foo/pulls/45'] = { number: 45, deletions: 8 }
    scan('hoc', fb, 0)
    assert_equal([7], fb.pick(_id: 4)['hoc'])
    assert_equal([8], fb.pick(issue: 45)['hoc'])
    assert_equal(2, fb.size)
  end

  def test_skips_other_reasons_finished_and_buried_pulls_and_ambiguous_ids
    fb = seed('pull-was-opened', stale: 'branch')
    fb.pick(issue: 44).stale = 'who'
    keys = { where: 'github', repository: 42, what: 'pull-was-opened', stale: 'branch' }
    fb.with(**keys, _id: 3, issue: 45, done: 1)
    fb.with(**keys, _id: 4, issue: 46, tombstone: 'yes')
    fb.with(**keys, _id: 5, issue: 47)
    fb.with(**keys, _id: 6, issue: 48)
    fb.with(_id: 6, what: 'unrelated')
    Fbe::Tombstone.new(fb:).bury!('github', 42, 47)
    scan('branch', fb, 7)
    assert_equal(2, fb.picks(_id: 6).size)
    assert_equal(%w[branch who], fb.pick(issue: 44)['stale'])
    assert_empty(@server.requests.grep(%r{/pulls/}))
  end

  def test_does_not_repair_a_pull_buried_after_a_failed_lookup
    fb = seed('pull-was-opened', stale: 'branch')
    @routes[PULL] = [404, { message: 'Not Found' }]
    scan('branch', fb, 0)
    scan('branch', fb, 6)
    assert_equal(1, @server.requests.count(PULL))
    assert(Fbe::Tombstone.new(fb:).has?('github', 42, 44))
  end

  private

  def seed(what, **extra)
    @routes = {
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' }
    }
    @server = Jp::FakeGithub.new(@routes)
    Factbase.new.with(what:, where: 'github', repository: 42, issue: 44, **extra)
  end

  def scan(field, fb, day)
    @server.run do
      Jp.stub(:today, START + (day * 86_400)) { load_it("fix-missing-#{field}", fb) }
    end
    assert_empty(@server.requests - @routes.keys)
  end
end
