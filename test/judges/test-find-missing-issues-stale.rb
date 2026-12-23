# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestFindMissingIssuesStale < Jp::Test
  using SmartFactbase

  def test_marks_every_fact_of_a_gone_repository_once
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-merged', repository: 42, issue: 46, where: 'github')
    lookup = 'GET /repositories/42'
    routes = {
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      lookup => [404, { message: 'Not Found', documentation_url: 'https://docs.github.com', status: '404' }]
    }
    server = Jp::FakeGithub.new(routes)
    server.run { 3.times { load_it('find-missing-issues', fb) } }
    assert_equal(1, server.requests.count(lookup), 'the missing repository is looked up once')
    assert_empty(server.requests - routes.keys)
    assert_equal([['repository'], ['repository']], fb.query('(exists repository)').each.map { |f| f['stale'] })
  end
end
