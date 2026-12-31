# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestIssueOpenedOnPull < Jp::Test
  using SmartFactbase

  def test_a_label_for_a_pull_request_does_not_create_an_issue_opening_fact
    fb = Factbase.new
    [41, 42, 43].each { |n| fb.with(_id: n, what: 'label-was-attached', repository: 10, issue: n, where: 'github') }
    fb.with(_id: 44, what: 'pull-was-opened', repository: 10, issue: 41, where: 'github')
    issue = {
      repository_url: 'https://api.github.com/repos/example/widgets',
      created_at: '2025-02-01T10:00:00Z', user: { id: 8 }
    }
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repositories/10' => { id: 10, full_name: 'example/widgets' },
      'GET /repos/example/widgets' => { id: 10, full_name: 'example/widgets' },
      'GET /repos/example/widgets/issues/41' => issue.merge(number: 41, pull_request: { url: 'pulls/41' }),
      'GET /repos/example/widgets/issues/42' => issue.merge(number: 42, pull_request: { url: 'pulls/42' }),
      'GET /repos/example/widgets/issues/43' => issue.merge(number: 43),
      'GET /user/8' => { id: 8, login: 'author' }
    ).run do |url|
      load_it('issue-was-opened', fb)
      assert_equal([43], fb.picks(what: 'issue-was-opened').map(&:issue))
      assert_equal([41], fb.picks(what: 'pull-was-opened').map(&:issue))
      assert_not_requested(:get, "#{url}/repos/example/widgets/issues/41")
    end
  end
end
