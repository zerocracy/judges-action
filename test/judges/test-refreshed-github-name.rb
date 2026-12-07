# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../lib/today'
require_relative '../fake_github'
require_relative '../test__helper'

class TestRefreshedGithubName < Jp::Test
  using SmartFactbase

  def test_refresh_replaces_the_old_handle_in_the_fact_details
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', where: 'github', who: 42)
    lookup(fb, 'first-login', Time.utc(2025, 1, 1))
    lookup(fb, 'new-login', Time.utc(2025, 1, 7))
    fact = fb.pick(what: 'who-has-name')
    assert_equal(['new-login'], fact['name'])
    assert_equal(['We found out that the user #42 is known in GitHub as @new-login.'], fact['details'])
  end

  private

  def lookup(fb, nick, today)
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /user/42' => { id: 42, login: nick }
    ).run { Jp.stub(:today, today) { load_it('who-has-name', fb) } }
  end
end
