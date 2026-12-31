# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestNameRefreshIdentities < Jp::Test
  using SmartFactbase

  def test_refreshing_a_name_preserves_an_unrelated_issue_with_the_same_id
    fb = Factbase.new
    fb.with(_id: 8, what: 'who-has-name', where: 'github', who: 11, name: 'old', when: Time.utc(2024))
      .with(_id: 8, what: 'issue-was-closed', where: 'github', issue: 73)
      .with(_id: 9, what: 'who-has-name', where: 'github', who: 12, name: 'other', when: Time.utc(2024))
    refresh(fb)
    assert(fb.one?(what: 'issue-was-closed', issue: 73))
    assert(fb.one?(who: 11, name: 'old'))
    assert(fb.one?(who: 12, name: 'fresh'))
  end

  def test_clearing_staleness_preserves_the_other_fact_with_the_shared_id
    fb = Factbase.new
    pull = {
      what: 'pull-was-opened', where: 'github', repository: 42, who: 11, stale: 'who', branch: 'work',
      when: Time.utc(2024), details: 'Pull opened by the contributor.'
    }
    fb.with(_id: 7, what: 'who-has-name', where: 'github', who: 11, name: 'old', when: Time.utc(2024))
      .with(**pull, _id: 8, issue: 70)
      .with(_id: 8, what: 'issue-was-opened', where: 'github', issue: 71)
      .with(**pull, _id: 9, issue: 72)
    refresh(fb)
    assert(fb.one?(what: 'issue-was-opened', issue: 71))
    assert_equal(['who'], fb.pick(issue: 70)['stale'])
    assert_nil(fb.pick(issue: 72)['stale'])
  end

  private

  def refresh(fb)
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /user/11' => { id: 11, login: 'renewed' },
      'GET /user/12' => { id: 12, login: 'fresh' }
    ).run { load_it('who-has-name', fb) }
  end
end
