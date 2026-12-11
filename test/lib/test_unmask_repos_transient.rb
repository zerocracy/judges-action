# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/patches/unmask_repos'
require_relative '../fake_github'
require_relative '../test__helper'

class TestUnmaskReposTransient < Jp::Test
  def test_survives_a_server_error_while_checking_archived
    $loog = Loog::NULL
    repositories =
      Jp::FakeGithub.new(
        'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
        'GET /repos/foo/sick' => [500, { message: 'Server Error' }],
        'GET /repos/foo/here' => { full_name: 'foo/here', archived: false }
      ).run do
        Fbe.unmask_repos(
          options: Judges::Options.new({ 'repositories' => 'foo/sick,foo/here' }), global: {}, loog: Loog::NULL
        ).sort
      end
    assert_equal(%w[foo/here foo/sick], repositories, 'one server error cannot take down the whole expansion')
  end
end
