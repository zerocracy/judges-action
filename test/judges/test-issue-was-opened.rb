# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestIssueWasOpened < Jp::Test
  using SmartFactbase

  def test_rescues_forbidden_on_issue_lookup
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-closed', repository: 42, issue: 44, where: 'github')
    Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44' => [403, { message: 'Resource not accessible by integration' }]
    ).run do
      load_it('issue-was-opened', fb)
    end
    assert_nil(
      fb.pick(issue: 44)['stale'],
      'the fact is stale after a transient 403, while the next cycle must retry the lookup'
    )
  end

  def test_records_opening_when_author_is_not_accessible
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-closed', repository: 42, issue: 45, where: 'github')
    Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/45' => {
        number: 45, repository_url: 'https://api.github.com/repos/foo/foo',
        user: { id: 44, login: 'spammer' }, created_at: '2025-09-27 06:03:16 UTC'
      },
      'GET /user/44' => [404, { message: 'Not Found' }]
    ).run do
      load_it('issue-was-opened', fb)
    end
    assert(fb.one?(what: 'issue-was-opened', issue: 45, repository: 42, who: 44))
    assert_equal(
      'The issue foo/foo#45 has been opened earlier by user #44.',
      fb.pick(what: 'issue-was-opened', issue: 45, repository: 42).details
    )
  end

  def test_survives_an_issue_whose_author_is_gone
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-closed', repository: 42, issue: 44, where: 'github')
    Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44' => {
        repository_url: 'https://api.github.com/repos/foo/foo',
        number: 44, created_at: Time.parse('2025-01-01 12:00:00 UTC'), user: nil
      }
    ).run do
      load_it('issue-was-opened', fb)
    end
    f = fb.picks(what: 'issue-was-opened').first
    refute_nil(f, 'no fact was made for an issue whose author deleted the account')
    assert_equal('who', f['stale'].first)
  end

  def test_rescues_not_found_on_repo_name_lookup
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-closed', repository: 42, issue: 44, where: 'github')
    Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repositories/42' => [404, { message: 'Not Found' }]
    ).run do
      load_it('issue-was-opened', fb)
    end
    assert(
      fb.none?(what: 'issue-was-opened'),
      'a vanished repository produced facts, while the judge must make none and not abort'
    )
  end
end
