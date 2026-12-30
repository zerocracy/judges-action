# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/tombstone'
require_relative '../fake_github'
require_relative '../test__helper'

class TestFindTombstonedIssue < Jp::Test
  def test_find_earliest_issue_skips_buried_issue
    assert_skips_buried_first('find-earliest-issue', 'asc')
  end

  def test_find_latest_issue_skips_buried_issue
    assert_skips_buried_first('find-latest-issue', 'desc')
  end

  def test_find_all_issues_skips_buried_issue
    fb = Factbase.new
    fb.insert.then do |f|
      f.issue = 45
      f.repository = 42
      f.what = 'issue-was-opened'
      f.where = 'github'
    end
    Fbe::Tombstone.new(fb:).bury!('github', 42, 46)
    search =
      '/search/issues?order=asc&per_page=100' \
      '&q=repo%3Afoo%2Ffoo+type%3Aissue+created%3A%3E%3D2025-05-04&sort=created'
    routes = {
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => { id: 42 },
      'GET /repositories/42' => { full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/45' => { created_at: Time.parse('2025-05-04') },
      "GET #{search}" => {
        total_count: 2, incomplete_results: false, items: [
          { number: 45, created_at: Time.parse('2025-05-04'), user: { id: 4242 } },
          { number: 46, created_at: Time.parse('2025-05-05'), user: { id: 4242 } }
        ]
      },
      'GET /user/4242' => { login: 'yegor256' }
    }
    server = Jp::FakeGithub.new(routes)
    server.run { load_it('find-all-issues', fb) }
    assert_includes(server.requests, "GET #{search}")
    assert_empty(server.requests - routes.keys)
    assert_empty(
      fb.query("(and (eq issue 46) (eq what 'issue-was-opened'))").each.to_a,
      'find-all-issues must not open a fact for an issue buried in the tombstone'
    )
  end

  private

  def assert_skips_buried_first(judge, direction)
    fb = Factbase.new
    Fbe::Tombstone.new(fb:).bury!('github', 42, 3)
    repository = { id: 42, name: 'foo', full_name: 'foo/foo' }
    list = "/repos/foo/foo/issues?direction=#{direction}&page=1&per_page=1&sort=created&state=all"
    routes = {
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repos/foo/foo' => repository,
      'GET /repositories/42' => repository,
      "GET #{list}" => [
        { id: 123, number: 3, user: { id: 44, login: 'user' }, created_at: '2025-09-27 05:03:16 UTC' }
      ],
      'GET /user/44' => { id: 44, login: 'user' }
    }
    server = Jp::FakeGithub.new(routes)
    server.run { load_it(judge, fb) }
    assert_includes(server.requests, "GET #{list}")
    assert_empty(server.requests - routes.keys)
    assert_empty(
      fb.query("(and (eq issue 3) (eq what 'issue-was-opened'))").each.to_a,
      "#{judge} must not open a fact for an issue buried in the tombstone"
    )
  end
end
