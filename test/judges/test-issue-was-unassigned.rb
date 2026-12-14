# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../test__helper'

class TestIssueWasUnassigned < Jp::Test
  using SmartFactbase

  def test_skips_an_assignment_without_a_time_and_processes_the_next_issue
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/user/421', body: { id: 421, login: 'user1' })
    event = { id: 1, event: 'unassigned', assignee: { id: 421 }, created_at: '2025-10-02T00:00:00Z' }
    first = stub_github('https://api.github.com/repos/foo/foo/issues/44/events?per_page=100', body: [event])
    stub_github('https://api.github.com/repos/foo/foo/issues/45/events?per_page=100', body: [event])
    fb = Factbase.new
    fields = { what: 'issue-was-assigned', where: 'github', repository: 42, who: 421 }
    fb.with(**fields, issue: 44).with(**fields, issue: 45, when: Time.utc(2025, 10, 1))
    load_it('issue-was-unassigned', fb)
    assert_not_requested(first)
    assert_nil(fb.pick(issue: 44)['unassigned'])
    assert_equal(Time.utc(2025, 10, 2), fb.pick(issue: 45).unassigned)
  end

  def test_stops_watching_a_closed_issue
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub = stub_github('https://api.github.com/repos/foo/foo/issues/44/events?per_page=100', body: [])
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'issue-was-assigned', repository: 42, issue: 44, where: 'github', who: 421,
      when: Time.parse('2025-10-01 19:05:00 UTC')
    ).with(
      _id: 2, what: 'issue-was-closed', repository: 42, issue: 44, where: 'github',
      when: Time.parse('2025-10-05 19:05:00 UTC')
    )
    load_it('issue-was-unassigned', fb)
    assert_not_requested(stub, message: 'a closed issue cannot be watched for unassignment any more')
  end

  def test_stops_watching_a_merged_pull
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub = stub_github('https://api.github.com/repos/foo/foo/issues/45/events?per_page=100', body: [])
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'issue-was-assigned', repository: 42, issue: 45, where: 'github', who: 421,
      when: Time.parse('2025-10-01 19:05:00 UTC')
    ).with(
      _id: 2, what: 'pull-was-merged', repository: 42, issue: 45, where: 'github',
      when: Time.parse('2025-10-05 19:05:00 UTC')
    )
    load_it('issue-was-unassigned', fb)
    assert_not_requested(stub, message: 'a merged pull cannot be watched for unassignment any more')
  end

  def test_not_found_issue_events
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44/events?per_page=100',
      status: 404,
      body: {
        message: 'Not Found',
        documentation_url: 'https://docs.github.com/rest/issues/events#list-issue-events',
        status: '404'
      }
    )
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'issue-was-assigned', repository: 42, issue: 44, where: 'github', who: 421,
      when: Time.utc(2025, 10, 1)
    )
    load_it('issue-was-unassigned', fb)
    assert_equal(1, fb.picks(what: 'issue-was-assigned').size)
    assert_nil(fb.pick(what: 'issue-was-assigned')['unassigned'])
  end

  def test_without_unassignes_events
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44/events?per_page=100',
      body: [
        {
          id: 300, event: 'assigned',
          assignee: { id: 421, login: 'user1' },
          assigner: { id: 422, login: 'user2' },
          created_at: '2025-10-01 19:05:00 UTC'
        },
        {
          id: 301, event: 'mentioned',
          actor: { id: 421, login: 'user1' },
          created_at: '2025-10-02 21:05:00 UTC'
        }
      ]
    )
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'issue-was-assigned', repository: 42, issue: 44, where: 'github', who: 421,
      when: Time.utc(2025, 10, 1)
    )
    load_it('issue-was-unassigned', fb)
    assert_equal(1, fb.picks(what: 'issue-was-assigned').size)
    assert_nil(fb.pick(what: 'issue-was-assigned')['unassigned'])
  end

  def test_with_unassignes_events
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44/events?per_page=100',
      body: [
        {
          id: 300, event: 'assigned',
          assignee: { id: 421, login: 'user1' },
          assigner: { id: 422, login: 'user2' },
          created_at: '2025-10-01 19:05:00 UTC'
        },
        {
          id: 301, event: 'unassigned',
          assignee: { id: 421, login: 'user1' },
          assigner: { id: 422, login: 'user2' },
          created_at: '2025-10-02 21:05:00 UTC'
        },
        {
          id: 302, event: 'assigned',
          assignee: { id: 421, login: 'user1' },
          assigner: { id: 422, login: 'user2' },
          created_at: '2025-10-03 17:45:00 UTC'
        },
        {
          id: 303, event: 'unassigned',
          assignee: { id: 423, login: 'user3' },
          assigner: { id: 422, login: 'user2' },
          created_at: '2025-10-04 21:55:00 UTC'
        },
        {
          id: 304, event: 'unassigned',
          assignee: { id: 421, login: 'user1' },
          assigner: { id: 422, login: 'user2' },
          created_at: '2025-10-05 23:55:00 UTC'
        },
        {
          id: 305, event: 'assigned',
          assignee: { id: 421, login: 'user1' },
          assigner: { id: 422, login: 'user2' },
          created_at: '2025-10-06 19:05:00 UTC'
        },
        {
          id: 306, event: 'unassigned',
          assignee: { id: 421, login: 'user1' },
          assigner: { id: 422, login: 'user2' },
          created_at: '2025-10-07 22:05:00 UTC'
        }
      ]
    )
    stub_github('https://api.github.com/user/421', body: { id: 421, login: 'user1' })
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'issue-was-assigned', repository: 42, issue: 44, where: 'github',
      who: 421, when: Time.parse('2025-10-03 17:45:00 UTC')
    )
    load_it('issue-was-unassigned', fb)
    assert_equal(1, fb.picks(what: 'issue-was-assigned').size)
    assert_equal(Time.parse('2025-10-05 23:55:00 UTC'), fb.pick(what: 'issue-was-assigned').unassigned)
  end

  def test_rescues_forbidden_on_issue_events_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44/events?per_page=100',
      status: 403,
      body: { message: 'Resource not accessible by integration' }
    )
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'issue-was-assigned', repository: 42, issue: 44, where: 'github', who: 421,
      when: Time.utc(2025, 10, 1)
    )
    load_it('issue-was-unassigned', fb)
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_nil(
      f['stale'],
      '403 is transient — fact must NOT be marked stale; next cycle will retry the events lookup'
    )
  end

  def test_rescues_not_found_on_repo_name_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', status: 404, body: { message: 'Not Found' })
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'issue-was-assigned', repository: 42, issue: 44, where: 'github', who: 421,
      when: Time.utc(2025, 10, 1)
    )
    load_it('issue-was-unassigned', fb)
    assert(
      fb.one?(what: 'issue-was-assigned', repository: 42, stale: 'repository', who: 421),
      'The fact of a vanished repository must be marked stale instead of aborting the judge'
    )
  end

  def test_takes_the_earliest_unassignment_from_unordered_events
    f = unassigned_after(%w[2025-03-01 2025-02-01])
    assert_equal(Time.parse('2025-02-01 10:00:00 UTC'), f.unassigned, 'a later unassignment was taken')
  end

  def test_ignores_unassignment_before_the_assignment
    f = unassigned_after(%w[2025-02-01 2024-12-01])
    assert_equal(Time.parse('2025-02-01 10:00:00 UTC'), f.unassigned, 'an old unassignment was taken')
  end

  def test_skips_done_assignment
    assert_nil(unassigned_after(%w[2025-02-01], done: 1)['unassigned'], 'a done assignment got unassigned')
  end

  def test_skips_buried_assignment
    assert_nil(unassigned_after(%w[2025-02-01], tombstone: 'yes')['unassigned'], 'a buried assignment got unassigned')
  end

  private

  def unassigned_after(days, **extra)
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/user/5', body: { id: 5, login: 'user5' })
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44/events?per_page=100',
      body: days.map { |d| { event: 'unassigned', assignee: { id: 5 }, created_at: "#{d} 10:00:00 UTC" } }
    )
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'issue-was-assigned', repository: 42, issue: 44, where: 'github',
      who: 5, when: Time.parse('2025-01-01 10:00:00 UTC'), **extra
    )
    load_it('issue-was-unassigned', fb)
    fb.pick(what: 'issue-was-assigned')
  end
end
