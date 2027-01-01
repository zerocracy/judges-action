# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../lib/ghost'
require_relative '../fake_github'
require_relative '../test__helper'

class TestAuthorGhost < Jp::Test
  using SmartFactbase

  def test_identifies_only_the_ghost_account
    assert(Jp.ghost?(10_137))
    refute(Jp.ghost?(44))
    refute(Jp.ghost?(nil))
  end

  def test_does_not_credit_an_issue_to_the_ghost_account
    recover('issue')
  end

  def test_does_not_credit_a_pull_to_the_ghost_account
    recover('pull')
  end

  private

  def routes_for(kind)
    routes = {
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } },
        rate: { remaining: 1000, limit: 1000 }
      },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /user/44' => { id: 44, login: 'user', type: 'User' }
    }
    [[45, 10_137, 'ghost'], [46, 44, 'user']].each do |number, id, login|
      body = { number:, user: { id:, login: }, created_at: '2025-09-27 06:03:16 UTC' }
      if kind == 'pull'
        body[:pull_request] = { url: "https://api.github.com/repos/foo/foo/pulls/#{number}" }
        routes["GET /repos/foo/foo/pulls/#{number}"] = { head: { ref: "feature-#{number}" } }
      end
      routes["GET /repos/foo/foo/issues/#{number}"] = body
    end
    routes
  end

  def recover(kind)
    routes = routes_for(kind)
    server = Jp::FakeGithub.new(routes)
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'issue-was-opened', repository: 42, issue: 47, where: 'github')
    server.run { load_it('find-missing-issues', fb) }
    gone = fb.pick(issue: 45)
    assert_nil(gone['who'])
    assert_equal('who', gone.stale)
    assert_equal("#{kind}-was-opened", gone.what)
    assert_includes(gone.details, 'a user who has deleted the account')
    live = fb.pick(issue: 46)
    assert_equal(44, live.who)
    assert_nil(live['stale'])
    assert_equal("#{kind}-was-opened", live.what)
    refute_includes(server.requests, 'GET /user/10137')
    assert_empty(server.requests - routes.keys)
    expected = kind == 'pull' ? %w[feature-45 feature-46] : [nil, nil]
    assert_equal(expected, [gone, live].map { |f| f['branch']&.first })
  end
end
