# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestIssueTransfer < Jp::Test
  using SmartFactbase

  def test_a_new_number_cannot_supply_the_old_opening
    fb = scan('issue-was-opened', 'issue-was-closed', number: 98)
    assert(fb.none?(what: 'issue-was-opened'), 'the opening belongs to issue 98')
    assert_equal('issue', fb.pick(what: 'issue-was-closed').stale, 'the old number should be retired')
  end

  def test_a_new_repository_cannot_supply_the_old_closure
    fb = scan('issue-was-closed', 'issue-was-opened', repository_url: 'https://api.github.com/repos/other/project')
    assert(fb.none?(what: 'issue-was-closed'), 'the closer belongs to the destination repository')
    assert_equal('issue', fb.pick(what: 'issue-was-opened').stale, 'the transferred issue should be retired')
  end

  def test_a_redirect_cannot_supply_the_old_opening
    fb = scan('issue-was-opened', 'issue-was-closed', number: 98, redirect: true)
    assert(fb.none?(what: 'issue-was-opened'), 'no opening can be inferred from a redirect to issue 98')
  end

  def test_retries_an_opening_after_an_incomplete_response
    incomplete.each do |reply|
      fb = scan('issue-was-opened', 'issue-was-closed', pending: reply)
      assert_equal(7, fb.pick(what: 'issue-was-opened').who, 'retry the same issue when GitHub returns its opening')
    end
  end

  def test_retries_a_closure_after_an_incomplete_response
    incomplete.each do |reply|
      fb = scan('issue-was-closed', 'issue-was-opened', pending: reply)
      assert_equal(8, fb.pick(what: 'issue-was-closed').who, 'retry the same issue when GitHub returns its closure')
    end
  end

  def test_a_change_in_case_keeps_the_closure
    fb = scan('issue-was-closed', 'issue-was-opened', repository_url: 'https://api.github.com/repos/Foo/Foo')
    assert_equal(8, fb.pick(what: 'issue-was-closed').who, 'owner and repository are case insensitive')
  end

  private

  def incomplete
    [
      {}, { message: 'Moved Permanently', url: 'https://api.github.com/repositories/99/issues/98' },
      { number: 44 },
      { number: 44, repository_url: '', state: 'closed', created_at: '2026-01-01T12:00:00Z' }
    ]
  end

  def scan(judge, source, redirect: false, pending: nil, **ticket)
    fb = Factbase.new
    fb.with(_id: 1, what: source, repository: 42, issue: 44, where: 'github')
    lookup = 'GET /repos/foo/foo/issues/44'
    routes = {
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /user/7' => { id: 7, login: 'opener' },
      lookup => {
        number: 44, state: 'closed', user: { id: 7 }, created_at: '2026-01-01T12:00:00Z',
        closed_by: { id: 8 }, closed_at: '2026-01-02T12:00:00Z', **ticket
      },
      'GET /repos/foo/foo/issues/44/timeline?per_page=100' => []
    }
    server = Jp::FakeGithub.new(routes)
    if pending
      original = routes[lookup]
      routes[lookup] = pending
      server.run { load_it(judge, fb) }
      assert(fb.none?(what: judge), 'no fact should be created without a confirmed issue')
      assert_nil(fb.pick(what: source)['stale'], 'an incomplete response does not prove a transfer')
      routes[lookup] = original
    end
    server.run do |url|
      if redirect
        path = '/repositories/99/issues/98'
        routes["GET #{path}"] = routes[lookup]
        routes[lookup] = [301, { message: 'Moved Permanently', url: url + path }, { 'Location' => url + path }]
      end
      load_it(judge, fb)
    end
    server.run { load_it(judge, fb) } unless redirect
    assert_equal(pending ? 2 : 1, server.requests.count(lookup), 'only incomplete lookups should be retried')
    fb
  end
end
