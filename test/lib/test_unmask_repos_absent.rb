# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/patches/unmask_repos'
require_relative '../fake_github'
require_relative '../test__helper'

class TestUnmaskReposAbsent < Jp::Test
  def test_drops_a_repository_that_is_not_found
    $loog = Loog::NULL
    routes = {
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repos/foo/gone' => [404, { message: 'Not Found' }],
      'GET /repos/foo/here' => { full_name: 'foo/here', archived: false }
    }
    server = Jp::FakeGithub.new(routes)
    repositories =
      server.run do
        Fbe.unmask_repos(
          options: Judges::Options.new({ 'repositories' => 'foo/gone,foo/here' }), global: {}, loog: Loog::NULL
        )
      end
    assert_includes(server.requests, 'GET /repos/foo/gone')
    assert_empty(server.requests - routes.keys)
    assert_equal(['foo/here'], repositories, 'a repository GitHub answers 404 for cannot be handed to the judges')
  end

  def test_drops_a_repository_blocked_for_legal_reasons
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/blocked',
      status: 451,
      body: { message: 'Repository access blocked', block: { reason: 'dmca' } }
    )
    stub_github('https://api.github.com/repos/foo/here', body: { full_name: 'foo/here', archived: false })
    $loog = Loog::Buffer.new
    assert_equal(
      ['foo/here'],
      Fbe.unmask_repos(
        options: Judges::Options.new({ 'repositories' => 'foo/blocked,foo/here' }), global: {}, loog: $loog
      ),
      'a repository GitHub answers 451 for cannot be handed to the judges'
    )
    assert_includes($loog.to_s, 'Repository foo/blocked is blocked for legal reasons, dropping it', $loog.to_s)
  end
end
