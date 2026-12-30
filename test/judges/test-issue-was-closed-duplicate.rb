# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/if_absent'
require 'judges/options'
require_relative '../fake_github'
require_relative '../test__helper'

class TestIssueWasClosedDuplicate < Jp::Test
  using SmartFactbase

  def test_asks_for_no_timeline_of_an_already_closed_issue
    timeline = 'GET /repos/foo/foo/issues/52/timeline?per_page=100'
    github = Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/52' => {
        repository_url: 'https://api.github.com/repos/foo/foo',
        number: 52, title: 'some title 52', state: 'closed',
        closed_at: Time.parse('2025-07-10 10:00:00 UTC'),
        closed_by: { login: 'user1', id: 222_111 }
      },
      timeline => []
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 52, where: 'github')
    github.run do
      Fbe.stub(:if_absent, ->(*, **, &_blk) {}) { load_it('issue-was-closed', fb) }
    end
    assert_includes(github.requests, 'GET /repos/foo/foo/issues/52')
    refute_includes(github.requests, timeline, 'an issue already closed cannot cost a timeline call')
  end
end
