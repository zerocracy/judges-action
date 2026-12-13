# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestAddReviewCommentsClosed < Jp::Test
  def test_uses_one_lookup_for_all_facts_of_a_pull
    fb = Factbase.new
    kinds = %w[pull-was-reviewed pull-was-reviewed pull-was-merged]
    [42, 43].each do |repo|
      kinds.each_with_index do |kind, who|
        f = fb.insert
        f.where = 'github'
        f.what = kind
        f.issue = 93
        f.repository = repo
        f.who = who + 1
      end
    end
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { limit: 1000, remaining: 999 } },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/43' => { id: 43, full_name: 'foo/bar' },
      'GET /repos/foo/foo/pulls/93' => { review_comments: 0 },
      'GET /repos/foo/bar/pulls/93' => { review_comments: 4 }
    )
    server.run { load_it('add-review-comments', fb) }
    assert_equal([0, 0, 0], fb.query('(eq repository 42)').each.map(&:review_comments))
    assert_equal([4, 4, 4], fb.query('(eq repository 43)').each.map(&:review_comments))
    assert_equal(2, server.requests.count { |path| path.end_with?('/pulls/93') })
  end

  def test_fills_review_comments_of_a_closed_pull
    WebMock.disable_net_connect!
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/93',
      body: {
        default_branch: 'master', additions: 1, deletions: 1,
        comments: 1, review_comments: 2, commits: 2, changed_files: 3
      }
    )
    stub_github(
      'https://api.github.com/repositories/42',
      body: { id: 820_463_873, name: 'foo', full_name: 'foo/foo' }
    )
    stub_github(
      'https://api.github.com/rate_limit',
      body: { rate: { limit: 600, remaining: 590, reset: 1_728_464_472, used: 1, resource: 'core' } }
    )
    fb = Factbase.new
    f = fb.insert
    f.what = 'pull-was-closed'
    f.issue = 93
    f.repository = 42
    f.where = 'github'
    load_it('add-review-comments', fb)
    assert_equal(
      2, fb.query('(eq what "pull-was-closed")').each.first.review_comments,
      'a pull that was closed without merging must get its review comments too'
    )
  end
end
