# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/octo'
require_relative '../fake_github'
require_relative '../test__helper'

class TestIssueWasAssigned < Jp::Test
  using SmartFactbase

  def test_an_undated_assignment_does_not_block_the_next_event
    fb = Factbase.new
    fb.with(what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    dated = Time.utc(2025, 10, 1)
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44/events?per_page=100' => [
        { id: 21, event: 'assigned', assignee: { id: 12 }, created_at: nil },
        { id: 22, event: 'assigned', assignee: { id: 13 }, created_at: dated.iso8601 }
      ],
      'GET /user/13' => { id: 13, login: 'bob' }
    )
    server.run { load_it('issue-was-assigned', fb) }
    assignments = fb.picks(what: 'issue-was-assigned', issue: 44)
    assert_equal([13], assignments.map(&:who))
    assert_equal(dated, assignments.first.when)
    refute_includes(server.requests, 'GET /user/12')
  end

  def test_reuses_repo_name_lookup_per_repo
    calls = Hash.new(0)
    octo = Object.new
    octo.define_singleton_method(:repo_name_by_id) do |repository|
      calls[repository] += 1
      'foo/foo'
    end
    octo.define_singleton_method(:repo_id_by_name) { |_repo| 42 }
    octo.define_singleton_method(:issue_events) { |_repo, _issue| [] }
    octo.define_singleton_method(:repository) { |_repo| { id: 42, full_name: 'foo/foo', archived: false } }
    octo.define_singleton_method(:off_quota?) { |*| false }
    octo.define_singleton_method(:print_trace!) { '' }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'issue-was-opened', repository: 42, issue: 45, where: 'github')
    Fbe.stub(:octo, octo) do
      load_it('issue-was-assigned', fb)
    end
    assert_equal({ 42 => 1 }, calls)
  end

  def test_not_found_issue_events
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repos/foo/foo/issues/44/events?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/45/events?per_page=100',
      status: 404,
      body: {
        message: 'Not Found',
        documentation_url: 'https://docs.github.com/rest/issues/events#list-issue-events',
        status: '404'
      }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'issue-was-opened', repository: 42, issue: 45, where: 'github')
    load_it('issue-was-assigned', fb)
    assert_equal(3, fb.all.size)
    assert_equal(2, fb.picks(what: 'issue-was-opened').size)
    assert_equal(0, fb.picks(what: 'issue-was-assigned').size)
    assert_equal(1, fb.picks(what: 'tombstone').size)
  end

  def test_with_duplicate_assigned_event
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44/events?per_page=100',
      body: [
        {
          id: 559,
          event: 'assigned',
          assignee: {
            id: 421,
            login: 'user1'
          },
          assigner: {
            id: 422,
            login: 'user2'
          },
          created_at: '2025-10-01 19:05:00 UTC'
        },
        {
          id: 559,
          event: 'assigned',
          assignee: {
            id: 421,
            login: 'user1'
          },
          assigner: {
            id: 422,
            login: 'user2'
          },
          created_at: '2025-10-02 21:05:00 UTC'
        }
      ]
    )
    stub_github('https://api.github.com/user/421', body: { id: 421, login: 'user1' })
    stub_github('https://api.github.com/user/422', body: { id: 422, login: 'user2' })
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    load_it('issue-was-assigned', fb)
    assert(
      fb.one?(
        what: 'issue-was-assigned', repository: 42, issue: 44, where: 'github', who: 421,
        assigner: 422, details: 'foo/foo#44 was assigned to @user1 by @user2.'
      )
    )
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
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    load_it('issue-was-assigned', fb)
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
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', status: 404, body: { message: 'Not Found' })
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    load_it('issue-was-assigned', fb)
    assert_empty(
      fb.query("(eq what 'issue-was-assigned')").each.to_a,
      'A vanished repository must produce no facts and must not abort the judge'
    )
  end

  def test_records_a_reassignment_after_unassignment
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44/events?per_page=100',
      body: [
        {
          id: 560,
          event: 'assigned',
          assignee: { id: 421, login: 'user1' },
          assigner: { id: 422, login: 'user2' },
          created_at: '2025-10-03 09:00:00 UTC'
        }
      ]
    )
    stub_github('https://api.github.com/user/421', body: { id: 421, login: 'user1' })
    stub_github('https://api.github.com/user/422', body: { id: 422, login: 'user2' })
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    fb.with(
      _id: 2, what: 'issue-was-assigned', repository: 42, issue: 44, where: 'github', who: 421,
      assigner: 422, when: Time.parse('2025-10-01 19:05:00 UTC'), unassigned: Time.parse('2025-10-02 12:00:00 UTC'),
      details: 'foo/foo#44 was assigned to @user1 by @user2.'
    )
    load_it('issue-was-assigned', fb)
    assert_equal(
      2,
      fb.query('(and (eq what "issue-was-assigned") (eq issue 44) (eq who 421))').each.to_a.size,
      'the second assignment of the same person must get its own fact'
    )
  end

  def test_skips_assigned_event_with_nil_assignee
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44/events?per_page=100',
      body: [
        {
          id: 561,
          event: 'assigned',
          assignee: nil,
          assigner: { id: 422, login: 'user2' },
          created_at: '2025-10-03 09:00:00 UTC'
        }
      ]
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    load_it('issue-was-assigned', fb)
    assert_empty(
      fb.query('(eq what "issue-was-assigned")').each.to_a,
      'assigned event with nil assignee must be skipped'
    )
  end

  def test_records_assignment_when_assigner_is_nil
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44/events?per_page=100',
      body: [
        {
          id: 562,
          event: 'assigned',
          assignee: { id: 421, login: 'user1' },
          assigner: nil,
          created_at: '2025-10-03 09:00:00 UTC'
        }
      ]
    )
    stub_github('https://api.github.com/user/421', body: { id: 421, login: 'user1' })
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    load_it('issue-was-assigned', fb)
    fact = fb.query('(eq what "issue-was-assigned")').each.first
    refute_nil(fact)
    assert_equal(421, fact.who)
    assert_nil(fact['assigner'])
    assert_equal('foo/foo#44 was assigned to @user1 by a user who has deleted the account.', fact.details)
  end
end
