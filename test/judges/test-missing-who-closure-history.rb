# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestMissingWhoClosureHistory < Jp::Test
  using SmartFactbase

  def test_restores_who_from_the_recorded_closure_of_a_reopened_or_reclosed_ticket
    fb = Factbase.new
    old = Time.utc(2025, 1, 1)
    recent = Time.utc(2025, 2, 1)
    fb.with(_id: 1, what: 'issue-was-closed', repository: 10, issue: 41, where: 'github', when: old)
    fb.with(_id: 2, what: 'pull-was-closed', repository: 10, issue: 42, where: 'github', when: old)
    fb.with(_id: 3, what: 'issue-was-closed', repository: 10, issue: 43, where: 'github', when: recent)
    fb.with(_id: 4, what: 'issue-was-closed', repository: 10, issue: 44, where: 'github', when: old)
    final = { state: 'closed', closed_at: recent, closed_by: { id: 8 } }
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repositories/10' => { id: 10, full_name: 'example/widgets' },
      'GET /repos/example/widgets' => { id: 10, full_name: 'example/widgets' },
      'GET /repos/example/widgets/issues/41' => final,
      'GET /repos/example/widgets/issues/41/events?per_page=100' => [
        { event: 'closed', created_at: old, actor: { id: 3 } },
        { event: 'closed', created_at: recent, actor: { id: 8 } }
      ],
      'GET /repos/example/widgets/issues/42' => { state: 'open', closed_by: nil, closed_at: nil },
      'GET /repos/example/widgets/issues/42/events?per_page=100' => [
        { event: 'closed', created_at: old, actor: { id: 4 } }, { event: 'reopened', created_at: recent }
      ],
      'GET /repos/example/widgets/issues/43' => final,
      'GET /repos/example/widgets/issues/44' => final,
      'GET /repos/example/widgets/issues/44/events?per_page=100' => [{ event: 'closed', created_at: recent }]
    ).run do |url|
      load_it('fix-missing-who', fb)
      assert_not_requested(:get, "#{url}/repos/example/widgets/issues/43/events?per_page=100")
    end
    assert_equal(3, fb.pick(issue: 41).who)
    assert_equal(4, fb.pick(issue: 42).who)
    assert_equal(8, fb.pick(issue: 43).who)
    assert_nil(fb.pick(issue: 44)['who'])
    assert_nil(fb.pick(issue: 44)['stale'])
  end

  def test_incomplete_or_ambiguous_closure_history_does_not_assign_the_current_closer
    fb = Factbase.new
    stamp = Time.utc(2025, 1, 1)
    [45, 46].each do |issue|
      fb.with(_id: issue, what: 'issue-was-closed', repository: 10, issue:, where: 'github', when: stamp)
    end
    final = { state: 'closed', closed_at: Time.utc(2025, 2, 1), closed_by: { id: 8 } }
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repositories/10' => { id: 10, full_name: 'example/widgets' },
      'GET /repos/example/widgets/issues/45' => final,
      'GET /repos/example/widgets/issues/45/events?per_page=100' => [403, { message: 'Forbidden' }],
      'GET /repos/example/widgets/issues/46' => final,
      'GET /repos/example/widgets/issues/46/events?per_page=100' => [
        { event: 'closed', created_at: stamp, actor: { id: 3 } },
        { event: 'closed', created_at: stamp, actor: { id: 4 } }
      ]
    ).run { load_it('fix-missing-who', fb) }
    [45, 46].each do |issue|
      assert_nil(fb.pick(issue:)['who'])
      assert_nil(fb.pick(issue:)['stale'])
    end
  end

  def test_a_rate_limited_history_remains_eligible_and_the_next_ticket_is_restored
    fb = Factbase.new
    day = Time.utc(2025, 1, 1)
    fb.with(what: 'issue-was-closed', repository: 10, issue: 47, where: 'github', when: day)
    fb.with(what: 'pull-was-closed', repository: 10, issue: 48, where: 'github', when: day)
    routes = closure_routes(day)
    events = 'GET /repos/example/widgets/issues/47/events?per_page=100'
    Jp::FakeGithub.new(routes.merge(events => [429, { message: 'Too many requests' }])).run do
      load_it('fix-missing-who', fb)
    end
    assert_nil(fb.pick(issue: 47)['who'])
    assert_nil(fb.pick(issue: 47)['stale'])
    assert_equal(8, fb.pick(issue: 48).who)
    Jp::FakeGithub.new(routes.merge(events => [{ event: 'closed', created_at: day, actor: { id: 3 } }])).run do
      load_it('fix-missing-who', fb)
    end
    assert_equal(3, fb.pick(issue: 47).who)
  end

  def test_an_invalid_closure_history_request_still_raises
    fb = Factbase.new
    day = Time.utc(2025, 1, 1)
    fb.with(what: 'issue-was-closed', repository: 10, issue: 47, where: 'github', when: day)
    routes = closure_routes(day)
    routes['GET /repos/example/widgets/issues/47/events?per_page=100'] = [422, { message: 'Validation failed' }]
    Jp::FakeGithub.new(routes).run do
      error = assert_raises(Octokit::ClientError) { load_it('fix-missing-who', fb) }
      assert_equal(422, error.response_status)
    end
  end

  def test_an_event_repeated_across_pages_is_one_closure
    fb = Factbase.new
    day = Time.utc(2025, 1, 1)
    fb.with(what: 'issue-was-closed', repository: 10, issue: 47, where: 'github', when: day)
    fb.with(what: 'pull-was-closed', repository: 10, issue: 49, where: 'github', when: day)
    routes = closure_routes(day)
    event = { id: 582, event: 'closed', created_at: day, actor: { id: 3 } }
    page = '/repos/example/widgets/issues/47/events?page=2'
    routes['GET /repos/example/widgets/issues/47/events?per_page=100'] =
      [200, [event], { 'Link' => %(<#{page}>; rel="next") }]
    routes["GET #{page}"] = [event]
    routes['GET /repos/example/widgets/issues/49'] = { state: 'open', closed_by: nil, closed_at: nil }
    routes['GET /repos/example/widgets/issues/49/events?per_page=100'] = [event, event.merge(id: 583)]
    server = Jp::FakeGithub.new(routes)
    server.run { load_it('fix-missing-who', fb) }
    assert_includes(server.requests, "GET #{page}")
    assert_equal([3], fb.pick(issue: 47)['who'])
    assert_nil(fb.pick(issue: 49)['who'])
  end

  private

  def closure_routes(day)
    {
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repositories/10' => { id: 10, full_name: 'example/widgets' },
      'GET /repos/example/widgets/issues/47' => { state: 'open', closed_by: nil, closed_at: nil },
      'GET /repos/example/widgets/issues/48' => { state: 'closed', closed_at: day, closed_by: { id: 8 } }
    }
  end
end
