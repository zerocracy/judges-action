# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'uri'
require_relative '../fake_github'
require_relative '../test__helper'

class TestFindAllIssues < Jp::Test
  def test_find_all_issues_without_issues_in_fb
    routes = {
      'GET /repos/foo/foo' => {
        id: 695, name: 'foo', full_name: 'foo/foo',
        created_at: Time.parse('2024-07-11 20:35:25 UTC')
      }
    }
    fb = Factbase.new
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo')
    fs = fb.query('(always)').each.to_a
    assert_equal(0, fs.count)
    assert_empty(fb.query("(eq what 'issue-was-opened')").each.to_a)
  end

  def test_restores_one_missing_fact
    routes = {
      'GET /repos/foo/foo' => { id: 991 },
      'GET /repositories/991' => { full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/45' => { created_at: Time.parse('2025-05-04') },
      search('issue', '2025-05-04') => {
        total_count: 2, incomplete_results: false,
        items: [
          { number: 45, created_at: Time.parse('2025-05-04'), user: { id: 4242 } },
          { number: 46, created_at: Time.parse('2025-05-05'), user: { id: 4242 } }
        ]
      },
      'GET /user/4242' => { login: 'yegor256' }
    }
    fb = Factbase.new
    fb.insert.then do |f|
      f.issue = 45
      f.repository = 991
      f.what = 'issue-was-opened'
      f.where = 'github'
    end
    assert_includes(scan(fb, routes), search('issue', '2025-05-04'))
    assert_equal(3, fb.size)
    refute_empty(fb.query('(eq issue 46)').each.to_a)
  end

  def test_restarts_after_zero
    fb = Factbase.new
    fb.insert.then do |f|
      f._id = 10
      f.issue = 880
      f.repository = 1579
      f.what = 'issue-was-opened'
      f.where = 'github'
    end
    fb.insert.then do |f|
      f._id = 11
      f.what = 'iterate'
      f.min_issue_was_found = 0
      f.where = 'github'
      f.repository = 1579
    end
    server = Jp::FakeGithub.new
    options = Judges::Options.new({ 'testing' => true, 'repositories' => 'yegor256/factbase' })
    server.run { load_it('find-all-issues', fb, options) }
    assert_empty(server.requests)
    assert_equal(3, fb.size)
  end

  def test_find_all_issues_with_not_found_min
    routes = {
      'GET /repos/foo/foo' => {
        id: 695, name: 'foo', full_name: 'foo/foo',
        created_at: Time.parse('2024-07-11 20:35:25 UTC')
      },
      'GET /repositories/695' => {
        id: 695, name: 'foo', full_name: 'foo/foo',
        created_at: Time.parse('2024-07-11 20:35:25 UTC')
      },
      'GET /repos/foo/foo/issues/87' => [
        404,
        { message: 'Not Found', documentation_url: 'https://docs.github.com', status: '404' }
      ],
      'GET /rate_limit' => {
        resources: {
          core: { limit: 60, remaining: 59, reset: 1_728_464_472, used: 1, resource: 'core' },
          search: { remaining: 30, limit: 30 }
        },
        rate: { limit: 60, remaining: 59, reset: 1_728_464_472, used: 1, resource: 'core' }
      }
    }
    fb = Factbase.new
    fb.insert.then do |f|
      f.details = 'The issue foo/foo#87 has been opened by @bar.'
      f.event_id = 1_598_476_635
      f.event_type = 'IssuesEvent'
      f.is_human = 1
      f.issue = 87
      f.repository = 695
      f.what = 'issue-was-opened'
      f.when = Time.parse('2024-09-10T15:00:00Z')
      f.where = 'github'
      f.who = 257_964
    end
    assert_includes(scan(fb, routes), 'GET /rate_limit')
    fs = fb.query('(always)').each.to_a
    assert_equal(1, fs.count)
    refute_empty(fb.query("(eq what 'issue-was-opened')").each.to_a)
  end

  def test_find_all_issues_with_lost_min
    routes = {
      'GET /repos/foo/foo' => {
        id: 695, name: 'foo', full_name: 'foo/foo',
        created_at: Time.parse('2024-07-11 20:35:25 UTC')
      },
      'GET /repositories/695' => {
        id: 695, name: 'foo', full_name: 'foo/foo',
        created_at: Time.parse('2024-07-11 20:35:25 UTC')
      },
      'GET /repos/foo/foo/issues/87' => [
        404,
        { message: 'Not Found', documentation_url: 'https://docs.github.com', status: '404' }
      ]
    }
    fb = Factbase.new
    fb.insert.then do |f|
      f.issue = 87
      f.repository = 695
      f.stale = 'issue'
      f.what = 'issue-was-opened'
      f.where = 'github'
    end
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/issues/87')
    refute_empty(
      fb.query("(and (eq what 'issue-was-lost') (eq issue 87))").each.to_a,
      'the lost issue cannot be recorded when the factbase enforces its rules'
    )
  end

  def test_adds_only_the_missing_facts
    assert_equal(6, scanned_issues.query('(always)').each.count)
  end

  def test_keeps_the_lowest_known_issue_in_the_iteration_marker
    marker = scanned_issues.query("(eq what 'iterate')").each.first
    assert_equal(['github', 695, 87], [marker.where, marker.repository, marker.min_issue_was_found])
  end

  def test_keeps_existing_openings_when_restoring_missing_issues
    assert_equal(5, scanned_issues.query("(eq what 'issue-was-opened')").each.count)
  end

  def test_restores_the_attributes_of_each_missing_issue
    common = { event_id: nil, event_type: nil, repository: 695, what: 'issue-was-opened', where: 'github' }
    expected = [
      common.merge(
        issue: 42, who: 526_301, when: Time.utc(2024, 9, 4, 17),
        details: 'The issue foo/foo#42 has been earlier opened by @yegor256.'
      ),
      common.merge(
        issue: 45, who: 526_302, when: Time.utc(2024, 9, 4, 18),
        details: 'The issue foo/foo#45 has been earlier opened by @yegor257.'
      )
    ]
    facts = scanned_issues.query("(and (eq what 'issue-was-opened') (or (eq issue 42) (eq issue 45)))")
    actual =
      facts.each.sort_by(&:issue).map do |fact|
        expected.first.keys.to_h { |attr| [attr, fact[attr]&.first] }
      end
    assert_equal(expected, actual)
  end

  def test_iteration_end_keeps_old_marker
    routes = {
      'GET /repos/foo/foo' => { id: 991 },
      'GET /repositories/991' => { full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/45' => { created_at: Time.parse('2025-05-04') },
      search('issue', '2025-05-04') => {
        total_count: 2, incomplete_results: false,
        items: [{ number: 45, created_at: Time.parse('2025-05-04'), user: { id: 4242 } }]
      },
      'GET /user/4242' => { login: 'yegor256' }
    }
    fb = Factbase.new
    fb.insert.then do |f|
      f._id = 1
      f.repository = 991
      f.what = 'iterate'
      f.where = 'github'
      f.min_issue_was_found = 44
    end
    fb.insert.then do |f|
      f._id = 2
      f.issue = 44
      f.repository = 991
      f.what = 'issue-was-opened'
      f.where = 'github'
    end
    fb.insert.then do |f|
      f._id = 3
      f.issue = 45
      f.repository = 991
      f.what = 'issue-was-opened'
      f.where = 'github'
    end
    assert_includes(scan(fb, routes), search('issue', '2025-05-04'))
    assert_equal(3, fb.size)
    refute_equal(0, fb.query('(eq what "iterate")').each.to_a.first.min_issue_was_found)
    assert_equal(45, fb.query('(eq what "iterate")').each.to_a.first.min_issue_was_found)
  end

  def test_when_issue_response_has_empty_created_at
    routes = {
      'GET /repos/foo/foo' => { id: 991 },
      'GET /repositories/991' => { full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/11' => { created_at: nil }
    }
    fb = Factbase.new
    fb.insert.then do |f|
      f._id = 1
      f.repository = 991
      f.what = 'iterate'
      f.where = 'github'
      f.min_issue_was_found = 5
    end
    fb.insert.then do |f|
      f._id = 2
      f.issue = 11
      f.repository = 991
      f.what = 'issue-was-opened'
      f.where = 'github'
    end
    assert_includes(scan(fb, routes), 'GET /repositories/991')
    assert_equal(2, fb.size)
    assert_equal(0, fb.query('(eq what "iterate")').each.to_a.first.min_issue_was_found)
  end

  def test_paginated_pulls_continue_after_not_found
    routes = {
      'GET /repos/foo/foo' => { id: 991 },
      'GET /repositories/991' => { full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/45' => { created_at: Time.parse('2025-05-04') },
      search('pull', '2025-05-04') => {
        total_count: 2, incomplete_results: false,
        items: [
          { number: 45, created_at: Time.parse('2025-05-04'), user: { id: 4242 } },
          { number: 46, created_at: Time.parse('2025-05-05'), user: { id: 4242 } }
        ]
      },
      'GET /repos/foo/foo/pulls/45' => [
        404,
        { message: 'Not Found', documentation_url: 'https://docs.github.com', status: '404' }
      ],
      'GET /repos/foo/foo/pulls/46' => { number: 46, head: { ref: 'feature/branch-survivor' } },
      'GET /user/4242' => { login: 'yegor256' }
    }
    fb = Factbase.new
    fb.insert.then do |f|
      f.issue = 45
      f.repository = 991
      f.what = 'pull-was-opened'
      f.where = 'github'
    end
    requests = scan(fb, routes)
    assert_includes(requests, search('pull', '2025-05-04'))
    assert_includes(requests, 'GET /repos/foo/foo/pulls/46')
    survivor = fb.query("(and (eq issue 46) (eq what 'pull-was-opened'))").each.first
    refute_nil(
      survivor,
      'the second pull must be recorded after the first raises 404 — paginated batch must not truncate on exception'
    )
    assert_equal('feature/branch-survivor', survivor.branch)
  end

  def test_paginated_pulls_continue_after_forbidden
    routes = {
      'GET /repos/foo/foo' => { id: 991 },
      'GET /repositories/991' => { full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/45' => { created_at: Time.parse('2025-05-04') },
      search('pull', '2025-05-04') => {
        total_count: 2, incomplete_results: false,
        items: [
          { number: 45, created_at: Time.parse('2025-05-04'), user: { id: 4242 } },
          { number: 46, created_at: Time.parse('2025-05-05'), user: { id: 4242 } }
        ]
      },
      'GET /repos/foo/foo/pulls/45' => [403, { message: 'Resource not accessible by integration' }],
      'GET /repos/foo/foo/pulls/46' => { number: 46, head: { ref: 'feature/branch-survivor' } },
      'GET /user/4242' => { login: 'yegor256' }
    }
    fb = Factbase.new
    fb.insert.then do |f|
      f.issue = 45
      f.repository = 991
      f.what = 'pull-was-opened'
      f.where = 'github'
    end
    requests = scan(fb, routes)
    assert_includes(requests, search('pull', '2025-05-04'))
    assert_includes(requests, 'GET /repos/foo/foo/pulls/46')
    survivor = fb.query("(and (eq issue 46) (eq what 'pull-was-opened'))").each.first
    refute_nil(survivor, 'the second pull must be recorded after the first hits transient forbidden')
    assert_equal('feature/branch-survivor', survivor.branch)
    assert_empty(
      fb.query('(eq what "issue-was-lost")').each.to_a,
      'forbidden is transient — must not produce an issue-was-lost tombstone'
    )
  end

  def test_rescues_forbidden_issue_lookup
    routes = {
      'GET /repos/foo/foo' => {
        id: 695, name: 'foo', full_name: 'foo/foo',
        created_at: Time.parse('2024-07-11 20:35:25 UTC')
      },
      'GET /repositories/695' => { id: 695, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/87' => [403, { message: 'Resource not accessible by integration' }]
    }
    fb = Factbase.new
    fb.insert.then do |f|
      f._id = 1
      f.issue = 87
      f.repository = 695
      f.what = 'issue-was-opened'
      f.where = 'github'
    end
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/issues/87')
    fact = fb.query('(eq issue 87)').each.first
    refute_nil(fact, 'seed fact should still be present after 403 rescue')
    assert_nil(
      fact['stale'],
      '403 is transient — fact must NOT be marked stale; next cycle will retry the issue lookup'
    )
  end

  def test_restores_oldest_missing_issue_first
    seed = Random.new_seed
    number = 46 + Random.new(seed).rand(10_000)
    routes = {
      'GET /repos/foo/foo' => { id: 991 },
      'GET /repositories/991' => { full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/45' => { created_at: Time.parse('2025-05-04') },
      search('issue', '2025-05-04') => {
        total_count: 1, items: [{ number:, created_at: Time.parse('2025-05-05'), user: { id: 4242 } }]
      },
      'GET /user/4242' => { login: 'yegor256' }
    }
    fb = Factbase.new
    fb.insert.then do |f|
      f.issue = 45
      f.repository = 991
      f.what = 'issue-was-opened'
      f.where = 'github'
    end
    requests = scan(fb, routes)
    assert_includes(requests, search('issue', '2025-05-04'))
    refute_empty(
      fb.query("(and (eq what 'issue-was-opened') (eq issue #{number}))").each.to_a,
      "the oldest missing issue ##{number} was not restored, seed #{seed}"
    )
  end

  def test_rescues_not_found_on_repo_name_lookup
    routes = {
      'GET /repos/foo/foo' => { id: 42, name: 'foo', full_name: 'foo/foo' },
      'GET /repositories/42' => [404, { message: 'Not Found' }]
    }
    fb = Factbase.new
    fb.insert.then do |f|
      f.issue = 44
      f.repository = 42
      f.what = 'issue-was-opened'
      f.where = 'github'
    end
    assert_includes(scan(fb, routes), 'GET /repositories/42')
    assert_equal(
      1, fb.query("(eq what 'issue-was-opened')").each.to_a.size,
      'A vanished repository must add no issues and must not abort the judge'
    )
  end

  private

  def search(type, since)
    query = URI.encode_www_form(
      order: 'asc', per_page: 100, q: "repo:foo/foo type:#{type} created:>=#{since}",
      sort: 'created'
    )
    "GET /search/issues?#{query}"
  end

  def scan(fb, routes)
    routes = {
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } },
        rate: { remaining: 1000, limit: 1000 }
      }
    }.merge(routes)
    server = Jp::FakeGithub.new(routes)
    server.run { load_it('find-all-issues', fb) }
    assert_empty(server.requests - routes.keys)
    server.requests
  end

  def scanned_issues
    routes = {
      'GET /repos/foo/foo' => {
        id: 695, name: 'foo', full_name: 'foo/foo',
        created_at: Time.parse('2024-07-11 20:35:25 UTC')
      },
      'GET /repositories/695' => {
        id: 695, name: 'foo', full_name: 'foo/foo',
        created_at: Time.parse('2024-07-11 20:35:25 UTC')
      },
      'GET /repos/foo/foo/issues/87' => {
        id: 2_564_855_709, number: 87, title: 'Issue 87', created_at: Time.parse('2024-09-10 15:00:00 UTC')
      },
      search('issue', '2024-09-10') => {
        total_count: 3, incomplete_results: false,
        items: [
          {
            id: 2_544_140_680, number: 42, title: 'Issue 42',
            user: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
            created_at: Time.parse('2024-09-04 17:00:00 UTC')
          },
          {
            id: 2_544_140_685, number: 45, title: 'Issue 45',
            user: { login: 'yegor257', id: 526_302, type: 'User', site_admin: false },
            created_at: Time.parse('2024-09-04 18:00:00 UTC')
          },
          {
            id: 2_564_855_709, number: 87, title: 'Issue 87',
            user: { login: 'bar', id: 257_964, type: 'User', site_admin: false },
            created_at: Time.parse('2024-09-10 15:00:00 UTC')
          }
        ]
      },
      'GET /user/526301' => { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
      'GET /user/526302' => { login: 'yegor257', id: 526_301, type: 'User', site_admin: false }
    }
    fb = Factbase.new
    fb.insert.then do |f|
      f.details = 'The issue foo/foo#87 has been opened by @bar.'
      f.event_id = 1_598_476_635
      f.event_type = 'IssuesEvent'
      f.is_human = 1
      f.issue = 87
      f.repository = 695
      f.what = 'issue-was-opened'
      f.when = Time.parse('2024-09-10T15:00:00Z')
      f.where = 'github'
      f.who = 257_964
    end
    fb.insert.then do |f|
      f.issue = 85
      f.repository = 700
      f.what = 'issue-was-opened'
      f.when = Time.parse('2024-09-09T15:00:00Z')
      f.where = 'github'
      f.who = 257_961
    end
    fb.insert.then do |f|
      f.issue = 85
      f.repository = 695
      f.what = 'issue-was-opened'
      f.when = Time.parse('2024-09-08T15:00:00Z')
      f.where = 'gitlab'
      f.who = 257_962
    end
    assert_includes(scan(fb, routes), search('issue', '2024-09-10'))
    fb
  end

  def test_paginated_pulls_continue_after_server_error
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 991 })
    stub_github('https://api.github.com/repositories/991', body: { full_name: 'foo/foo' })
    stub_github('https://api.github.com/repos/foo/foo/issues/44', body: { created_at: Time.parse('2025-05-04') })
    stub_github(
      'https://api.github.com/search/issues?order=asc&per_page=100' \
      '&q=repo:foo/foo%20type:pull%20created:%3E=2025-05-04&sort=created',
      body: {
        total_count: 2, incomplete_results: false,
        items: [
          { number: 45, created_at: Time.parse('2025-05-04'), user: { id: 4242 } },
          { number: 46, created_at: Time.parse('2025-05-05'), user: { id: 4242 } }
        ]
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/45', status: 502, body: { message: 'Bad Gateway' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/46',
      body: { number: 46, head: { ref: 'feature/branch-survivor' } }
    )
    stub_github('https://api.github.com/user/4242', body: { login: 'yegor256' })
    fb = Factbase.new
    fb.insert.then do |f|
      f.issue = 44
      f.repository = 991
      f.what = 'pull-was-opened'
      f.where = 'github'
    end
    load_it('find-all-issues', fb)
    survivor = fb.query("(and (eq issue 46) (eq what 'pull-was-opened'))").each.first
    refute_nil(survivor, 'the second pull must be recorded after the first hits a 502')
    assert_equal('feature/branch-survivor', survivor.branch)
    assert_empty(
      fb.query('(eq what "issue-was-lost")').each.to_a,
      'a 502 is transient — must not produce an issue-was-lost tombstone'
    )
  end
end
