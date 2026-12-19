# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../judges/quality-of-service/some_release_hoc_size'
require_relative '../fake_github'
require_relative '../test__helper'

class TestReleaseFileChanges < Jp::Test
  using SmartFactbase

  def test_a_release_still_has_commits_when_one_file_lacks_its_change_count
    fb = Factbase.new
    fb.with(
      what: 'release-published', repository: 42, where: 'github', tag: 'v1', release: 1, when: Time.utc(2025, 1, 1)
    )
    event = {
      id: '200', type: 'ReleaseEvent', created_at: '2025-02-01T00:00:00Z', repo: { id: 42 }, actor: { id: 7 },
      payload: { action: 'published', release: { id: 2, tag_name: 'v2' } }
    }
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42/events?per_page=100' => [event],
      'GET /repos/foo/foo/compare/v1...v2?per_page=100' => incomplete,
      'GET /user/7' => { id: 7, login: 'alice' }
    )
    server.run { load_it('github-events', fb) }
    release = fb.pick(what: 'release-published', tag: 'v2')
    assert_nil(release['hoc'])
    assert_equal(1, release.commits)
    assert_equal('abc', release.last_commit)
    assert_equal([9], release['contributors'])
  end

  def test_keeps_complete_sizes_and_commit_counts_in_the_same_window
    fact = Struct.new(:since, :when).new(Time.utc(2025, 1, 1), Time.utc(2025, 2, 1))
    releases = 4.downto(1).map { |n| { tag_name: "v#{n}", published_at: fact.since + n } }
    diffs = [incomplete, { total_commits: 0, files: [] }, { total_commits: 2, files: [{ changes: 4 }, { changes: 0 }] }]
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { false }
    octo.define_singleton_method(:releases) { |_| releases }
    octo.define_singleton_method(:compare) { |*| diffs.shift }
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_release_hoc_size(fact)
        assert_equal([0, 4], metrics[:some_release_hoc_size])
        assert_equal([1, 0, 2], metrics[:some_release_commits_size])
      end
    end
  end

  private

  def incomplete
    {
      total_commits: 1, commits: [{ sha: 'abc', author: { id: 9 } }],
      files: [{ filename: 'a', changes: 3 }, { filename: 'b' }]
    }
  end
end
