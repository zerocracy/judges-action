# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestFindMissingIssuesStale < Jp::Test
  using SmartFactbase

  def test_stops_in_a_gap_and_resumes_with_the_next_missing_issue
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'issue-was-opened', repository: 42, issue: 47, where: 'github')
    first = 'GET /repos/foo/foo/issues/45'
    second = 'GET /repos/foo/foo/issues/46'
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      first => 404,
      second => { number: 46, created_at: '2025-09-27T06:03:16Z', user: nil }
    )
    server.run do
      expire_after(server, first, fb)
      assert(fb.one?(what: 'issue-was-lost', issue: 45))
      refute_includes(server.requests, second)
      assert(fb.none?(issue: 46))
      load_it('find-missing-issues', fb)
    end
    assert_equal(1, server.requests.count(first))
    assert_equal(1, server.requests.count(second))
    assert(fb.one?(what: 'issue-was-opened', issue: 46))
  end

  def test_defers_the_head_request_if_the_issue_consumed_the_remaining_time
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'issue-was-opened', repository: 42, issue: 46, where: 'github')
    issue = 'GET /repos/foo/foo/issues/45'
    head = 'GET /repos/foo/foo/pulls/45'
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      issue => { number: 45, created_at: '2025-09-27T06:03:16Z', user: nil, pull_request: {} },
      head => { head: { ref: 'topic' } }
    )
    server.run do
      expire_after(server, issue, fb)
      refute_includes(server.requests, head)
      assert(fb.none?(issue: 45))
      load_it('find-missing-issues', fb)
    end
    assert_equal(1, server.requests.count(head))
    assert(fb.one?(what: 'pull-was-opened', issue: 45, branch: 'topic'))
  end

  def test_marks_every_fact_of_a_gone_repository_once
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-merged', repository: 42, issue: 46, where: 'github')
    lookup = 'GET /repositories/42'
    routes = {
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      lookup => [404, { message: 'Not Found', documentation_url: 'https://docs.github.com', status: '404' }]
    }
    server = Jp::FakeGithub.new(routes)
    server.run { 3.times { load_it('find-missing-issues', fb) } }
    assert_equal(1, server.requests.count(lookup), 'the missing repository is looked up once')
    assert_empty(server.requests - routes.keys)
    assert_equal([['repository'], ['repository']], fb.query('(exists repository)').each.map { |f| f['stale'] })
  end

  private

  def expire_after(server, request, fb)
    start = Time.utc(2025, 10, 1)
    now = -> { server.requests.include?(request) ? start + 95 : start }
    options = Judges::Options.new({ 'repositories' => 'foo/foo', 'timeout' => 100 })
    Time.stub(:now, now) { load_it('find-missing-issues', fb, options) }
  end
end
