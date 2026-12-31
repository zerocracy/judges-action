# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestIssueOpenedDetails < Jp::Test
  using SmartFactbase

  def test_describes_the_issue_and_its_author
    assert_match(%r{foo/foo#44\b.*@alice\b}, recover({ id: 421, login: 'alice' }).details)
  end

  def test_describes_an_issue_with_a_deleted_author
    assert_match(%r{foo/foo#44\b.*deleted.*account}, recover(nil).details)
  end

  private

  def recover(user)
    fb = Factbase.new
    fb.with(what: 'issue-was-closed', repository: 42, issue: 44, where: 'github')
    Jp::FakeGithub.new(
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000, limit: 1000 }
      },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /user/421' => { id: 421, login: 'alice' },
      'GET /repos/foo/foo/issues/44' => {
        number: 44, repository_url: 'https://api.github.com/repos/foo/foo', created_at: '2025-01-01T12:00:00Z', user:
      }
    ).run do
      load_it('issue-was-opened', fb)
    end
    fb.pick(what: 'issue-was-opened')
  end
end
