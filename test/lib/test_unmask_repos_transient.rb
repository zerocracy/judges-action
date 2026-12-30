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

  def test_keeps_a_repository_until_the_archive_check_succeeds
    previous = $loog
    $loog = Loog::Buffer.new
    path = 'GET /repos/foo/pending'
    routes = {
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repos/foo/old' => { full_name: 'foo/old', archived: true },
      'GET /repos/foo/here' => { full_name: 'foo/here', archived: false },
      'GET /repos/foo/gone' => [404, { message: 'Not Found' }],
      path => [403, { message: 'Forbidden' }]
    }
    server = Jp::FakeGithub.new(routes)
    options = Judges::Options.new({ 'repositories' => 'foo/old,foo/pending,foo/gone,foo/here' })
    server.run do
      assert_equal(%w[foo/here foo/pending], active(options))
      assert_match(%r{foo/pending.*Forbidden}i, $loog.to_s)
      assert_equal(1, server.requests.count(path))
      routes[path] = { full_name: 'foo/pending', archived: true }
      assert_equal(%w[foo/here], active(options))
    end
    assert_equal(2, server.requests.count(path))
  ensure
    $loog = previous
  end

  private

  def active(options)
    Fbe.unmask_repos(options:, global: {}, loog: $loog).sort
  end
end
