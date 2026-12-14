# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestFindEarliestIssue < Jp::Test
  using SmartFactbase

  PAGE = 'GET /repos/foo/foo/issues?direction=asc&page=1&per_page=1&sort=created&state=all'
  REPOSITORY = { id: 42, name: 'foo', full_name: 'foo/foo' }.freeze

  def scan(fb, routes)
    routes = {
      'GET /repos/foo/foo' => REPOSITORY,
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } },
        rate: { remaining: 1000, limit: 1000 }
      }
    }.merge(routes)
    server = Jp::FakeGithub.new(routes)
    server.run { load_it('find-earliest-issue', fb) }
    assert_empty(server.requests - routes.keys)
    server.requests
  end
  private :scan

  def test_find_earliest_issue
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [
        {
          id: 123, number: 3, title: 'Some title', user: { id: 44, login: 'user' },
          created_at: '2025-09-27 05:03:16 UTC'
        }
      ],
      'GET /user/44' => { id: 44, login: 'user' }
    }
    fb = Factbase.new
    assert_includes(scan(fb, routes), PAGE)
    assert_equal(2, fb.all.size)
    assert(
      fb.one?(
        what: 'issue-was-opened', issue: 3, repository: 42, where: 'github',
        who: 44, when: Time.parse('2025-09-27 05:03:16 UTC'),
        details: 'The issue foo/foo#3 is the earliest we found, opened by @user.'
      )
    )
    assert(fb.one?(what: 'iterate', earliest_issue_was_found: 3, repository: 42, where: 'github'))
  end

  def test_find_earliest_pull
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [
        {
          id: 123, number: 3, title: 'Some title', user: { id: 44, login: 'user' },
          pull_request: { merged_at: '2025-09-27 07:03:00 UTC' }, created_at: '2025-09-27 06:03:16 UTC'
        }
      ],
      'GET /repos/foo/foo/pulls/3' => { id: 1235, number: 3, head: { ref: '2' } },
      'GET /user/44' => { id: 44, login: 'user' }
    }
    fb = Factbase.new
    assert_includes(scan(fb, routes), PAGE)
    assert_equal(2, fb.all.size)
    assert(
      fb.one?(
        what: 'pull-was-opened', issue: 3, repository: 42, where: 'github',
        who: 44, branch: '2', when: Time.parse('2025-09-27 06:03:16 UTC'),
        details: 'The issue foo/foo#3 is the earliest we found, opened by @user.'
      )
    )
    assert(fb.one?(what: 'iterate', earliest_issue_was_found: 3, repository: 42, where: 'github'))
  end

  def test_not_found_earliest_issue
    routes = { 'GET /repositories/42' => REPOSITORY, PAGE => [] }
    fb = Factbase.new
    assert_includes(scan(fb, routes), PAGE)
    assert_equal(0, fb.all.size)
  end

  def test_if_earliest_issue_exist
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [
        {
          id: 123, number: 3, title: 'Some title', user: { id: 44, login: 'user' },
          created_at: '2025-09-27 07:03:16 UTC'
        }
      ]
    }
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'issue-was-opened', issue: 3, repository: 42, where: 'github',
      who: 44, when: Time.parse('2025-09-27 07:03:16 UTC'),
      details: 'The issue foo/foo#3 has been opened by @user.'
    )
    assert_includes(scan(fb, routes), PAGE)
    assert_equal(2, fb.all.size)
    assert(
      fb.one?(
        _id: 1, what: 'issue-was-opened', issue: 3, repository: 42, where: 'github',
        who: 44, when: Time.parse('2025-09-27 07:03:16 UTC'),
        details: 'The issue foo/foo#3 has been opened by @user.'
      )
    )
    assert(fb.one?(what: 'iterate', earliest_issue_was_found: 3, repository: 42, where: 'github'))
  end

  def test_if_find_earliest_issue_already_found
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'issue-was-opened', issue: 3, repository: 42, where: 'github',
      who: 44, when: Time.parse('2025-09-27 07:03:16 UTC'),
      details: 'The issue foo/foo#3 has been opened by @user.'
    ).with(
      _id: 2, what: 'iterate', where: 'github', repository: 42, earliest_issue_was_found: 3
    )
    refute_includes(scan(fb, {}), PAGE)
    assert_equal(2, fb.all.size)
    assert(fb.one?(what: 'iterate', earliest_issue_was_found: 3, repository: 42, where: 'github'))
  end

  def test_rescues_not_found_on_pull_request_lookup
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [
        {
          id: 123, number: 3, title: 'Some title', user: { id: 44, login: 'user' },
          pull_request: { merged_at: '2025-09-27 07:03:00 UTC' }, created_at: '2025-09-27 06:03:16 UTC'
        }
      ],
      'GET /repos/foo/foo/pulls/3' => [
        404, {
          message: 'Not Found',
          documentation_url: 'https://docs.github.com/rest/pulls/pulls#get-a-pull-request',
          status: '404'
        }
      ]
    }
    fb = Factbase.new
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/pulls/3')
    assert(
      fb.one?(what: 'iterate', earliest_issue_was_found: 3, repository: 42, where: 'github'),
      'cursor must advance to the issue number after a 404 on Fbe.octo.pull_request'
    )
  end

  def test_rescues_not_found_on_list_issues
    routes = { 'GET /repositories/42' => REPOSITORY, PAGE => [404, { message: 'Not Found' }] }
    fb = Factbase.new
    assert_includes(scan(fb, routes), PAGE)
    assert_equal(0, fb.all.size, 'no facts must be written when list_issues 404s')
  end

  def test_rescues_forbidden_on_list_issues
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [403, { message: 'Resource not accessible by integration' }]
    }
    fb = Factbase.new
    assert_includes(scan(fb, routes), PAGE)
    assert_equal(0, fb.all.size, 'no facts must be written when list_issues 403s — next cycle will retry')
  end

  def test_rescues_forbidden_on_pull_request_lookup
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [
        {
          id: 123, number: 3, title: 'Some title', user: { id: 44, login: 'user' },
          pull_request: { merged_at: '2025-09-27 07:03:00 UTC' }, created_at: '2025-09-27 06:03:16 UTC'
        }
      ],
      'GET /repos/foo/foo/pulls/3' => [403, { message: 'Resource not accessible by integration' }]
    }
    fb = Factbase.new
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/pulls/3')
    refute(
      fb.one?(what: 'issue-was-lost', where: 'github', repository: 42, issue: 3),
      'forbidden error must not produce an issue-was-lost tombstone'
    )
  end

  def test_rescues_deprecated_on_pull_request_lookup
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [
        {
          id: 123, number: 4, title: 'Some title', user: { id: 44, login: 'user' },
          pull_request: { merged_at: '2025-09-27 07:03:00 UTC' }, created_at: '2025-09-27 06:03:16 UTC'
        }
      ],
      'GET /repos/foo/foo/pulls/4' => [
        410,
        { message: 'Gone', documentation_url: 'https://docs.github.com/rest/using-the-rest-api' }
      ]
    }
    fb = Factbase.new
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/pulls/4')
    assert(
      fb.one?(what: 'iterate', earliest_issue_was_found: 4, repository: 42, where: 'github'),
      'cursor must advance to the issue number after a 410 on Fbe.octo.pull_request'
    )
  end

  def test_rescues_not_found_on_repo_name_lookup
    routes = { 'GET /repositories/42' => [404, { message: 'Not Found' }] }
    fb = Factbase.new
    assert_includes(scan(fb, routes), 'GET /repositories/42')
    assert_empty(
      fb.query("(eq what 'issue-was-opened')").each.to_a,
      'A vanished repository must produce no facts and must not abort the judge'
    )
  end

  def test_rescues_server_error_on_list_issues
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/issues?direction=asc&page=1&per_page=1&sort=created&state=all',
      status: 502,
      body: { message: 'Bad Gateway' }
    )
    fb = Factbase.new
    load_it('find-earliest-issue', fb)
    assert_equal(0, fb.all.size, 'no facts must be written when list_issues answers 502 — next cycle will retry')
  end
end
