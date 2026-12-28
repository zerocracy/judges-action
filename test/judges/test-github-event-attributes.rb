# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/github_graph'
require_relative '../fake_github'
require_relative '../test__helper'

class TestGithubEventAttributes < Jp::Test
  using SmartFactbase

  def test_uses_the_downloaded_review_comments_to_measure_suggestions
    reviewer = { id: 11, login: 'bob' }
    suggestion = { id: 410, user: reviewer, pull_request_review_id: 50, body: "```suggestion\nreplacement\n```" }
    fb = scan(
      'PullRequestEvent', { action: 'closed', pull_request: { number: 44 } },
      'GET /repos/foo/foo/pulls/44' => pull,
      'GET /repos/foo/foo/pulls/44/reviews?per_page=100' => [
        { id: 50, user: reviewer, submitted_at: '2025-09-30T11:00:00Z', state: 'APPROVED' }
      ],
      'GET /repos/foo/foo/pulls/44/comments?per_page=100' => [suggestion],
      'GET /repos/foo/foo/issues/44/comments?per_page=100' => [],
      'GET /repos/foo/foo/pulls/comments/410/reactions' => [],
      'GET /repos/foo/foo/pulls/44/reviews/50/comments?per_page=100' => 404,
      'GET /repos/foo/foo/commits/abc/check-runs?per_page=100' => { check_runs: [] }
    )
    closure = fb.pick(what: 'pull-was-closed')
    assert_equal(1, closure.comments_to_code)
    assert_equal(1, closure.suggestions)
    refute(@requests.any? { |path| path.include?('/reviews/50/comments') })
  end

  def test_records_the_branch_of_a_closed_pull
    fb = scan(
      'PullRequestEvent', { action: 'closed', pull_request: { number: 44 } },
      'GET /repos/foo/foo/pulls/44' => pull,
      'GET /repos/foo/foo/pulls/44/reviews?per_page=100' => [],
      'GET /repos/foo/foo/pulls/44/comments?per_page=100' => [],
      'GET /repos/foo/foo/issues/44/comments?per_page=100' => [],
      'GET /repos/foo/foo/commits/abc/check-runs?per_page=100' => { check_runs: [] }
    )
    assert_equal('feature-branch', fb.pick(what: 'pull-was-closed').branch)
  end

  def test_compares_only_with_previous_releases_from_github
    fb =
      scan(
        'ReleaseEvent', { action: 'published', release: { id: 451, name: 'Release', tag_name: 'v2' } },
        'GET /repos/foo/foo/compare/v1...v2?per_page=100' => { total_commits: 2, commits: [], files: [] },
        'GET /repos/foo/foo/compare/foreign...v2?per_page=100' => { total_commits: 99, commits: [], files: [] }
      ) do |facts|
        [['github', 'v1', 1], ['gitlab', 'foreign', 2]].each do |where, tag, day|
          facts.with(what: 'release-published', where:, tag:, repository: 42, when: Time.utc(2025, 9, day))
        end
      end
    assert_equal(2, fb.pick(what: 'release-published', where: 'github', tag: 'v2').commits)
  end

  def test_records_the_commit_count_of_a_reviewed_pull
    assert_equal(5, review.commits, 'the review fact must keep the pull commit count')
  end

  def test_records_the_file_count_of_a_reviewed_pull
    assert_equal(7, review.files, 'the review fact must keep the pull changed-file count')
  end

  def test_describes_an_opened_issue
    fb = scan('IssuesEvent', { action: 'opened', issue: { number: 44 } })
    assert_match(%r{foo/foo#44\b.*opened.*@alice\b}, fb.pick(what: 'issue-was-opened').details)
  end

  def test_describes_a_closed_issue
    fb = scan('IssuesEvent', { action: 'closed', issue: { number: 44 } })
    assert_match(%r{foo/foo#44\b.*closed.*@alice\b}, fb.pick(what: 'issue-was-closed').details)
  end

  def test_describes_a_created_tag
    fb = scan('CreateEvent', { ref_type: 'tag', ref: 'v1.2.3' })
    assert_match(%r{v1\.2\.3.*foo/foo.*@alice\b}, fb.pick(what: 'tag-was-created').details)
  end

  def test_records_the_published_release_id
    fb = scan(
      'ReleaseEvent', { action: 'published', release: { id: 451, name: 'Release', tag_name: 'v1.2.3' } },
      'GET /repos/foo/foo/contributors?per_page=100' => [],
      'GET /repos/foo/foo/commits?per_page=1' => [{ sha: 'abc' }],
      'GET /repos/foo/foo/compare/abc...v1.2.3?per_page=100' => {
        status: 'identical', total_commits: 0, commits: [], files: []
      }
    )
    release = fb.pick(what: 'release-published')
    assert_equal(451, release.release, 'the release ID must come from the event')
    assert_equal(Time.utc(2025, 9, 30, 12), release.when, 'the event time is used when the publication date is absent')
  end

  def test_records_the_identified_contributors_of_a_first_release
    fb = scan(
      'ReleaseEvent', { action: 'published', release: { id: 451, name: 'First', tag_name: 'v1' } },
      'GET /repos/foo/foo/contributors?per_page=100' => [{ type: 'Anonymous' }, { id: 87 }],
      'GET /repos/foo/foo/commits?per_page=1' => [{ sha: 'abc' }],
      'GET /repos/foo/foo/compare/abc...v1?per_page=100' => { total_commits: 0, commits: [], files: [] }
    )
    assert_equal([87], fb.pick(what: 'release-published')['contributors'])
  end

  private

  def pull
    {
      number: 44, user: { id: 99 }, additions: 10, deletions: 2,
      comments: 0, review_comments: 0, commits: 5, changed_files: 7,
      head: { ref: 'feature-branch', sha: 'abc' },
      base: { repo: { id: 42, full_name: 'foo/foo' } }
    }
  end

  def review
    fb = scan(
      'PullRequestReviewEvent', { action: 'created', pull_request: { number: 44 }, review: { state: 'approved' } },
      'GET /repos/foo/foo/pulls/44' => pull
    )
    fb.pick(what: 'pull-was-reviewed')
  end

  def scan(type, payload, routes = {})
    fb = Factbase.new
    yield(fb) if block_given?
    event = { id: 123, created_at: '2025-09-30T12:00:00Z', actor: { id: 42 }, repo: { id: 42 }, type:, payload: }
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000, limit: 1000 }
      },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /user/42' => { id: 42, login: 'alice' },
      'GET /repositories/42/events?per_page=100' => [event],
      **routes
    )
    server.run do
      Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('github-events', fb) }
    end
    @requests = server.requests
    fb
  end
end
