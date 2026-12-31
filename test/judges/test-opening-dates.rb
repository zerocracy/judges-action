# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestOpeningDates < Jp::Test
  using SmartFactbase

  def test_retries_an_undated_earliest_issue
    boundary('find-earliest-issue', 'asc')
  end

  def test_retries_an_undated_latest_issue
    boundary('find-latest-issue', 'desc')
  end

  def test_keeps_the_search_seed_after_an_undated_result
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', where: 'github', repository: 42, issue: 45)
    scan(
      'find-all-issues', fb,
      'GET /repos/foo/foo/issues/45' => opening(45),
      search => { total_count: 2, incomplete_results: false, items: [opening(46, nil), opening(47)] }
    )
    assert_equal([45, 47], numbers(fb))
    scan(
      'find-all-issues', fb,
      'GET /repos/foo/foo/issues/45' => opening(45),
      search => { total_count: 2, incomplete_results: false, items: [opening(46), opening(47)] }
    )
    assert_equal([45, 46, 47], numbers(fb))
  end

  def test_does_not_retry_an_opening_already_in_the_report
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', where: 'github', repository: 42, issue: 45)
    scan(
      'find-all-issues', fb,
      'GET /repos/foo/foo/issues/45' => opening(45),
      search => { total_count: 2, incomplete_results: false, items: [opening(45, nil), opening(47)] }
    )
    assert_equal([45, 47], numbers(fb))
    assert_equal(47, fb.query('(exists min_issue_was_found)').first.min_issue_was_found)
  end

  def test_keeps_an_undated_gap_open_and_fills_the_next_one
    fb = Factbase.new
    [45, 48].each { |n| fb.with(_id: n, what: 'issue-was-opened', where: 'github', repository: 42, issue: n) }
    scan(
      'find-missing-issues', fb,
      'GET /repos/foo/foo/issues/46' => opening(46, nil),
      'GET /repos/foo/foo/issues/47' => opening(47)
    )
    assert_equal([45, 47, 48], numbers(fb))
    scan('find-missing-issues', fb, 'GET /repos/foo/foo/issues/46' => opening(46))
    assert_equal([45, 46, 47, 48], numbers(fb))
  end

  private

  def search
    'GET /search/issues?order=asc&per_page=100' \
      '&q=repo%3Afoo%2Ffoo+type%3Aissue+created%3A%3E%3D2025-05-04&sort=created'
  end

  def numbers(fb)
    fb.query("(eq what 'issue-was-opened')").map(&:issue).sort!
  end

  def boundary(judge, direction)
    fb = Factbase.new
    page = "GET /repos/foo/foo/issues?direction=#{direction}&page=1&per_page=1&sort=created&state=all"
    scan(judge, fb, page => [opening(46, nil)])
    assert_empty(numbers(fb))
    scan(judge, fb, page => [opening(46)])
    assert_equal([46], numbers(fb))
  end

  def opening(number, date = '2025-05-04T01:02:03Z')
    { number:, user: { id: 44, login: 'tester' }, created_at: date }
  end

  def scan(judge, fb, routes)
    server = Jp::FakeGithub.new(
      {
        'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
        'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
        'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
        'GET /user/44' => { login: 'tester' }
      }.merge(routes)
    )
    server.run { load_it(judge, fb) }
    assert_empty(routes.keys - server.requests)
  end
end
