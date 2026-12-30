# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../lib/today'
require_relative '../fake_github'
require_relative '../test__helper'

class TestIdentityRefresh < Jp::Test
  using SmartFactbase

  { 'who-has-name' => 5, 'who-is-alive' => 2 }.each do |judge, days|
    define_method("test_#{judge}_uses_the_full_observation_time") do
      today = Time.utc(2026, 1, 8, 12, 0, 0, 750_000)
      boundary = today - (days * 86_400)
      fb = Factbase.new
      [boundary - 0.25, boundary, boundary + 0.25].each_with_index do |stamp, i|
        fb.with(_id: i + 1, what: 'who-has-name', where: 'github', who: i + 41, name: 'alice', when: stamp)
      end
      server = Jp::FakeGithub.new(
        'GET /rate_limit' => { rate: { remaining: 1000 } },
        'GET /user/41' => { login: 'bob' }
      )
      server.run { Jp.stub(:today, today) { load_it(judge, fb) } }
      assert_equal(['GET /user/41'], server.requests.grep(%r{/user/}))
    end
  end
end
