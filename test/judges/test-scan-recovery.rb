# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/github_graph'
require_relative '../fake_github'
require_relative '../test__helper'

class TestScanRecovery < Jp::Test
  using SmartFactbase

  def test_missing_issue_search_recovers_a_temporarily_forbidden_repository
    fb = Factbase.new
    [42, 43].product([1, 3]).each do |id, issue|
      fb.with(where: 'github', what: 'issue-was-opened', repository: id, issue:)
    end
    endpoints = routes.merge(
      'GET /repos/foo/first/issues/2' => { number: 2, created_at: '2025-01-01T00:00:00Z' },
      'GET /repos/foo/second/issues/2' => { number: 2, created_at: '2025-01-02T00:00:00Z' }
    )
    scan('find-missing-issues', fb, endpoints.merge('GET /repositories/42' => 403))
    assert(fb.none?(repository: 42, issue: 2))
    assert(fb.none?(repository: 42, stale: 'repository'))
    assert(fb.one?(what: 'issue-was-opened', repository: 43, issue: 2))
    scan('find-missing-issues', fb, endpoints)
    assert(fb.one?(what: 'issue-was-opened', repository: 42, issue: 2))
    assert(fb.one?(what: 'issue-was-opened', repository: 43, issue: 2))
  end

  def test_type_scan_keeps_the_event_after_a_missing_graphql_node
    fb = Factbase.new.with(where: 'github', what: 'issue-was-opened', repository: 42, issue: 12)
    timeline = %w[gone present].map { |id| { event: 'issue_type_added', node_id: id } }
    graph = Fbe::Graph.allocate
    available = {
      '__typename' => 'IssueTypeAddedEvent', 'createdAt' => '2025-01-01T12:00:00Z',
      'issueType' => { 'id' => 'IT_1', 'name' => 'Bug' },
      'actor' => { '__typename' => 'User', 'login' => 'amy', 'databaseId' => 6 }
    }
    nodes = [{ 'node' => nil }, { 'node' => available }]
    graph.stub(:query, ->(*) { nodes.shift }) do
      Fbe.stub(:github_graph, graph) do
        scan('type-was-attached', fb, routes.merge('GET /repos/foo/first/issues/12/timeline?per_page=100' => timeline))
      end
    end
    assert_empty(nodes)
    assert(fb.one?(what: 'type-was-attached', repository: 42, issue: 12, type: 'Bug', who: 6))
  end

  def test_event_scan_preserves_each_repository_cursor_when_one_feed_is_unavailable
    fb = Factbase.new.with(what: 'iterate', where: 'github', repository: 42, events_were_scanned: 10)
    event = {
      id: '20', type: 'CreateEvent', created_at: '2025-01-02T00:00:00Z', actor: { id: 6 },
      repo: { id: 43, name: 'foo/second' }, payload: { ref_type: 'tag', ref: 'v1' }
    }
    endpoints = routes.merge(
      'GET /repositories/42/events?per_page=100' => 404,
      'GET /repositories/43/events?per_page=100' => [event],
      'GET /user/6' => { id: 6, login: 'amy' }
    )
    scan('github-events', fb, endpoints)
    assert(fb.one?(what: 'iterate', repository: 42, events_were_scanned: 10))
    assert(fb.one?(what: 'iterate', repository: 43, events_were_scanned: 20))
    assert(fb.one?(what: 'tag-was-created', repository: 43, event_id: 20, tag: 'v1'))
  end

  private

  def routes
    first = { id: 42, full_name: 'foo/first' }
    second = { id: 43, full_name: 'foo/second' }
    {
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repos/foo/first' => first, 'GET /repositories/42' => first,
      'GET /repos/foo/second' => second, 'GET /repositories/43' => second
    }
  end

  def scan(judge, fb, endpoints)
    options = Judges::Options.new({ 'repositories' => 'foo/first,foo/second' })
    Jp::FakeGithub.new(endpoints).run { load_it(judge, fb, options) }
  end
end
