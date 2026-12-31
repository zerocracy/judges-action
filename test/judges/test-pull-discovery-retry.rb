# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/tombstone'
require 'uri'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPullDiscoveryRetry < Jp::Test
  using SmartFactbase

  def test_the_earliest_opening_survives_a_retry
    check(
      'find-earliest-issue', Factbase.new,
      'GET /repos/foo/foo/issues?direction=asc&page=1&per_page=1&sort=created&state=all' => [pull]
    )
  end

  def test_the_latest_opening_survives_a_retry
    check(
      'find-latest-issue', Factbase.new,
      'GET /repos/foo/foo/issues?direction=desc&page=1&per_page=1&sort=created&state=all' => [pull]
    )
  end

  def test_a_search_retries_the_incomplete_pull_even_after_a_later_result_succeeded
    query = URI.encode_www_form_component('repo:foo/foo type:pull created:>=2025-09-27')
    fb = Factbase.new.with(what: 'pull-was-opened', issue: 1, where: 'github', repository: 42)
    check(
      'find-all-issues', fb,
      'GET /repos/foo/foo/issues/1' => { created_at: pull[:created_at] },
      "GET /search/issues?order=asc&per_page=100&q=#{query}&sort=created" => {
        total_count: 2, items: [pull, pull.merge(number: 3)]
      },
      'GET /repos/foo/foo/pulls/3' => { number: 3, head: { ref: 'next' } }
    )
    assert(fb.one?(what: 'pull-was-opened', issue: 3, branch: 'next'))
  end

  private

  def pull
    { number: 2, pull_request: { url: 'pull' }, user: { id: 13 }, created_at: '2025-09-27T06:03:16Z' }
  end

  def check(judge, fb, listing)
    repo = { id: 42, full_name: 'foo/foo' }
    path = 'GET /repos/foo/foo/pulls/2'
    routes = {
      'GET /rate_limit' => {
        rate: { remaining: 1000, limit: 1000 }, resources: { search: { remaining: 30, limit: 30 } }
      },
      'GET /repos/foo/foo' => repo,
      'GET /repositories/42' => repo,
      'GET /user/13' => { id: 13, login: 'alice' },
      **listing
    }
    Jp::FakeGithub.new(routes.merge(path => 403)).run { load_it(judge, fb) }
    assert(fb.none?(what: 'pull-was-opened', issue: 2))
    refute(Fbe::Tombstone.new(fb:).has?('github', 42, 2))
    server = Jp::FakeGithub.new(routes.merge(path => { number: 2, head: { ref: 'work' } }))
    server.run { load_it(judge, fb) }
    assert_includes(server.requests, path)
    assert(fb.one?(what: 'pull-was-opened', issue: 2, branch: 'work', who: 13))
    assert_match(/alice/, fb.pick(what: 'pull-was-opened', issue: 2).details)
  end
end
