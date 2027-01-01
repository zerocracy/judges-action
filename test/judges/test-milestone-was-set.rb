# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestMilestoneWasSet < Jp::Test
  using SmartFactbase

  def scan(fb, routes, loog: nil)
    routes = routes.merge(
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } },
        rate: { remaining: 1000, limit: 1000 }
      }
    )
    server = Jp::FakeGithub.new(routes)
    server.run { load_it('milestone-was-set', fb, loog:) }
    assert_empty(server.requests - routes.keys)
    server.requests
  end
  private :scan

  def test_creates_facts_for_milestones
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/milestones?per_page=100&state=all' => [
        {
          number: 1,
          title: 'v1.0',
          description: 'First release',
          state: 'open',
          created_at: '2024-01-15T10:00:00Z',
          due_on: '2024-03-15T10:00:00Z',
          creator: { id: 888, login: 'yegor256' }
        },
        {
          number: 2,
          title: 'v2.0',
          description: 'Second release',
          state: 'open',
          created_at: '2024-06-01T08:00:00Z',
          due_on: nil,
          creator: { id: 999, login: 'other' }
        }
    ]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/milestones?per_page=100&state=all')
    assert(fb.one?(what: 'milestone-was-set', milestone: 1))
    assert(fb.one?(what: 'milestone-was-set', milestone: 2))
    fb.query("(eq what 'milestone-was-set')").each do |f|
      case f.milestone
      when 1
        assert_equal(888, f.who)
        assert_equal(Time.parse('2024-01-15T10:00:00Z'), f.when)
        assert_equal(Time.parse('2024-03-15T10:00:00Z'), f.deadline)
      when 2
        assert_equal(999, f.who)
        assert_equal(Time.parse('2024-06-01T08:00:00Z'), f.when)
        assert_nil(f['deadline'])
      end
    end
  end

  def test_survives_a_milestone_whose_creator_is_gone
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/milestones?per_page=100&state=all' => [
      {
        number: 1,
        title: 'v1.0',
        description: 'First release',
        state: 'open',
        created_at: '2024-01-15T10:00:00Z',
        due_on: nil,
        creator: nil
      }
    ]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/milestones?per_page=100&state=all')
    assert(fb.one?(what: 'milestone-was-set', milestone: 1))
    f = fb.query("(eq what 'milestone-was-set')").each.to_a.first
    assert_equal('who', f.stale)
    assert_nil(f['who'])
  end

  def test_survives_a_milestone_with_empty_creator_object
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/milestones?per_page=100&state=all' => [
      {
        number: 2,
        title: 'v2.0',
        description: 'Second release',
        state: 'open',
        created_at: '2024-02-15T10:00:00Z',
        due_on: nil,
        creator: {}
      }
    ]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/milestones?per_page=100&state=all')
    assert(fb.one?(what: 'milestone-was-set', milestone: 2))
    f = fb.query("(and (eq what 'milestone-was-set') (eq milestone 2))").each.to_a.first
    assert_equal('who', f.stale)
    assert_nil(f['who'])
  end

  def test_empty_milestones_list
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/milestones?per_page=100&state=all' => []
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/milestones?per_page=100&state=all')
    assert_empty(fb.query("(eq what 'milestone-was-set')").each.to_a)
  end

  def test_skips_milestones_already_in_factbase
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/milestones?per_page=100&state=all' => [
      {
        number: 1,
        title: 'v1.0',
        state: 'open',
        created_at: '2024-01-15T10:00:00Z',
        due_on: nil,
        creator: { id: 888, login: 'yegor256' }
      }
    ]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    fb.with(_id: 2, what: 'milestone-was-set', repository: 42, milestone: 1, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/milestones?per_page=100&state=all')
    assert_equal(1, fb.query("(eq what 'milestone-was-set')").each.to_a.size)
  end

  def test_rescues_not_found_on_milestones_list
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/milestones?per_page=100&state=all' => [404, { message: 'Not Found' }]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/milestones?per_page=100&state=all')
    assert_empty(fb.query("(eq what 'milestone-was-set')").each.to_a)
  end

  def test_rescues_deprecated_on_milestones_list
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/milestones?per_page=100&state=all' => [410, { message: 'Gone' }]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/milestones?per_page=100&state=all')
    assert_empty(fb.query("(eq what 'milestone-was-set')").each.to_a)
  end

  def test_rescues_not_found_on_repo_name_lookup
    routes = { 'GET /repositories/42' => [404, { message: 'Not Found' }] }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repositories/42')
    assert_empty(fb.query("(eq what 'milestone-was-set')").each.to_a)
    assert(fb.one?(repository: 42, stale: 'repository'))
  end

  def test_rescues_forbidden_on_repo_name_lookup
    routes = { 'GET /repositories/42' => [403, { message: 'Resource not accessible by integration' }] }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repositories/42')
    assert_empty(fb.query("(eq what 'milestone-was-set')").each.to_a)
  end

  def test_rescues_forbidden_on_milestones_list
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/milestones?per_page=100&state=all' => [
        403,
        { message: 'Resource not accessible by integration' }
      ]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/milestones?per_page=100&state=all')
    assert_empty(fb.query("(eq what 'milestone-was-set')").each.to_a)
  end

  def test_dont_warn_about_known_milestones
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/milestones?per_page=100&state=all' => [
        { number: 1, title: 'v1.0', created_at: '2024-01-15T10:00:00Z', creator: { id: 888 } },
        { number: 2, title: 'v2.0', created_at: '2024-06-01T08:00:00Z', creator: { id: 999 } }
    ]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'milestone-was-set', repository: 42, milestone: 1, where: 'github')
      .with(_id: 2, what: 'milestone-was-set', repository: 42, milestone: 2, where: 'github')
    loog = Loog::Buffer.new
    assert_includes(scan(fb, routes, loog:), 'GET /repos/foo/foo/milestones?per_page=100&state=all')
    assert_empty(
      loog.to_s.scan('already in the factbase'),
      'Milestones already in the factbase cannot be re-checked and warned about on every cycle'
    )
  end

  def test_scopes_known_milestones_to_the_service_and_repository
    fb = Factbase.new
    fb.with(_id: 1, where: 'github', repository: 42, what: 'milestone-was-set', milestone: 1)
      .with(_id: 2, where: 'github', repository: 43, what: 'milestone-was-set', milestone: 2)
      .with(_id: 3, where: 'gitlab', repository: 42, what: 'milestone-was-set', milestone: 3)
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/43' => { id: 43, full_name: 'foo/bar' },
      'GET /repos/foo/bar/milestones?per_page=100&state=all' => [],
      'GET /repos/foo/foo/milestones?per_page=100&state=all' => [1, 2, 3].map do |n|
        { number: n, title: "v#{n}", created_at: '2024-02-01T10:00:00Z', creator: { id: 90 + n } }
      end
    }
    scan(fb, routes)
    assert_equal(5, fb.all.size)
    assert(fb.one?(where: 'github', repository: 42, milestone: 1))
    assert(fb.one?(where: 'github', repository: 42, milestone: 2, who: 92))
    assert(fb.one?(where: 'github', repository: 42, milestone: 3, who: 93))
    assert(fb.one?(where: 'github', repository: 43, milestone: 2))
    assert(fb.one?(where: 'gitlab', repository: 42, milestone: 3))
  end

  def test_adds_only_the_unknown_milestone
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/milestones?per_page=100&state=all' => [
        { number: 1, title: 'v1.0', created_at: '2024-01-15T10:00:00Z', creator: { id: 888 } },
        { number: 2, title: 'v2.0', created_at: '2024-06-01T08:00:00Z', creator: { id: 999 } }
    ]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'milestone-was-set', repository: 42, milestone: 1, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/milestones?per_page=100&state=all')
    assert(
      fb.one?(what: 'milestone-was-set', repository: 42, milestone: 2, who: 999),
      'A milestone missing from the factbase cannot stay missing when its neighbours are known'
    )
  end

  def test_scans_a_repository_in_testing_mode
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    load_it('milestone-was-set', fb, Judges::Options.new({ 'repositories' => 'foo/foo', 'testing' => true }))
    assert_empty(
      fb.query("(eq what 'milestone-was-set')").each.to_a,
      'The judge cannot break when the GitHub client is faked'
    )
  end
end
