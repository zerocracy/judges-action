# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../../lib/nick_of'
require_relative '../fake_github'
require_relative '../test__helper'

class TestNickOf < Jp::Test
  def test_propagates_error_on_forbidden_user_lookup
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 222 } },
      'GET /user/29139614' => [403, { message: 'Resource not accessible by integration' }]
    ).run do
      assert_raises(Fbe::Error) { Jp.nick_of(29_139_614, loog: Loog::NULL) }
    end
  end

  def test_propagates_error_on_not_found_user_lookup
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 222 } },
      'GET /user/29139614' => [404, { message: 'Not Found' }]
    ).run do
      assert_raises(Fbe::Error) { Jp.nick_of(29_139_614, loog: Loog::NULL) }
    end
  end

  def test_routes_each_resolved_login_to_the_callers_log
    custom = Loog::Buffer.new
    default = Loog::Buffer.new
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 222 } },
      'GET /user/221' => { login: 'GreenFox' },
      'GET /user/322' => { login: 'BlueBird' }
    )
    logging(default) do
      server.run do
        assert_equal('greenfox', Jp.nick_of(221, loog: custom))
        assert_equal('bluebird', Jp.nick_of(322))
      end
    end
    assert_includes(custom.to_s, 'User #221 is actually @greenfox')
    refute_includes(custom.to_s, 'User #322')
    assert_includes(default.to_s, 'User #322 is actually @bluebird')
    refute_includes(default.to_s, 'User #221 is actually @greenfox')
  end

  private

  def logging(default)
    previous = [$options, $global, $loog]
    $options = Judges::Options.new({})
    $global = {}
    $loog = default
    yield
  ensure
    $options, $global, $loog = previous
  end
end
