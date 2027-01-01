# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestReviveRepository < Jp::Test
  using SmartFactbase

  def test_only_checks_and_revives_github_repositories
    old = Time.utc(2020, 1, 1)
    fb = Factbase.new
    fb.with(_id: 1, where: 'github', repository: 42, stale: 'repository')
      .with(_id: 2, where: 'gitlab', repository: 42, stale: 'repository', repository_revival_checked: old)
      .with(_id: 3, where: 'gitlab', repository: 43, stale: 'repository')
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 222 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/43' => { id: 43, full_name: 'foo/bar' }
    )
    server.run { load_it('revive-repository', fb) }
    assert_equal(['GET /repositories/42'], server.requests.grep(%r{^GET /repositories/}))
    assert_nil(fb.pick(_id: 1)['stale'])
    assert_equal(['repository'], fb.pick(_id: 2)['stale'])
    assert_equal([old], fb.pick(_id: 2)['repository_revival_checked'])
    assert_equal(['repository'], fb.pick(_id: 3)['stale'])
  end

  def test_revives_repository_that_answers_again
    seed = Random.new_seed
    repo = Random.new(seed).rand(1..999_999)
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: repo, where: 'github', stale: 'repository')
    Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      "GET /repositories/#{repo}" => { id: repo, name: 'żółw', full_name: 'foo/żółw' }
    ).run do
      load_it('revive-repository', fb)
    end
    assert_nil(
      fb.pick(repository: repo)['stale'],
      "the repository ##{repo} stayed stale although GitHub answered it, seed #{seed}"
    )
  end
end
