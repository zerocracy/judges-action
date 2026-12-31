# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestRevivalOrder < Jp::Test
  using SmartFactbase

  def test_recovering_a_user_does_not_revive_a_missing_repository
    results = []
    %w[erase-repository find-missing-issues milestone-was-set].each do |judge|
      fb = missing(judge)
      Jp::FakeGithub.new(
        'GET /rate_limit' => { rate: { remaining: 222 } },
        'GET /user/123' => { id: 123, login: 'alice' }
      ).run { load_it('revive-user', fb) }
      assert_equal(['repository'], fb.pick(issue: 46)['stale'], judge)
      assert_equal(['issue'], fb.pick(issue: 47)['stale'], judge)
      results << fb.pick(issue: 45)['stale']
    end
    assert_equal([['repository']] * 3, results)
  end

  def test_recovering_a_repository_keeps_a_missing_user_marked
    fb = missing('erase-repository')
    assert_equal(%w[who repository], fb.pick(issue: 45)['stale'])
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 222 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' }
    ).run { load_it('revive-repository', fb) }
    assert_nil(fb.pick(issue: 44)['stale'])
    assert_equal(['who'], fb.pick(issue: 45)['stale'])
  end

  private

  def missing(judge)
    fb = Factbase.new
    fb.with(_id: 1, where: 'github', repository: 42, issue: 44, what: 'issue-was-opened')
      .with(_id: 2, where: 'github', repository: 42, issue: 45, what: 'issue-was-opened', who: 123, stale: 'who')
      .with(_id: 3, where: 'github', repository: 42, issue: 46, what: 'issue-was-opened', stale: 'repository')
      .with(_id: 4, where: 'gitlab', repository: 42, issue: 47, what: 'issue-was-opened', stale: 'issue')
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 222 } },
      'GET /repositories/42' => [404, { message: 'Not Found' }]
    ).run { load_it(judge, fb) }
    fb
  end
end
