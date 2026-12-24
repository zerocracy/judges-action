# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestFindLatestIssue < Jp::Test
  using SmartFactbase

  PAGE = 'GET /repos/foo/foo/issues?direction=desc&page=1&per_page=1&sort=created&state=all'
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
    server.run { load_it('find-latest-issue', fb) }
    assert_empty(server.requests - routes.keys)
    server.requests
  end
  private :scan

  def test_find_latest_issue
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [
        {
          id: 123,
          number: 547,
          title: 'Some title',
          user: { id: 44, login: 'user' },
          created_at: '2025-09-14 20:03:16 UTC'
        }
      ],
      'GET /user/44' => { id: 44, login: 'user' }
    }
    fb = Factbase.new
    assert_includes(scan(fb, routes), PAGE)
    assert_equal(2, fb.all.size)
    assert(
      fb.one?(
        what: 'issue-was-opened', issue: 547, repository: 42, where: 'github',
        who: 44, when: Time.parse('2025-09-14 20:03:16 UTC'),
        details: 'The issue foo/foo#547 is the latest we found, opened by @user.'
      )
    )
    assert(fb.one?(what: 'iterate', latest_issue_was_found: 547, repository: 42, where: 'github'))
  end

  def test_find_latest_pull
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [
        {
          id: 123,
          number: 548,
          title: 'Some title',
          user: { id: 44, login: 'user' },
          pull_request: { merged_at: '2025-09-14 20:03:16 UTC' },
          created_at: '2025-09-14 20:03:16 UTC'
        }
      ],
      'GET /repos/foo/foo/pulls/548' => {
        id: 1234,
        number: 548,
        head: { ref: '547' }
      },
      'GET /user/44' => { id: 44, login: 'user' }
    }
    fb = Factbase.new
    assert_includes(scan(fb, routes), PAGE)
    assert_equal(2, fb.all.size)
    assert(
      fb.one?(
        what: 'pull-was-opened', issue: 548, repository: 42, where: 'github',
        who: 44, branch: '547', when: Time.parse('2025-09-14 20:03:16 UTC'),
        details: 'The issue foo/foo#548 is the latest we found, opened by @user.'
      )
    )
    assert(fb.one?(what: 'iterate', latest_issue_was_found: 548, repository: 42, where: 'github'))
  end

  def test_names_found_issue_latest_in_details
    WebMock.disable_net_connect!
    rate_limit_up
    seed = Random.new_seed
    number = Random.new(seed).rand(1..99_999)
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/issues?direction=desc&page=1&per_page=1&sort=created&state=all',
      body: [
        {
          id: 123, number:, title: 'Последняя задача 最新', user: { id: 44, login: 'user' },
          created_at: '2025-09-14 20:03:16 UTC'
        }
      ]
    )
    stub_github('https://api.github.com/user/44', body: { id: 44, login: 'user' })
    fb = Factbase.new
    load_it('find-latest-issue', fb)
    assert_equal(
      "The issue foo/foo##{number} is the latest we found, opened by @user.",
      fb.query("(eq what 'issue-was-opened')").each.first.details,
      "details of the issue ##{number} do not name it the latest one, seed is #{seed}"
    )
  end

  def test_not_found_latest_issue
    routes = { 'GET /repositories/42' => REPOSITORY, PAGE => [] }
    fb = Factbase.new
    assert_includes(scan(fb, routes), PAGE)
    assert_equal(0, fb.all.size)
  end

  def test_if_latest_issue_exist
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [
        {
          id: 123,
          number: 547,
          title: 'Some title',
          user: { id: 44, login: 'user' },
          created_at: '2025-09-14 20:03:16 UTC'
        }
      ]
    }
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'issue-was-opened', issue: 547, repository: 42, where: 'github',
      who: 44, when: Time.parse('2025-09-14 20:03:16 UTC'),
      details: 'The issue foo/foo#547 has been opened by @user.'
    )
    assert_includes(scan(fb, routes), PAGE)
    assert_equal(2, fb.all.size)
    assert(
      fb.one?(
        _id: 1, what: 'issue-was-opened', issue: 547, repository: 42, where: 'github',
        who: 44, when: Time.parse('2025-09-14 20:03:16 UTC'),
        details: 'The issue foo/foo#547 has been opened by @user.'
      )
    )
    assert(fb.one?(what: 'iterate', latest_issue_was_found: 547, repository: 42, where: 'github'))
  end

  def test_if_find_latest_issue_already_found
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [
        {
          id: 123, number: 547, title: 'Some title', user: { id: 44, login: 'user' },
          created_at: '2025-09-14 20:03:16 UTC'
        }
      ]
    }
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'issue-was-opened', issue: 547, repository: 42, where: 'github',
      who: 44, when: Time.parse('2025-09-14 20:03:16 UTC'),
      details: 'The issue foo/foo#547 has been opened by @user.'
    ).with(
      _id: 2, what: 'iterate', where: 'github', repository: 42, latest_issue_was_found: 547
    )
    assert_includes(scan(fb, routes), PAGE)
    assert_equal(2, fb.all.size)
    assert(fb.one?(what: 'iterate', latest_issue_was_found: 547, repository: 42, where: 'github'))
  end

  def test_advances_marker_to_newer_issue
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [
        {
          id: 124, number: 560, title: 'Новая задача', user: { id: 44, login: 'user' },
          created_at: '2025-10-02 08:11:40 UTC'
        }
      ],
      'GET /user/44' => { id: 44, login: 'user' }
    }
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'issue-was-opened', issue: 547, repository: 42, where: 'github',
      who: 44, when: Time.parse('2025-09-14 20:03:16 UTC'),
      details: 'The issue foo/foo#547 has been opened by @user.'
    ).with(
      _id: 2, what: 'iterate', where: 'github', repository: 42, latest_issue_was_found: 547
    )
    assert_includes(scan(fb, routes), PAGE)
    assert(
      fb.one?(what: 'iterate', latest_issue_was_found: 560, repository: 42, where: 'github'),
      'marker is not advanced to the newer issue foo/foo#560'
    )
  end

  def test_records_newer_issue_after_marker
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [
        {
          id: 124, number: 560, title: '', user: { id: 44, login: 'user' },
          created_at: '2025-10-02 08:11:40 UTC'
        }
      ],
      'GET /user/44' => { id: 44, login: 'user' }
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'iterate', where: 'github', repository: 42, latest_issue_was_found: 547)
    assert_includes(scan(fb, routes), PAGE)
    assert(
      fb.one?(
        what: 'issue-was-opened', issue: 560, repository: 42, where: 'github',
        who: 44, when: Time.parse('2025-10-02 08:11:40 UTC')
      ),
      'newer issue foo/foo#560 is not recorded while marker is 547'
    )
  end

  def test_rescues_not_found_on_pull_request_lookup
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [
        {
          id: 123, number: 548, title: 'Some title', user: { id: 44, login: 'user' },
          pull_request: { merged_at: '2025-09-14 20:03:16 UTC' }, created_at: '2025-09-14 20:03:16 UTC'
        }
      ],
      'GET /repos/foo/foo/pulls/548' => [
        404, {
          message: 'Not Found',
          documentation_url: 'https://docs.github.com/rest/pulls/pulls#get-a-pull-request',
          status: '404'
        }
      ]
    }
    fb = Factbase.new
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/pulls/548')
    assert(
      fb.one?(what: 'iterate', latest_issue_was_found: 548, repository: 42, where: 'github'),
      'cursor must advance to the issue number after a 404 on Fbe.octo.pull_request'
    )
  end

  def test_rescues_deprecated_on_pull_request_lookup
    routes = {
      'GET /repositories/42' => REPOSITORY,
      PAGE => [
        {
          id: 123, number: 549, title: 'Some title', user: { id: 44, login: 'user' },
          pull_request: { merged_at: '2025-09-14 20:03:16 UTC' }, created_at: '2025-09-14 20:03:16 UTC'
        }
      ],
      'GET /repos/foo/foo/pulls/549' => [
        410,
        { message: 'Gone', documentation_url: 'https://docs.github.com/rest/using-the-rest-api' }
      ]
    }
    fb = Factbase.new
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/pulls/549')
    assert(
      fb.one?(what: 'iterate', latest_issue_was_found: 549, repository: 42, where: 'github'),
      'cursor must advance to the issue number after a 410 on Fbe.octo.pull_request'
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
          id: 123, number: 548, title: 'Some title', user: { id: 44, login: 'user' },
          pull_request: { merged_at: '2025-09-14 20:03:16 UTC' }, created_at: '2025-09-14 20:03:16 UTC'
        }
      ],
      'GET /repos/foo/foo/pulls/548' => [403, { message: 'Resource not accessible by integration' }]
    }
    fb = Factbase.new
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/pulls/548')
    refute(
      fb.one?(what: 'issue-was-lost', where: 'github', repository: 42, issue: 548),
      'forbidden error must not produce an issue-was-lost tombstone'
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
end
