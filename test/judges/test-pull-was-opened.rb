# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPullWasOpened < Jp::Test
  using SmartFactbase

  def run_lookup(fb, path, status)
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44' => {
        number: 44, state: 'open', user: { id: 421, login: 'user' }, created_at: '2025-09-30T15:35:30Z'
      },
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } }
    }
    routes[path] = [status, { message: status == 403 ? 'Resource not accessible by integration' : 'Not Found' }]
    server = Jp::FakeGithub.new(routes)
    server.run { load_it('pull-was-opened', fb) }
    assert_includes(server.requests, path)
    assert_empty(server.requests - routes.keys)
  end
  private :run_lookup

  def test_rescues_forbidden_on_issue_lookup
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-reviewed', repository: 42, issue: 44, where: 'github')
    run_lookup(fb, 'GET /repos/foo/foo/issues/44', 403)
    assert(
      fb.one?(what: 'pull-was-reviewed', repository: 42, issue: 44, where: 'github'),
      'seed fact must remain in factbase'
    )
    refute(
      fb.one?(what: 'pull-was-reviewed', repository: 42, issue: 44, where: 'github', stale: 'issue'),
      '403 is transient — fact must NOT be marked stale; next cycle will retry the issue lookup'
    )
  end

  def test_rescues_not_found_on_pull_request_lookup
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-reviewed', repository: 42, issue: 44, where: 'github')
    run_lookup(fb, 'GET /repos/foo/foo/pulls/44', 404)
    refute(
      fb.one?(what: 'pull-was-opened', repository: 42, issue: 44, where: 'github'),
      'partial pull-was-opened fact must be rolled back when the pull_request lookup 404s'
    )
    assert(
      fb.one?(what: 'pull-was-reviewed', repository: 42, issue: 44, where: 'github', stale: 'issue'),
      'a 404 on the follow-up pull_request lookup must mark the seed fact as stale'
    )
  end

  def test_rescues_forbidden_on_pull_request_lookup
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-reviewed', repository: 42, issue: 44, where: 'github')
    run_lookup(fb, 'GET /repos/foo/foo/pulls/44', 403)
    refute(
      fb.one?(what: 'pull-was-opened', repository: 42, issue: 44, where: 'github'),
      'partial pull-was-opened fact must be rolled back when the pull_request lookup 403s'
    )
    refute(
      fb.one?(what: 'issue-was-lost', repository: 42, issue: 44, where: 'github'),
      '403 is transient — the issue must NOT be marked lost; next cycle will retry'
    )
  end

  def test_rescues_not_found_on_repo_name_lookup
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-reviewed', repository: 42, issue: 44, where: 'github')
    run_lookup(fb, 'GET /repositories/42', 404)
    assert_empty(
      fb.query("(eq what 'pull-was-opened')").each.to_a,
      'A vanished repository must produce no facts and must not abort the judge'
    )
  end

  def test_opens_pull_known_only_from_its_review
    assert_equal([44], opened_after(44 => { what: 'code-was-reviewed' }), 'a reviewed pull got no opening')
  end

  def test_skips_done_pull
    assert_empty(opened_after(45 => { what: 'pull-was-merged', done: 1 }), 'a done pull got an opening')
  end

  def test_skips_buried_pull
    assert_empty(opened_after(46 => { what: 'pull-was-merged', tombstone: 'yes' }), 'a buried pull got an opening')
  end

  def test_opens_only_live_pull_next_to_closed_out_ones
    issues =
      opened_after(
        44 => { what: 'code-was-reviewed' },
        45 => { what: 'pull-was-merged', done: 1 },
        46 => { what: 'pull-was-merged', tombstone: 'yes' }
      )
    assert_equal([44], issues, 'a closed out pull got an opening')
  end

  private

  def opened_after(facts)
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/user/421', body: { id: 421, login: 'user' })
    fb = Factbase.new
    facts.each_with_index do |(n, extra), i|
      stub_github(
        "https://api.github.com/repos/foo/foo/issues/#{n}",
        body: { number: n, user: { id: 421, login: 'user' }, created_at: Time.parse('2025-09-30 15:35:30 UTC') }
      )
      stub_github("https://api.github.com/repos/foo/foo/pulls/#{n}", body: { number: n, head: { ref: "b#{n}" } })
      fb.with(_id: i + 1, repository: 42, issue: n, where: 'github', **extra)
    end
    load_it('pull-was-opened', fb)
    fb.query('(eq what "pull-was-opened")').each.map(&:issue)
  end
end
