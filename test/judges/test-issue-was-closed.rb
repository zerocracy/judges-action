# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'decoor'
require 'factbase'
require 'fbe/github_graph'
require 'judges/options'
require_relative '../fake_github'
require_relative '../test__helper'

class TestIssueWasClosed < Jp::Test
  using SmartFactbase

  def scan(fb, routes)
    routes = routes.merge(
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } },
        rate: { remaining: 1000, limit: 1000 }
      }
    )
    server = Jp::FakeGithub.new(routes)
    server.run { load_it('issue-was-closed', fb) }
    assert_empty(server.requests - routes.keys)
    server.requests
  end
  private :scan

  def test_find_closed_issues
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/50' => { number: 50, title: 'some title 50', state: 'open' },
      'GET /repos/foo/foo/issues/51' => [
        404,
        { message: 'Not Found', documentation_url: 'https://docs.github.com', status: '404' }
      ],
      'GET /repos/foo/foo/issues/52' => {
        number: 52, title: 'some title 52', state: 'closed',
        closed_at: Time.parse('2025-07-10 10:00:00 UTC'),
        closed_by: { login: 'user1', id: 222_111 }
      },
      'GET /repos/foo/foo/issues/52/timeline?per_page=100' => []
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'issue-was-closed', repository: 42, issue: 44, where: 'github')
      .with(_id: 3, what: 'issue-was-opened', repository: 42, issue: 47, where: 'github')
      .with(_id: 4, what: 'issue-was-closed', repository: 42, issue: 47, where: 'github')
      .with(_id: 5, what: 'issue-was-opened', repository: 42, issue: 50, where: 'github')
      .with(_id: 6, what: 'issue-was-opened', repository: 42, issue: 51, where: 'github')
      .with(_id: 7, what: 'issue-was-opened', repository: 42, issue: 52, where: 'github')
      .with(_id: 8, what: 'issue-was-opened', repository: 42, issue: 44, where: 'gitlab')
      .with(_id: 9, what: 'issue-was-closed', repository: 42, issue: 44, where: 'gitlab')
    requests = scan(fb, routes)
    assert_includes(requests, 'GET /repos/foo/foo/issues/50')
    assert_includes(requests, 'GET /repos/foo/foo/issues/51')
    assert_includes(requests, 'GET /repos/foo/foo/issues/52')
    assert_includes(requests, 'GET /repos/foo/foo/issues/52/timeline?per_page=100')
    assert_equal(6, fb.picks(what: 'issue-was-opened').size)
    assert_equal(4, fb.picks(what: 'issue-was-closed').size)
    assert(
      fb.one?(
        what: 'issue-was-closed',
        repository: 42,
        issue: 52,
        where: 'github',
        when: Time.parse('2025-07-10 10:00:00 UTC'),
        who: 222_111,
        details: 'Apparently, foo/foo#52 has been "issue-was-closed".'
      )
    )
  end

  def test_multiple_facts_with_identical_repo
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44' => {
        number: 44, title: 'some title 44', state: 'closed',
        closed_at: Time.parse('2025-10-01 10:00:00 UTC'),
        closed_by: { login: 'user1', id: 222_111 }
      },
      'GET /repos/foo/foo/issues/44/timeline?per_page=100' => []
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'bug-was-accepted', repository: 42, issue: 44, where: 'github')
    requests = scan(fb, routes)
    assert_includes(requests, 'GET /repos/foo/foo/issues/44')
    assert_includes(requests, 'GET /repos/foo/foo/issues/44/timeline?per_page=100')
    assert(fb.one?(what: 'issue-was-closed', repository: 42, issue: 44, where: 'github'))
  end

  def test_find_closed_issues_with_labels
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/52' => {
        number: 52, title: 'some title 52', state: 'closed',
        closed_at: Time.parse('2025-07-10 10:00:00 UTC'),
        closed_by: { login: 'user1', id: 222_111 }
      },
      'GET /repos/foo/foo/issues/52/timeline?per_page=100' => [
      {
        id: 195,
        actor: { id: 421, login: 'user' },
        event: 'labeled',
        created_at: '2025-09-30 06:14:38 UTC',
        label: { name: 'bug', color: 'd73a4a' }
      }
    ]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 52, where: 'github')
    requests = scan(fb, routes)
    assert_includes(requests, 'GET /repos/foo/foo/issues/52')
    assert_includes(requests, 'GET /repos/foo/foo/issues/52/timeline?per_page=100')
    assert_equal(1, fb.picks(what: 'issue-was-opened').size)
    assert_equal(1, fb.picks(what: 'label-was-attached').size)
    assert(fb.one?(what: 'label-was-attached', repository: 42, issue: 52, where: 'github', label: 'bug', who: 421))
  end

  def test_find_closed_issues_without_labels
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/52' => {
        number: 52, title: 'some title 52', state: 'closed',
        closed_at: Time.parse('2025-07-10 10:00:00 UTC'),
        closed_by: { login: 'user1', id: 222_111 }
      },
      'GET /repos/foo/foo/issues/52/timeline?per_page=100' => []
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 52, where: 'github')
    requests = scan(fb, routes)
    assert_includes(requests, 'GET /repos/foo/foo/issues/52')
    assert_includes(requests, 'GET /repos/foo/foo/issues/52/timeline?per_page=100')
    assert_equal(1, fb.picks(what: 'issue-was-opened').size)
    assert_equal(0, fb.picks(what: 'label-was-attached').size)
  end

  def test_find_closed_issues_with_labels_fact
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/52' => {
        number: 52, title: 'some title 52', state: 'closed',
        closed_at: Time.parse('2025-07-10 10:00:00 UTC'),
        closed_by: { login: 'user1', id: 222_111 }
      },
      'GET /repos/foo/foo/issues/52/timeline?per_page=100' => [
      {
        id: 195,
        actor: { id: 421, login: 'user' },
        event: 'labeled',
        created_at: '2025-09-30 06:14:38 UTC',
        label: { name: 'bug', color: 'd73a4a' }
      }
    ]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 52, where: 'github')
      .with(_id: 2, what: 'label-was-attached', repository: 42, issue: 52, where: 'github', label: 'bug', who: 421)
    requests = scan(fb, routes)
    assert_includes(requests, 'GET /repos/foo/foo/issues/52')
    assert_includes(requests, 'GET /repos/foo/foo/issues/52/timeline?per_page=100')
    assert_equal(1, fb.picks(what: 'issue-was-opened').size)
    assert_equal(1, fb.picks(what: 'label-was-attached').size)
    assert(fb.one?(what: 'label-was-attached', repository: 42, issue: 52, where: 'github', label: 'bug', who: 421))
  end

  def test_ignores_non_labeled_timeline_events
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/52',
      body: {
        number: 52, title: 'some title 52', state: 'closed',
        closed_at: Time.parse('2025-07-10 10:00:00 UTC'),
        closed_by: { login: 'user1', id: 222_111 }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/52/timeline?per_page=100',
      body: [
        {
          id: 196,
          actor: { id: 421, login: 'user' },
          event: 'unlabeled',
          created_at: '2025-09-30 06:14:38 UTC',
          label: { name: 'bug', color: 'd73a4a' }
        }
      ]
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 52, where: 'github')
    load_it('issue-was-closed', fb)
    assert_empty(
      fb.query("(eq what 'label-was-attached')").each.to_a,
      'an unlabeled event must not produce a label-was-attached fact'
    )
  end

  def test_ignores_labels_outside_badges
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/52',
      body: {
        number: 52, title: 'some title 52', state: 'closed',
        closed_at: Time.parse('2025-07-10 10:00:00 UTC'),
        closed_by: { login: 'user1', id: 222_111 }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/52/timeline?per_page=100',
      body: [
        {
          id: 197,
          actor: { id: 421, login: 'user' },
          event: 'labeled',
          created_at: '2025-09-30 06:14:38 UTC',
          label: { name: 'documentation', color: '0075ca' }
        }
      ]
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 52, where: 'github')
    load_it('issue-was-closed', fb)
    assert_empty(
      fb.query("(eq what 'label-was-attached')").each.to_a,
      'a label outside bug/enhancement/question must not produce a label-was-attached fact'
    )
  end

  def test_marks_closure_stale_on_deleted_closer
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/52',
      body: {
        number: 52, title: 'some title 52', state: 'closed',
        closed_at: Time.parse('2025-07-10 10:00:00 UTC'),
        closed_by: { login: 'ghost' }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/52/timeline?per_page=100',
      body: [
        {
          id: 198,
          actor: { id: 421, login: 'user' },
          event: 'labeled',
          created_at: '2025-09-30 06:14:38 UTC',
          label: { name: 'bug', color: 'd73a4a' }
        }
      ]
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 52, where: 'github')
    load_it('issue-was-closed', fb)
    f = fb.query("(and (eq what 'issue-was-closed') (eq issue 52))").each.first
    refute_nil(f)
    assert_nil(f['who'], 'a deleted closer must not set who')
    assert_equal(['who'], f['stale'], 'a deleted closer must mark the fact stale on who')
    label = fb.query("(eq what 'label-was-attached')").each.first
    refute_nil(label, 'the badge label must still be recorded')
    assert_equal(Time.parse('2025-09-30 06:14:38 UTC'), label['when'].first, 'when must come from the event')
    assert_nil(label['stale'], 'a present timeline actor must not mark the label fact stale')
  end

  def test_marks_label_stale_on_nil_timeline_actor
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/52' => {
        number: 52, title: 'some title 52', state: 'closed',
        closed_at: Time.parse('2025-07-10 10:00:00 UTC'),
        closed_by: { login: 'user1', id: 222_111 }
      },
      'GET /repos/foo/foo/issues/52/timeline?per_page=100' => [
      {
        id: 195,
        actor: nil,
        event: 'labeled',
        created_at: '2025-09-30 06:14:38 UTC',
        label: { name: 'bug', color: 'd73a4a' }
      }
    ]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 52, where: 'github')
    requests = scan(fb, routes)
    assert_includes(requests, 'GET /repos/foo/foo/issues/52')
    assert_includes(requests, 'GET /repos/foo/foo/issues/52/timeline?per_page=100')
    f = fb.query("(and (eq what 'label-was-attached') (eq label 'bug'))").each.first
    refute_nil(f)
    assert_nil(f['who'], 'who must not be set to nil for a deleted timeline actor')
    assert_equal(['who'], f['stale'], 'a deleted timeline actor must mark the fact stale on who')
    assert_match(/an unknown actor/, f['details'].first)
  end

  def test_rescues_forbidden_on_issue_lookup
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44' => [403, { message: 'Resource not accessible by integration' }]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/issues/44')
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_nil(f['stale'], '403 is transient — fact must NOT be marked stale; next cycle will retry the lookup')
  end

  def test_rescues_forbidden_on_timeline_lookup
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44' => {
        number: 44, title: 'some title 44', state: 'closed',
        closed_at: Time.parse('2025-10-01 10:00:00 UTC'),
        closed_by: { login: 'user1', id: 222_111 }
      },
      'GET /repos/foo/foo/issues/44/timeline?per_page=100' => [
        403,
        { message: 'Resource not accessible by integration' }
      ]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    requests = scan(fb, routes)
    assert_includes(requests, 'GET /repos/foo/foo/issues/44')
    assert_includes(requests, 'GET /repos/foo/foo/issues/44/timeline?per_page=100')
    assert(
      fb.one?(what: 'issue-was-closed', repository: 42, issue: 44, where: 'github', who: 222_111),
      'issue-was-closed fact should still be created — only timeline processing is skipped on 403'
    )
    assert_empty(
      fb.query("(eq what 'label-was-attached')").each.to_a,
      'no label-was-attached facts since timeline was inaccessible'
    )
  end

  def test_rescues_not_found_on_repo_name_lookup
    routes = {
      'GET /repos/foo/foo' => { id: 42, name: 'foo', full_name: 'foo/foo' },
      'GET /repositories/42' => [404, { message: 'Not Found' }]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repositories/42')
    assert_empty(
      fb.query("(eq what 'issue-was-closed')").each.to_a,
      'A vanished repository must produce no facts and must not abort the judge'
    )
  end
end
