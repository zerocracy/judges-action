# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestReviveIdentities < Jp::Test
  using SmartFactbase

  def test_a_shared_id_cannot_erase_other_facts_during_user_revival
    shared('user')
  end

  def test_a_shared_id_cannot_erase_other_facts_during_repository_revival
    shared('repository')
  end

  def test_recovers_unidentified_user_facts
    missing('user')
  end

  def test_recovers_unidentified_repository_facts
    missing('repository')
  end

  def test_a_failed_lookup_cannot_erase_another_fact_when_refreshing_the_retry_date
    %w[user repository].each do |kind|
      fb = Factbase.new
      old = Time.utc(2020, 1, 1)
      checked = "#{kind}_revival_checked"
      fb.with(**stale(kind), _id: 8, issue: 15, checked => old)
      fb.with(_id: 8, what: 'issue-was-closed', where: 'github', issue: 16)
      revive(fb, kind, 404)
      assert(fb.one?(issue: 16, _id: 8))
      assert_equal([old], fb.pick(issue: 15)[checked])
    end
  end

  private

  def stale(kind)
    field = kind == 'user' ? 'who' : 'repository'
    { what: 'issue-was-opened', where: 'github', field => 42, stale: field }
  end

  def shared(kind)
    fb = Factbase.new
    fb.with(**stale(kind), _id: 8, issue: 15)
    fb.with(_id: 8, what: 'issue-was-closed', where: 'github', issue: 16)
    fb.with(**stale(kind), _id: 9, issue: 17)
    revive(fb, kind)
    assert(fb.one?(issue: 16, what: 'issue-was-closed', _id: 8))
    assert(fb.one?(**stale(kind), issue: 15, _id: 8))
    assert_nil(fb.pick(issue: 17)['stale'])
  end

  def missing(kind)
    fb = Factbase.new
    fb.with(_id: 10, what: 'issue-was-closed', where: 'github', issue: 16)
    [15, 17].each { |issue| fb.with(**stale(kind), issue:) }
    revive(fb, kind)
    facts = fb.picks(what: 'issue-was-opened')
    assert_equal([15, 17], facts.map(&:issue).sort!)
    assert(facts.none? { |f| f['stale'] })
    assert_equal(3, fb.query('(exists _id)').each.to_set(&:_id).size)
  end

  def revive(fb, kind, reply = { id: 42, login: 'example', full_name: 'org/example' })
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /user/42' => reply, 'GET /repositories/42' => reply
    ).run { load_it("revive-#{kind}", fb) }
  end
end
