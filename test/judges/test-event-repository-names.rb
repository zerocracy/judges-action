# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestEventRepositoryNames < Jp::Test
  using SmartFactbase

  def test_reuses_resolved_repository_names_only_inside_one_feed
    fb = Factbase.new
    names = ['foo/foo', 'foo/renamed']
    ids = [42, 43]
    names.each_with_index do |name, index|
      n = 10 + (index * 3)
      events = [event(n + 2, 42), event(n + 1, 43), event(n, 43)]
      server = Jp::FakeGithub.new(
        'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
        'GET /repos/foo/foo' => { id: 42, full_name: name },
        'GET /repositories/42' => { id: 42, full_name: name },
        'GET /repositories/43' => { id: 43, full_name: 'bar/other' },
        'GET /repositories/42/events?per_page=100' => events,
        'GET /user/7' => { id: 7, login: 'alice' }
      )
      server.run { load_it('github-events', fb) }
      assert_includes(fb.pick(what: 'issue-was-opened', issue: n + 2).details, "#{name}##{n + 2}")
      assert_includes(fb.pick(what: 'issue-was-opened', issue: n + 1).details, "bar/other##{n + 1}")
      assert_equal([1, 1], ids.map { |id| server.requests.count("GET /repositories/#{id}") })
    end
  end

  private

  def event(id, repo)
    {
      id:, type: 'IssuesEvent', created_at: '2025-09-30T12:00:00Z', actor: { id: 7 }, repo: { id: repo },
      payload: { action: 'opened', issue: { number: id } }
    }
  end
end
