# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/github_graph'
require_relative '../test__helper'

class TestPullWasMerged < Jp::Test
  using SmartFactbase

  def test_merged_with_nil_user_in_issue_comments
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44',
      body: {
        id: 50, number: 44, user: { id: 421, login: 'user' }, state: 'closed',
        closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
        closed_by: { login: 'user2', id: 422 },
        created_at: Time.parse('2025-09-30 15:35:30 UTC'),
        additions: 12, deletions: 5,
        head: { ref: '40', sha: 'aa123' },
        base: { repo: { id: 42, full_name: 'foo/foo' } }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44',
      body: {
        number: 50, title: 'some title 50', state: 'closed',
        closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
        closed_by: { login: 'user2', id: 422 }
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/reviews?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/comments?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44/comments?per_page=100',
      body: [{ id: 100, user: nil }]
    )
    stub_github('https://api.github.com/repos/foo/foo/issues/comments/100/reactions', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/commits/aa123/check-runs?per_page=100', body: { check_runs: [] }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      load_it('pull-was-merged', fb)
      assert(
        fb.one?(
          what: 'pull-was-closed', where: 'github', who: 422, repository: 42, issue: 44, hoc: 17,
          comments: 1, comments_appreciated: 0, comments_by_author: 0, comments_by_reviewers: 1,
          comments_resolved: 0, comments_to_code: 0, succeeded_builds: 0, branch: '40',
          details: 'Apparently, foo/foo#44 has been "pull-was-closed".'
        )
      )
      refute_includes(
        fb.query(
          "(and (eq what 'pull-was-closed') (eq repository 42) (eq where 'github') (eq issue 44))"
        ).each.first.all_properties,
        'review',
        'review should not be set when no reviews exist'
      )
    end
  end

  def test_merged_with_nil_user_in_pr_comments
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44',
      body: {
        id: 50, number: 44, user: { id: 421, login: 'user' }, state: 'closed',
        closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
        closed_by: { login: 'user2', id: 422 },
        created_at: Time.parse('2025-09-30 15:35:30 UTC'),
        additions: 12, deletions: 5,
        head: { ref: '40', sha: 'aa123' },
        base: { repo: { id: 42, full_name: 'foo/foo' } }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44',
      body: {
        number: 50, title: 'some title 50', state: 'closed',
        closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
        closed_by: { login: 'user2', id: 422 }
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/reviews?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/comments?per_page=100', body: [{ id: 100, user: nil }])
    stub_github('https://api.github.com/repos/foo/foo/issues/44/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/comments/100/reactions', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/commits/aa123/check-runs?per_page=100', body: { check_runs: [] }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      load_it('pull-was-merged', fb)
      assert(
        fb.one?(
          what: 'pull-was-closed', where: 'github', who: 422, repository: 42, issue: 44, hoc: 17,
          comments: 1, comments_appreciated: 0, comments_by_author: 0, comments_by_reviewers: 1,
          comments_resolved: 0, comments_to_code: 1, succeeded_builds: 0, branch: '40',
          details: 'Apparently, foo/foo#44 has been "pull-was-closed".'
        )
      )
    end
  end

  def test_merged_with_multiple_facts_identical_repo
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44',
      body: {
        id: 50, number: 44, user: { id: 421, login: 'user' }, state: 'closed',
        closed_at: Time.parse('2025-10-03 18:00:00 UTC'),
        closed_by: { login: 'user2', id: 422 },
        created_at: Time.parse('2025-10-03 15:35:30 UTC'),
        additions: 12, deletions: 5,
        head: { ref: '40', sha: 'aa123' },
        base: { repo: { id: 42, full_name: 'foo/foo' } }
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/reviews?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/issues/44/comments?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/commits/aa123/check-runs?per_page=100', body: { check_runs: [] }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44',
      body: {
        number: 44, title: 'some title 44', state: 'closed',
        closed_at: Time.parse('2025-10-03 18:00:00 UTC'),
        closed_by: { login: 'user2', id: 422 }
      }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-reviewed', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      load_it('pull-was-merged', fb)
      assert(
        fb.one?(
          what: 'pull-was-closed', where: 'github', who: 422, repository: 42, issue: 44, hoc: 17,
          comments: 0, comments_appreciated: 0, comments_by_author: 0, comments_by_reviewers: 0,
          comments_resolved: 0, comments_to_code: 0, succeeded_builds: 0, branch: '40',
          details: 'Apparently, foo/foo#44 has been "pull-was-closed".'
        )
      )
    end
  end

  def test_pull_was_merged_with_exist_review
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44',
      body: {
        id: 50, number: 44, user: { id: 421, login: 'user' }, state: 'closed',
        closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
        closed_by: { login: 'user2', id: 422 },
        created_at: Time.parse('2025-09-30 15:35:30 UTC'),
        additions: 12, deletions: 5,
        head: { ref: '40', sha: 'aa123' },
        base: { repo: { id: 42, full_name: 'foo/foo' } }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44',
      body: {
        number: 50, title: 'some title 50', state: 'closed',
        closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
        closed_by: { login: 'user2', id: 422 }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44/reviews?per_page=100',
      body: [{ id: 123, user: { id: 142, login: 'user2' }, submitted_at: '2025-09-29 05:05:46 UTC' }]
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/reviews/123/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/issues/44/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/comments/100/reactions', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/commits/aa123/check-runs?per_page=100', body: { check_runs: [] }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      load_it('pull-was-merged', fb)
      assert(
        fb.one?(
          what: 'pull-was-closed', where: 'github', who: 422, repository: 42, issue: 44, hoc: 17,
          comments: 0, comments_appreciated: 0, comments_by_author: 0, comments_by_reviewers: 0,
          comments_resolved: 0, comments_to_code: 0, succeeded_builds: 0, branch: '40',
          review: Time.parse('2025-09-29 05:05:46 UTC'),
          details: 'Apparently, foo/foo#44 has been "pull-was-closed".'
        )
      )
    end
  end

  def test_merged_with_review_code_suggestions
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44',
      body: {
        id: 50, number: 44, user: { id: 421, login: 'user' }, state: 'closed',
        closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
        closed_by: { login: 'user2', id: 422 },
        created_at: Time.parse('2025-09-30 15:35:30 UTC'),
        additions: 12, deletions: 5,
        head: { ref: '40', sha: 'aa123' },
        base: { repo: { id: 42, full_name: 'foo/foo' } }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44',
      body: {
        number: 50, title: 'some title 50', state: 'closed',
        closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
        closed_by: { login: 'user2', id: 422 }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44/reviews?per_page=100',
      body: [
        { id: 123, user: { id: 422, login: 'user2' }, body: 'Look good!', submitted_at: '2025-09-29 05:05:46 UTC' },
        { id: 124, user: { id: 421, login: 'user' }, body: '', submitted_at: '2025-09-29 05:55:00 UTC' },
        { id: 125, user: { id: 421, login: 'user' }, body: '', submitted_at: '2025-09-29 05:57:00 UTC' },
        { id: 126, user: { id: 422, login: 'user2' }, body: '', submitted_at: '2025-09-29 06:00:00 UTC' },
        { id: 127, user: { id: 422, login: 'user2' }, body: 'Perfect!', submitted_at: '2025-09-29 06:45:00 UTC' }
      ]
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44/reviews/123/comments?per_page=100',
      body: [
        {
          id: 22_099, pull_request_review_id: 123,
          diff_hunk: '@@ -93,4 +93,65 @@ def some_func...', path: 'lib/some/path/file.rb', commit_id: '3e695',
          body: "```suggestion\nx\n```", created_at: '2025-09-29 05:05:00 UTC', user: { id: 422, login: 'user2' }
        },
        {
          id: 22_100, pull_request_review_id: 123,
          diff_hunk: '@@ -93,4 +93,65 @@ def some_func1...', path: 'lib/some/path/file1.rb', commit_id: '3e695',
          body: "```suggestion\nx\n```", created_at: '2025-09-29 05:06:00 UTC', user: { id: 422, login: 'user2' }
        },
        {
          id: 22_101, pull_request_review_id: 123,
          diff_hunk: '@@ -93,4 +93,65 @@ def some_func2...', path: 'lib/some/path/file2.rb', commit_id: '3e695',
          body: "```suggestion\nx\n```", created_at: '2025-09-29 05:07:00 UTC', user: { id: 422, login: 'user2' }
        }
      ]
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44/reviews/124/comments?per_page=100',
      body: [
        {
          id: 22_103, pull_request_review_id: 124,
          diff_hunk: '@@ -93,4 +93,65 @@ def some_func...', path: 'lib/some/path/file1.rb', commit_id: '3e695',
          body: 'Some answer1', created_at: '2025-09-29 05:45:00 UTC', user: { id: 421, login: 'user' },
          in_reply_to_id: 22_100
        }
      ]
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44/reviews/125/comments?per_page=100',
      body: [
        {
          id: 22_104, pull_request_review_id: 125,
          diff_hunk: '@@ -93,4 +93,65 @@ def some_func...', path: 'lib/some/path/file1.rb', commit_id: '3e695',
          body: 'Some answer2', created_at: '2025-09-29 05:56:00 UTC', user: { id: 421, login: 'user' },
          in_reply_to_id: 22_100
        }
      ]
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44/reviews/126/comments?per_page=100',
      body: [
        {
          id: 22_105, pull_request_review_id: 126,
          diff_hunk: '@@ -93,4 +93,65 @@ def some_func...', path: 'lib/some/path/file1.rb', commit_id: '3e695',
          body: "```suggestion\nx\n```", created_at: '2025-09-29 05:56:00 UTC', user: { id: 422, login: 'user2' },
          in_reply_to_id: 22_100
        }
      ]
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/reviews/127/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/issues/44/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/comments/100/reactions', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/commits/aa123/check-runs?per_page=100', body: { check_runs: [] }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      load_it('pull-was-merged', fb)
      assert(
        fb.one?(
          what: 'pull-was-closed', where: 'github', who: 422, repository: 42, issue: 44, hoc: 17,
          comments: 0, comments_appreciated: 0, comments_by_author: 0, comments_by_reviewers: 0,
          comments_resolved: 0, comments_to_code: 0, succeeded_builds: 0, branch: '40',
          suggestions: 3, review: Time.parse('2025-09-29 06:45:00 UTC'),
          details: 'Apparently, foo/foo#44 has been "pull-was-closed".'
        )
      )
    end
  end

  def test_leaves_review_unset_when_only_the_author_and_bots_reviewed
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_base(44)
    stub_pull_was_merged_issue(44)
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44/reviews?per_page=100',
      body: [
        {
          id: 1, state: 'COMMENTED', user: { id: 421, login: 'user', type: 'User' },
          submitted_at: '2025-09-29 05:05:46 UTC'
        },
        {
          id: 2, state: 'APPROVED', user: { id: 9, login: 'copilot', type: 'Bot' },
          submitted_at: '2025-09-29 06:00:00 UTC'
        }
      ]
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/reviews/2/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/issues/44/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/commits/aa123/check-runs?per_page=100', body: { check_runs: [] })
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('pull-was-merged', fb) }
    fact = fb.query('(eq what "pull-was-merged")').each.to_a.first
    refute_nil(fact)
    assert_nil(fact['review'])
  end

  def test_rescues_forbidden_on_pull_request_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44',
      status: 403,
      body: { message: 'Resource not accessible by integration' }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    load_it('pull-was-merged', fb)
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_nil(f['stale'], '403 is transient — fact must NOT be marked stale; next cycle will retry the pull lookup')
  end

  def test_rescues_not_found_on_pull_request_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44',
      status: 404,
      body: {
        message: 'Not Found',
        documentation_url: 'https://docs.github.com/rest/pulls/pulls#get-a-pull-request',
        status: '404'
      }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    load_it('pull-was-merged', fb)
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_equal('issue', f.stale, 'Jp.issue_was_lost should mark the fact stale=issue when pull lookup returns 404')
  end

  def test_rescues_forbidden_on_issue_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(45)
    stub_pull_was_merged_base(44)
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44',
      status: 403,
      body: { message: 'Resource not accessible by integration' }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-opened', repository: 42, issue: 45, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      load_it('pull-was-merged', fb)
      assert_nil(fb.pick(issue: 44, what: 'pull-was-opened')['stale'])
      assert(fb.none?(issue: 44, what: 'pull-was-merged'))
      assert(fb.one?(issue: 45, what: 'pull-was-merged', repository: 42, where: 'github', who: 422))
    end
  end

  def test_rescues_deprecated_on_issue_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_base(44)
    stub_github('https://api.github.com/repos/foo/foo/issues/44', status: 410, body: { message: 'Gone' })
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('pull-was-merged', fb) }
    assert_equal('issue', fb.pick(issue: 44, what: 'pull-was-opened').stale)
    assert(fb.none?(issue: 44, what: 'pull-was-merged'))
  end

  def test_rescues_forbidden_on_reviews_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(45)
    stub_pull_was_merged_base(44)
    stub_pull_was_merged_issue(44)
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44/reviews?per_page=100',
      status: 403,
      body: { message: 'Resource not accessible by integration' }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-opened', repository: 42, issue: 45, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      load_it('pull-was-merged', fb)
      assert_nil(fb.pick(issue: 44, what: 'pull-was-opened')['stale'])
      assert(fb.none?(issue: 44, what: 'pull-was-merged'))
      assert(fb.one?(issue: 45, what: 'pull-was-merged', repository: 42, where: 'github', who: 422))
    end
  end

  def test_skips_pull_when_code_comments_are_forbidden
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(44)
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44/comments?per_page=100',
      status: 403,
      body: { message: 'You have exceeded a secondary rate limit' }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('pull-was-merged', fb) }
    assert(fb.none?(issue: 44, what: 'pull-was-merged'), 'merged fact is saved with comments the api refused')
  end

  def test_rescues_deprecated_on_reviews_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_base(44)
    stub_pull_was_merged_issue(44)
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44/reviews?per_page=100',
      status: 410,
      body: { message: 'Gone' }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('pull-was-merged', fb) }
    assert_equal('issue', fb.pick(issue: 44, what: 'pull-was-opened').stale)
    assert(fb.none?(issue: 44, what: 'pull-was-merged'))
  end

  def test_rescues_not_found_on_repo_name_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', status: 404, body: { message: 'Not Found' })
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    load_it('pull-was-merged', fb)
    assert_empty(
      fb.query("(eq what 'pull-was-merged')").each.to_a,
      'A vanished repository must produce no facts and must not abort the judge'
    )
  end

  def test_rescues_read_timeout_on_pull_request_lookup
    rackenv = ENV.fetch('RACK_ENV', nil)
    ENV['RACK_ENV'] = 'test'
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(45)
    stub_request(:get, 'https://api.github.com/repos/foo/foo/pulls/44').to_raise(Net::ReadTimeout)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-opened', repository: 42, issue: 45, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('pull-was-merged', fb) }
    assert(
      fb.one?(issue: 45, what: 'pull-was-merged', repository: 42, where: 'github', who: 422),
      'a read timeout on the pull lookup did not let the judge go on to the next pull'
    )
  ensure
    rackenv.nil? ? ENV.delete('RACK_ENV') : ENV['RACK_ENV'] = rackenv
  end

  def test_rescues_socket_error_on_issue_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(45)
    stub_pull_was_merged_base(44)
    stub_request(:get, 'https://api.github.com/repos/foo/foo/issues/44').to_raise(SocketError)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-opened', repository: 42, issue: 45, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('pull-was-merged', fb) }
    assert(
      fb.one?(issue: 45, what: 'pull-was-merged', repository: 42, where: 'github', who: 422),
      'a socket error on the issue lookup did not let the judge go on to the next pull'
    )
  end

  def test_rescues_connection_reset_on_reviews_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(45)
    stub_pull_was_merged_base(44)
    stub_pull_was_merged_issue(44)
    stub_request(
      :get, 'https://api.github.com/repos/foo/foo/pulls/44/reviews?per_page=100'
    ).to_raise(Errno::ECONNRESET)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-opened', repository: 42, issue: 45, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('pull-was-merged', fb) }
    assert(
      fb.one?(issue: 45, what: 'pull-was-merged', repository: 42, where: 'github', who: 422),
      'a connection reset on the reviews lookup did not let the judge go on to the next pull'
    )
  end

  def test_dont_crash_when_pull_has_no_hoc
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44',
      body: {
        id: 50, number: 44, user: { id: 421, login: 'user' }, state: 'closed',
        merged_at: Time.parse('2025-09-30 18:00:00 UTC'),
        closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
        created_at: Time.parse('2025-09-30 15:35:30 UTC'),
        changed_files: 1,
        head: { ref: '40', sha: 'aa123' },
        base: { repo: { id: 42, full_name: 'foo/foo' } }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44',
      body: {
        number: 44, title: 'some title', state: 'closed',
        closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
        closed_by: { login: 'user2', id: 422 }
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/reviews?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/issues/44/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/commits/aa123/check-runs?per_page=100', body: { check_runs: [] })
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('pull-was-merged', fb) }
    assert_equal(
      0, fb.pick(what: 'pull-was-merged', issue: 44).hoc,
      'A pull request that reports no additions and no deletions cannot abort the judge'
    )
  end

  def test_merges_pull_when_first_fact_is_stale
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github', stale: 'who')
      .with(_id: 2, what: 'code-was-reviewed', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('pull-was-merged', fb) }
    assert(
      fb.one?(what: 'pull-was-merged', repository: 42, issue: 44),
      'pull with a stale opening fact is not merged by its clean review fact'
    )
  end

  def test_merges_pull_when_first_fact_is_foreign
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'label-was-attached', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('pull-was-merged', fb) }
    assert(
      fb.one?(what: 'pull-was-merged', repository: 42, issue: 44),
      'pull with a foreign fact ahead of its opening fact is not merged'
    )
  end

  def test_merges_pull_when_first_fact_is_elsewhere
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'gitlab')
      .with(_id: 2, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('pull-was-merged', fb) }
    assert(
      fb.one?(what: 'pull-was-merged', repository: 42, issue: 44, where: 'github'),
      'pull with a gitlab fact ahead of its github opening fact is not merged'
    )
  end

  def test_records_the_merged_pulls_changed_files
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(44, files: 7)
    fb = Factbase.new
    fb.with(what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) { load_it('pull-was-merged', fb) }
    assert_equal(7, fb.pick(what: 'pull-was-merged').files, 'the merged fact must keep the changed-file count')
  end

  def test_merged_with_ghost_user_closed_by
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_base(44)
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/44',
      body: {
        number: 44, title: 'some title 44', state: 'closed',
        closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
        closed_by: { login: 'ghost', id: nil }
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/reviews?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/issues/44/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/commits/aa123/check-runs?per_page=100', body: { check_runs: [] })
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      load_it('pull-was-merged', fb)
      assert(fb.one?(what: 'pull-was-merged', where: 'github', stale: 'who', repository: 42, issue: 44, hoc: 17))
    end
  end

  def test_merged_with_nil_closed_by
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_base(45)
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/45',
      body: {
        number: 45, title: 'some title 45', state: 'closed',
        closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
        closed_by: nil
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/45/reviews?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/45/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/issues/45/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/commits/aa123/check-runs?per_page=100', body: { check_runs: [] })
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 45, where: 'github')
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      load_it('pull-was-merged', fb)
      assert(fb.one?(what: 'pull-was-merged', where: 'github', stale: 'who', repository: 42, issue: 45, hoc: 17))
    end
  end

  def test_records_hijack_when_closed_issue_belongs_to_another_user
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, stub_closing_issues({ 40 => [7_001] })) do
      load_it('pull-was-merged', fb)
      assert(
        fb.one?(issue: 44, what: 'pull-was-merged', repository: 42, where: 'github', assignee: 7_001, hijacks: 1),
        'the hijacked issue and its assignee are not recorded on the merged pull'
      )
    end
  end

  def test_records_every_assignee_of_every_hijacked_issue
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, stub_closing_issues({ 40 => [7_001], 41 => [7_002, 7_003] })) do
      load_it('pull-was-merged', fb)
      assert_equal(
        [7_001, 7_002, 7_003],
        fb.pick(issue: 44, what: 'pull-was-merged')['assignee'],
        'the assignees of both hijacked issues are not all recorded'
      )
    end
  end

  def test_forgives_pull_that_closes_issue_assigned_to_its_own_author
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, stub_closing_issues({ 40 => [7_001, 421] })) do
      load_it('pull-was-merged', fb)
      assert(
        fb.one?(issue: 44, what: 'pull-was-merged', repository: 42, where: 'github', hijacks: 0),
        'an author who is among the assignees is punished anyway'
      )
    end
  end

  def test_forgives_pull_that_closes_issue_assigned_to_nobody
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, stub_closing_issues({ 40 => [] })) do
      load_it('pull-was-merged', fb)
      assert(
        fb.one?(issue: 44, what: 'pull-was-merged', repository: 42, where: 'github', hijacks: 0),
        'an unassigned issue is treated as a hijack'
      )
    end
  end

  def test_leaves_assignee_absent_when_closed_issue_has_none
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, stub_closing_issues({ 40 => [] })) do
      load_it('pull-was-merged', fb)
      refute_includes(
        fb.pick(issue: 44, what: 'pull-was-merged').all_properties,
        'assignee',
        'an assignee is invented for an issue that has none'
      )
    end
  end

  def test_counts_no_hijacks_when_pull_closes_no_issue
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, stub_closing_issues({})) do
      load_it('pull-was-merged', fb)
      assert(
        fb.one?(issue: 44, what: 'pull-was-merged', repository: 42, where: 'github', hijacks: 0),
        'a pull request that closes nothing is not counted as clean'
      )
    end
  end

  def test_records_merged_pull_when_closing_issues_cannot_be_read
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, stub_broken_closing_issues) do
      load_it('pull-was-merged', fb)
      assert(
        fb.one?(issue: 44, what: 'pull-was-merged', repository: 42, where: 'github'),
        'a merged pull is forgotten only because its closing issues are unreadable'
      )
    end
  end

  def test_leaves_hijacks_unknown_when_closing_issues_cannot_be_read
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, stub_broken_closing_issues) do
      load_it('pull-was-merged', fb)
      refute_includes(
        fb.pick(issue: 44, what: 'pull-was-merged').all_properties,
        'hijacks',
        'a merged pull with unreadable closing issues is guessed to be clean'
      )
    end
  end

  def test_records_merged_pull_when_graphql_reports_errors
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_success(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    graph =
      Class.new(Fbe::Graph::Fake) do
        define_method(:query) do |qry|
          next {} unless qry.include?('closingIssuesReferences')
          raise(Fbe::Error, 'GitHub GraphQL query failed: API rate limit exceeded')
        end
      end.new
    Fbe.stub(:github_graph, graph) do
      load_it('pull-was-merged', fb)
      refute_includes(
        fb.pick(issue: 44, what: 'pull-was-merged', repository: 42, where: 'github').all_properties,
        'hijacks',
        'a merged pull is not recorded, or is guessed to be clean, when GraphQL reports errors'
      )
    end
  end

  def test_ignores_closing_issues_of_pull_that_was_not_merged
    WebMock.disable_net_connect!
    rate_limit_up
    stub_pull_was_merged_base(44, merged: false)
    stub_pull_was_merged_issue(44)
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/reviews?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/44/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/issues/44/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/commits/aa123/check-runs?per_page=100', body: { check_runs: [] })
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    Fbe.stub(:github_graph, stub_closing_issues({ 40 => [7_001] })) do
      load_it('pull-was-merged', fb)
      refute_includes(
        fb.pick(issue: 44, what: 'pull-was-closed').all_properties,
        'hijacks',
        'a pull request that was closed without merging is judged for hijacking'
      )
    end
  end

  private

  def stub_broken_closing_issues
    Class.new(Fbe::Graph::Fake) do
      define_method(:query) do |qry|
        next {} unless qry.include?('closingIssuesReferences')
        raise(Octokit::Forbidden.new(method: :get, url: 'https://api.github.com', status: 403, body: 'Forbidden'))
      end
    end.new
  end

  def stub_closing_issues(issues)
    Class.new(Fbe::Graph::Fake) do
      define_method(:query) do |qry|
        next {} unless qry.include?('closingIssuesReferences')
        {
          'repository' => {
            'pullRequest' => {
              'closingIssuesReferences' => {
                'pageInfo' => { 'hasNextPage' => false, 'endCursor' => nil },
                'nodes' => issues.map do |number, ids|
                  { 'id' => number, 'assignees' => { 'nodes' => ids.map { |id| { 'databaseId' => id } } } }
                end
              }
            }
          }
        }
      end
    end.new
  end

  def stub_pull_was_merged_success(issue, files: 1)
    stub_pull_was_merged_base(issue, files:)
    stub_pull_was_merged_issue(issue)
    stub_github("https://api.github.com/repos/foo/foo/pulls/#{issue}/reviews?per_page=100", body: [])
    stub_github("https://api.github.com/repos/foo/foo/pulls/#{issue}/comments?per_page=100", body: [])
    stub_github("https://api.github.com/repos/foo/foo/issues/#{issue}/comments?per_page=100", body: [])
    stub_github('https://api.github.com/repos/foo/foo/commits/aa123/check-runs?per_page=100', body: { check_runs: [] })
  end

  def stub_pull_was_merged_base(issue, files: 1, merged: true)
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github(
      "https://api.github.com/repos/foo/foo/pulls/#{issue}",
      body: {
        id: 50, number: issue, user: { id: 421, login: 'user' }, state: 'closed',
        merged_at: merged ? Time.parse('2025-09-30 18:00:00 UTC') : nil,
        closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
        created_at: Time.parse('2025-09-30 15:35:30 UTC'),
        additions: 12, deletions: 5, changed_files: files,
        head: { ref: '40', sha: 'aa123' },
        base: { repo: { id: 42, full_name: 'foo/foo' } }
      }
    )
  end

  def stub_pull_was_merged_issue(issue)
    stub_github(
      "https://api.github.com/repos/foo/foo/issues/#{issue}",
      body: {
        number: issue, title: "some title #{issue}", state: 'closed',
        closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
        closed_by: { login: 'user2', id: 422 }
      }
    )
  end
end
