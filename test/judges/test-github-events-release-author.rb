# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require_relative '../fake_github'
require_relative '../test__helper'

class TestGithubEventsReleaseAuthor < Jp::Test
  def test_takes_the_author_of_the_release_not_the_actor
    fb = Factbase.new
    repo = { id: 42, name: 'foo', full_name: 'foo/foo', default_branch: 'master' }
    routes = {
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => repo,
      'GET /repositories/42' => repo,
      'GET /user/777' => { id: 777, login: 'author' },
      'GET /repos/foo/foo/contributors?per_page=100' => [],
      'GET /repos/foo/foo/commits?per_page=1' => [{ sha: 'aa1122' }],
      'GET /repos/foo/foo/commits/aa1122' => { sha: 'aa1122', files: [{ changes: 3 }] },
      'GET /repos/foo/foo/compare/aa1122...1.0.0?per_page=100' => {
        total_commits: 1, commits: [{ sha: 'aa1122' }], files: []
      },
      'GET /repositories/42/events?per_page=100' => [
        {
          id: 14, created_at: Time.now.to_s, actor: { id: 8_086_956 },
          type: 'ReleaseEvent', repo: { id: 42, name: 'foo/foo' },
          payload: {
            action: 'published',
            release: { id: 50, tag_name: '1.0.0', name: 'v1', author: { id: 777 } }
          }
        }
      ]
    }
    server = Jp::FakeGithub.new(routes)
    server.run { load_it('github-events', fb, Judges::Options.new({ 'repositories' => 'foo/foo' })) }
    assert_empty(server.requests - routes.keys)
    f = fb.query("(eq what 'release-published')").each.first
    refute_nil(f, 'a published release must become a fact')
    assert_equal([777], f['who'], 'the author of the release must be written once, not appended next to the actor')
  end
end
