# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestFixMissingWho < Jp::Test
  using SmartFactbase

  def test_does_not_restore_a_deleted_actor
    fb = Factbase.new
    stamp = Time.utc(2026, 4, 3)
    events = %w[issue-was-opened pull-was-opened issue-was-closed pull-was-closed pull-was-merged]
    (events + %w[issue-was-opened issue-was-opened]).each_with_index do |what, index|
      fb.with(_id: index + 1, what:, repository: 42, issue: index + 1, where: 'github', when: stamp)
    end
    ghost = { id: 10_137, login: 'ghost' }
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/1' => { user: ghost },
      'GET /repos/foo/foo/issues/2' => { user: ghost },
      'GET /repos/foo/foo/issues/3' => { state: 'closed', closed_at: stamp, closed_by: ghost },
      'GET /repos/foo/foo/issues/4' => { state: 'open' },
      'GET /repos/foo/foo/issues/4/events?per_page=100' => [
        { id: 91, event: 'closed', created_at: stamp, actor: ghost }
      ],
      'GET /repos/foo/foo/pulls/5' => { merged_by: ghost },
      'GET /repos/foo/foo/issues/6' => { user: nil },
      'GET /repos/foo/foo/issues/7' => { user: { id: 10_138 } }
    ).run { load_it('fix-missing-who', fb) }
    (1..6).each do |issue|
      fact = fb.pick(issue:)
      assert_nil(fact['who'], "unexpected attribution on #{issue}")
      assert_equal(['who'], fact['stale'])
    end
    assert_equal([10_138], fb.pick(issue: 7)['who'])
    assert_nil(fb.pick(issue: 7)['stale'])
  end

  def test_rescues_forbidden_on_issue_lookup
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44' => [403, { message: 'Resource not accessible by integration' }]
    ).run do
      load_it('fix-missing-who', fb)
    end
    assert_nil(
      fb.pick(issue: 44)['stale'],
      'the fact is stale after a transient 403, while the next cycle must retry the issue lookup'
    )
  end

  def test_rescues_deprecated_on_issue_lookup
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 55, where: 'github')
    Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/55' => [410, { message: 'Issues are disabled for this repo' }]
    ).run do
      load_it('fix-missing-who', fb)
    end
    assert_equal(
      'issue', fb.pick(issue: 55)['stale'].first,
      'the issue is not stale after a permanent 410, while the judge must give up on it'
    )
  end

  def test_reads_merged_by_from_pull_endpoint
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-merged', repository: 42, issue: 66, where: 'github')
    Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/pulls/66' => { number: 66, merged_by: { id: 7, login: 'merger' } }
    ).run do
      load_it('fix-missing-who', fb)
    end
    assert_equal(
      7, fb.pick(issue: 66).who,
      'the author is not the merged_by user of the pull request, while the judge must copy it from there'
    )
  end

  def test_rescues_not_found_on_repo_name_lookup
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repositories/42' => [404, { message: 'Not Found' }]
    ).run do
      load_it('fix-missing-who', fb)
    end
    assert(
      fb.one?(what: 'pull-was-opened', repository: 42, stale: 'repository'),
      'the fact of a vanished repository is not stale, while the judge must mark it instead of aborting'
    )
  end
end
