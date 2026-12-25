# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../../judges/dimensions-of-terrain/total_files'
require_relative '../../judges/quality-of-service/some_release_hoc_size'
require_relative '../fake_github'
require_relative '../test__helper'

class TestGitReferences < Jp::Test
  using SmartFactbase

  def test_compares_literal_tags_when_recording_a_release
    fb = Factbase.new.with(
      what: 'release-published', where: 'github', repository: 42, release: 1, tag: 'rc#1', when: Time.utc(2026, 1, 1)
    )
    server = github
    server.run { load_it('github-events', fb) }
    release = fb.pick(what: 'release-published', release: 2)
    assert_equal('build%2F2', release.tag)
    assert_equal([7], release['hoc'], server.requests.inspect)
    assert_equal([111], release['contributors'])
  end

  def test_compares_literal_tags_when_measuring_release_size
    $global = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    window = Struct.new(:since, :when).new(Time.utc(2026, 1, 2), Time.utc(2026, 1, 4))
    server = github
    result = server.run { some_release_hoc_size(window) }
    assert_equal([7], result[:some_release_hoc_size], server.requests.inspect)
    assert_equal([1], result[:some_release_commits_size])
  end

  def test_compares_literal_default_branch_with_its_prefix
    $global = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo', size: 42, default_branch: 'main#2' },
      'GET /repos/foo/foo/git/trees/main?recursive=true' => { tree: [{ type: 'blob' }] },
      'GET /repos/foo/foo/git/trees/main%232?recursive=true' => { tree: [{ type: 'blob' }, { type: 'blob' }] }
    )
    result = server.run { total_files(nil) }
    assert_equal(2, result[:total_files], server.requests.inspect)
  end

  private

  def github
    repo = { id: 42, name: 'foo', full_name: 'foo/foo', default_branch: 'master' }
    release = { id: 2, tag_name: 'build%2F2', published_at: Time.utc(2026, 1, 3), author: { id: 777 } }
    Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => repo,
      'GET /repositories/42' => repo,
      'GET /user/777' => { id: 777, login: 'author' },
      'GET /repositories/42/events?per_page=100' => [
        {
          id: 14, created_at: release[:published_at], type: 'ReleaseEvent', repo: { id: 42, name: 'foo/foo' },
          payload: { action: 'published', release: }
        }
      ],
      'GET /repos/foo/foo/releases?per_page=100' => [
        release, { id: 1, tag_name: 'rc#1', published_at: Time.utc(2026, 1, 1) }
      ],
      'GET /repos/foo/foo/compare/rc%231...build%252F2?per_page=100' => {
        total_commits: 1, commits: [{ sha: 'aa1122', author: { id: 111 } }], files: [{ changes: 7 }]
      }
    )
  end
end
