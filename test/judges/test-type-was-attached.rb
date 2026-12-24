# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/github_graph'
require_relative '../fake_github'
require_relative '../test__helper'

class TestTypeWasAttached < Jp::Test
  using SmartFactbase

  def scan(fb, routes)
    routes = routes.merge(
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } },
        rate: { remaining: 1000, limit: 1000 }
      }
    )
    server = Jp::FakeGithub.new(routes)
    server.run { load_it('type-was-attached', fb) }
    assert_empty(server.requests - routes.keys)
    server.requests
  end
  private :scan

  def test_marks_stale_when_timeline_returns_not_found
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44/timeline?per_page=100' => [
        404,
        { message: 'Not Found', documentation_url: 'https://docs.github.com', status: '404' }
      ]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/issues/44/timeline?per_page=100')
    assert(
      fb.one?(what: 'issue-was-opened', repository: 42, issue: 44, where: 'github', stale: 'issue'),
      '404 is permanent — issue must be marked stale via Jp.issue_was_lost'
    )
  end

  def test_rescues_forbidden_on_timeline_lookup
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44/timeline?per_page=100' => [
        403,
        { message: 'Resource not accessible by integration' }
      ]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(scan(fb, routes), 'GET /repos/foo/foo/issues/44/timeline?per_page=100')
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_nil(
      f['stale'],
      '403 is transient — fact must NOT be marked stale; next cycle will retry the timeline lookup'
    )
  end

  def test_marks_stale_when_graphql_actor_is_nil
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44/timeline?per_page=100' => [
        {
          id: 100,
          event: 'issue_type_added',
          node_id: 'ITAE_orphan_actor',
          created_at: '2025-09-30 06:14:38 UTC'
        }
      ]
    }
    fake = Fbe::Graph::Fake.new
    nodes = []
    fake.define_singleton_method(:issue_type_event) do |node_id|
      nodes << node_id
      {
        'type' => 'IssueTypeAddedEvent',
        'created_at' => Time.parse('2025-09-30 06:14:38 UTC'),
        'issue_type' => { 'id' => 'IT_x', 'name' => 'Bug', 'description' => 'd' },
        'prev_issue_type' => nil,
        'actor' => { 'login' => nil, 'type' => nil, 'id' => nil, 'name' => nil, 'email' => nil }
      }
    end
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, fake) do
      assert_includes(scan(fb, routes), 'GET /repos/foo/foo/issues/44/timeline?per_page=100')
    end
    assert_equal(['ITAE_orphan_actor'], nodes)
    f = fb.query("(eq what 'type-was-attached')").each.first
    refute_nil(f, 'the fact must still be created when the actor is deleted')
    assert_nil(f['who'], 'who must not be set to nil for a deleted GraphQL actor')
    assert_equal(['who'], f['stale'], 'a deleted GraphQL actor must mark the fact stale on who')
    assert_match(/an unknown actor/, f['details'].first)
  end

  def test_skips_nil_issue_type_and_handles_quotes_in_removed_type
    routes = {
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44/timeline?per_page=100' => [
        {
          id: 99,
          event: 'issue_type_added',
          node_id: 'ITAE_quoted_type',
          created_at: '2025-09-30 06:13:38 UTC'
        },
        {
          id: 100,
          event: 'issue_type_added',
          node_id: 'ITAE_nil_type',
          created_at: '2025-09-30 06:14:38 UTC'
        },
        {
          id: 101,
          event: 'issue_type_removed',
          node_id: 'ITRE_quoted_type',
          created_at: '2025-09-30 06:15:38 UTC'
        }
      ]
    }
    fake = Fbe::Graph::Fake.new
    nodes = []
    fake.define_singleton_method(:issue_type_event) do |node_id|
      nodes << node_id
      case node_id
      when 'ITAE_nil_type'
        {
          'type' => 'IssueTypeAddedEvent',
          'created_at' => Time.parse('2025-09-30 06:14:38 UTC'),
          'issue_type' => nil,
          'prev_issue_type' => nil,
          'actor' => { 'login' => 'alice', 'id' => 7 }
        }
      when 'ITAE_quoted_type'
        {
          'type' => 'IssueTypeAddedEvent',
          'created_at' => Time.parse('2025-09-30 06:13:38 UTC'),
          'issue_type' => { 'id' => 'IT_q', 'name' => "Won't fix", 'description' => 'd' },
          'prev_issue_type' => nil,
          'actor' => { 'login' => 'alice', 'id' => 7 }
        }
      else
        {
          'type' => 'IssueTypeRemovedEvent',
          'created_at' => Time.parse('2025-09-30 06:15:38 UTC'),
          'issue_type' => { 'id' => 'IT_q', 'name' => "Won't fix", 'description' => 'd' },
          'prev_issue_type' => nil,
          'actor' => { 'login' => 'alice', 'id' => 7 }
        }
      end
    end
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, fake) do
      assert_includes(scan(fb, routes), 'GET /repos/foo/foo/issues/44/timeline?per_page=100')
    end
    assert_equal(%w[ITAE_nil_type ITAE_quoted_type ITRE_quoted_type], nodes.sort)
    facts = fb.query("(eq what 'type-was-attached')").each.to_a
    assert_equal(1, facts.size)
    assert_equal("Won't fix", facts.first.type)
    assert_equal('removed', facts.first.stale)
  end
end
