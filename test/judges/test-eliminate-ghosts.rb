# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestEliminateGhosts < Jp::Test
  using SmartFactbase

  def run_lookup(routes, &)
    server = Jp::FakeGithub.new(routes)
    server.run(&)
    assert_empty(server.requests - routes.keys)
    server.requests
  end
  private :run_lookup

  def test_delete_who_if_user_not_found
    routes = {
      'GET /rate_limit' => { rate: { remaining: 222 } },
      'GET /user/526301' => { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
      'GET /user/526302' => { login: 'yegor257', id: 526_302, type: 'User', site_admin: false },
      'GET /user/404001' => [404, ''],
      'GET /user/404002' => [404, '']
    }
    fb = Factbase.new
    fb.insert.then do |f|
      f._id = 1
      f.where = 'github'
      f.who = 526_301
    end
    fb.insert.then do |f|
      f._id = 2
      f.where = 'github'
      f.who = 404_001
    end
    fb.insert.then do |f|
      f._id = 3
      f.where = 'github'
      f.who = 526_301
    end
    fb.insert.then do |f|
      f._id = 4
      f.where = 'github'
      f.who = 404_002
    end
    fb.insert.then do |f|
      f._id = 5
      f.where = 'github'
      f.who = 526_302
    end
    fb.insert.then do |f|
      f._id = 6
      f.where = 'gitlab'
      f.who = 404_003
    end
    fb.insert.then do |f|
      f._id = 7
      f.where = 'gitlab'
      f.who = 526_303
    end
    fb.insert.then do |f|
      f._id = 8
      f.where = 'github'
    end
    fb.insert.then do |f|
      f._id = 9
      f.where = 'gitlab'
    end
    requests = run_lookup(routes) { load_it('eliminate-ghosts', fb) }
    assert_empty(['GET /user/526301', 'GET /user/526302', 'GET /user/404001', 'GET /user/404002'] - requests)
    assert_equal(7, fb.query('(exists who)').each.to_a.size)
    assert_equal(2, fb.query('(and (exists who) (exists stale))').each.to_a.size)
    assert_equal(2, fb.query('(absent who)').each.to_a.size)
    assert_equal(5, fb.query('(and (eq where "github") (exists who))').each.to_a.size)
    assert_equal(1, fb.query('(and (eq where "github") (absent who))').each.to_a.size)
    assert_equal(2, fb.query('(and (eq where "gitlab") (exists who))').each.to_a.size)
    assert_equal(1, fb.query('(and (eq where "gitlab") (absent who))').each.to_a.size)
  end

  def test_sets_stale_property_after_unique_users
    routes = {
      'GET /rate_limit' => { rate: { remaining: 222 } },
      'GET /user/111' => [404, {}],
      'GET /user/222' => [404, {}],
      'GET /user/333' => { login: 'user333', id: 333, type: 'User' },
      'GET /user/444' => [404, {}]
    }
    fb = Factbase.new
    fb.with(_id: 1, where: 'github', who: 111, what: 'something-a')
      .with(_id: 2, where: 'github', who: 111, what: 'something-b')
      .with(_id: 3, where: 'github', who: 222, what: 'something-c')
      .with(_id: 4, where: 'github', who: 222, what: 'something-d')
      .with(_id: 5, where: 'github', who: 222, what: 'something-e')
      .with(_id: 6, where: 'github', who: 333, what: 'something-f')
      .with(_id: 7, where: 'github', who: 333, what: 'something-g')
      .with(_id: 8, where: 'github', who: 444, what: 'something-h')
      .with(_id: 9, where: 'github', who: 444, what: 'something-i')
      .with(_id: 10, where: 'github', who: 555, what: 'something-j', stale: 'who')
      .with(_id: 11, where: 'github', who: 555, what: 'something-k', stale: 'who')
      .with(_id: 12, where: 'github', who: 555, what: 'something-l', stale: 'who')
    requests = run_lookup(routes) { load_it('eliminate-ghosts', fb) }
    assert_empty(['GET /user/111', 'GET /user/222', 'GET /user/333', 'GET /user/444'] - requests)
    assert_equal(2, fb.picks(where: 'github', who: 111, stale: 'who').count)
    assert_equal(3, fb.picks(where: 'github', who: 222, stale: 'who').count)
    assert_equal(2, fb.picks(where: 'github', who: 444, stale: 'who').count)
    assert_equal(3, fb.picks(where: 'github', who: 555, stale: 'who').count)
    assert(fb.none?(where: 'github', who: 333, stale: 'who'))
    assert(fb.has?(where: 'github', who: 333))
  end

  def test_keeps_sibling_facts_of_a_live_user
    routes = {
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } },
        rate: { remaining: 1000, limit: 1000 }
      },
      'GET /user/777' => { login: 'user777', id: 777, type: 'User' }
    }
    fb = Factbase.new
    fb.with(_id: 1, where: 'github', who: 777, what: 'something-a', stale: 'who')
      .with(_id: 2, where: 'github', who: 777, what: 'something-b')
      .with(_id: 3, where: 'github', who: 777, what: 'something-c')
    assert_includes(run_lookup(routes) { load_it('eliminate-ghosts', fb) }, 'GET /user/777')
    assert_equal(
      1, fb.picks(where: 'github', who: 777, stale: 'who').count,
      'A user answering GitHub in this very run cannot have the rest of its facts retired'
    )
  end

  def test_marks_a_fact_that_is_stale_for_another_reason
    routes = {
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } },
        rate: { remaining: 1000, limit: 1000 }
      },
      'GET /user/888' => [404, {}]
    }
    fb = Factbase.new
    fb.with(_id: 1, where: 'github', who: 888, what: 'something-a', stale: 'repository')
      .with(_id: 2, where: 'github', who: 888, what: 'something-b')
    assert_includes(run_lookup(routes) { load_it('eliminate-ghosts', fb) }, 'GET /user/888')
    assert_equal(
      1, fb.query("(and (eq who 888) (eq stale 'repository') (eq stale 'who'))").each.to_a.size,
      'A fact stale for another reason cannot stay invisible to revive-user when its user is gone'
    )
  end

  def test_writes_the_stale_flags_in_one_transaction
    routes = {
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } },
        rate: { remaining: 1000, limit: 1000 }
      },
      'GET /user/999' => [404, {}]
    }
    fb = Factbase.new
    fb.with(_id: 1, where: 'github', who: 999, what: 'something-a')
      .with(_id: 2, where: 'github', who: 999, what: 'something-b')
    loog = Loog::Buffer.new
    assert_includes(run_lookup(routes) { load_it('eliminate-ghosts', fb, loog:) }, 'GET /user/999')
    assert_includes(
      loog.to_s, 'Txn #',
      'The stale flags of a ghost cannot be written one by one, outside a transaction'
    )
  end

  def test_keeps_user_active_on_forbidden_lookup
    routes = {
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } },
        rate: { remaining: 1000, limit: 1000 }
      },
      'GET /user/29139614' => [403, { message: 'Resource not accessible by integration' }]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, who: 29_139_614, where: 'github')
    assert_includes(run_lookup(routes) { load_it('eliminate-ghosts', fb) }, 'GET /user/29139614')
    fact = fb.query('(eq who 29139614)').each.first
    refute_nil(fact)
    assert_nil(
      fact['stale']&.first,
      'fact must not be marked stale on a transient 403; the cycle should retry on the next run'
    )
  end

  def test_looks_up_forbidden_user_once_per_run
    routes = {
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } },
        rate: { remaining: 1000, limit: 1000 }
      },
      'GET /user/29139614' => [403, { message: 'Resource not accessible by integration' }]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, who: 29_139_614, where: 'github')
      .with(_id: 2, what: 'issue-was-closed', repository: 42, issue: 44, who: 29_139_614, where: 'github')
    assert_equal(1, run_lookup(routes) { load_it('eliminate-ghosts', fb) }.count('GET /user/29139614'))
  end

  def test_keeps_siblings_of_stale_user_when_off_quota
    fb = Factbase.new
    fb.with(_id: 1, where: 'github', who: 555, what: 'something-a', stale: 'who')
      .with(_id: 2, where: 'github', who: 555, what: 'something-b')
      .with(_id: 3, where: 'github', who: 555, what: 'something-c')
    Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { core: { remaining: 7, limit: 5000 } }, rate: { remaining: 7, limit: 5000 } }
    ).run do
      load_it('eliminate-ghosts', fb)
    end
    assert_equal(
      1, fb.picks(where: 'github', who: 555, stale: 'who').count,
      'the siblings of a user nobody checked are retired, while the run was off quota'
    )
  end

  def test_keeps_siblings_of_stale_user_on_forbidden_lookup
    fb = Factbase.new
    fb.with(_id: 1, where: 'github', who: 666, what: 'something-a', stale: 'who')
      .with(_id: 2, where: 'github', who: 666, what: 'something-b')
      .with(_id: 3, where: 'github', who: 666, what: 'something-c')
    Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { core: { remaining: 999, limit: 5000 } }, rate: { remaining: 999 } },
      'GET /user/666' => [403, { message: 'Доступ запрещён' }]
    ).run do
      load_it('eliminate-ghosts', fb)
    end
    assert_equal(
      1, fb.picks(where: 'github', who: 666, stale: 'who').count,
      'the siblings of a user whose lookup was forbidden are retired, while the 403 is transient'
    )
  end
end
