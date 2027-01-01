# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/tombstone'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPullWasOpened < Jp::Test
  using SmartFactbase

  def run_lookup(fb, path, status)
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44' => {
        number: 44, state: 'open', pull_request: { url: 'https://api.github.com/repos/foo/foo/pulls/44' },
        user: { id: 421, login: 'user' }, created_at: '2025-09-30T15:35:30Z'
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

  def test_recovers_the_pull_author_from_reward_and_penalty_references
    fb = Factbase.new
    routes = {
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' }
    }
    events = %w[code-review-was-rewarded code-contribution-was-rewarded bad-branch-name-was-punished]
    events.each_with_index do |what, i|
      issue = 44 + i
      author = 321 + i
      fb.with(_id: i + 1, what:, repository: 42, issue:, where: 'github', who: i.zero? ? 987 : author)
      url = "https://api.github.com/repos/foo/foo/pulls/#{issue}"
      routes["GET /repos/foo/foo/issues/#{issue}"] = {
        number: issue, pull_request: { url: }, user: { id: author }, created_at: '2025-09-30T15:35:30Z'
      }
      routes["GET /repos/foo/foo/pulls/#{issue}"] = { head: { ref: "fix-#{issue}" } }
      routes["GET /user/#{author}"] = { id: author, login: "author#{i}" }
    end
    Jp::FakeGithub.new(routes).run { load_it('pull-was-opened', fb) }
    openings = fb.query("(eq what 'pull-was-opened')").each.map { |fact| [fact.issue, fact.who] }
    assert_equal([[44, 321], [45, 322], [46, 323]], openings.sort)
  end

  def test_a_reference_to_a_regular_issue_does_not_bury_it
    fb = Factbase.new
    fb.with(_id: 1, what: 'code-review-was-rewarded', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    path = 'GET /repos/foo/foo/issues/44'
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      path => { number: 44, state: 'open', created_at: '2025-09-30T15:35:30Z', user: { id: 421 } },
      'GET /repos/foo/foo/pulls/44' => 404
    )
    server.run { load_it('pull-was-opened', fb) }
    assert_includes(server.requests, path)
    refute(Fbe::Tombstone.new(fb:).has?('github', 42, 44))
    assert_nil(fb.pick(what: 'issue-was-opened')['stale'])
    assert(fb.none?(what: 'pull-was-opened'))
    refute_includes(server.requests, 'GET /repos/foo/foo/pulls/44')
  end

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
end
