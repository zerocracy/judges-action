# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/github_graph'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPullWasMerged < Jp::Test
  using SmartFactbase

  def test_merged_with_nil_user_in_issue_comments
    routes = closed_pull_routes
    routes['GET /repos/foo/foo/issues/44/comments?per_page=100'] = [{ id: 100, user: nil }]
    routes['GET /repos/foo/foo/issues/comments/100/reactions'] = []
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, routes)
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

  def test_merged_with_nil_user_in_pr_comments
    routes = closed_pull_routes
    routes['GET /repos/foo/foo/pulls/44/comments?per_page=100'] = [{ id: 100, user: nil }]
    routes['GET /repos/foo/foo/pulls/comments/100/reactions'] = []
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, routes)
    assert(
      fb.one?(
        what: 'pull-was-closed', where: 'github', who: 422, repository: 42, issue: 44, hoc: 17,
        comments: 1, comments_appreciated: 0, comments_by_author: 0, comments_by_reviewers: 1,
        comments_resolved: 0, comments_to_code: 1, succeeded_builds: 0, branch: '40',
        details: 'Apparently, foo/foo#44 has been "pull-was-closed".'
      )
    )
  end

  def test_merged_with_multiple_facts_identical_repo
    routes = {}
    routes['GET /repos/foo/foo'] = { id: 42, name: 'foo', full_name: 'foo/foo' }
    routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    routes['GET /repos/foo/foo/pulls/44'] = {
      id: 50, number: 44, user: { id: 421, login: 'user' }, state: 'closed',
      closed_at: Time.parse('2025-10-03 18:00:00 UTC'),
      closed_by: { login: 'user2', id: 422 },
      created_at: Time.parse('2025-10-03 15:35:30 UTC'),
      additions: 12, deletions: 5,
      head: { ref: '40', sha: 'aa123' },
      base: { repo: { id: 42, full_name: 'foo/foo' } }
    }
    routes['GET /repos/foo/foo/pulls/44/reviews?per_page=100'] = []
    routes['GET /repos/foo/foo/pulls/44/comments?per_page=100'] = []
    routes['GET /repos/foo/foo/issues/44/comments?per_page=100'] = []
    routes['GET /repos/foo/foo/commits/aa123/check-runs?per_page=100'] = { check_runs: [] }
    routes['GET /repos/foo/foo/issues/44'] = {
      number: 44, title: 'some title 44', state: 'closed',
      closed_at: Time.parse('2025-10-03 18:00:00 UTC'),
      closed_by: { login: 'user2', id: 422 }
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-reviewed', repository: 42, issue: 44, where: 'github')
    run_merge(fb, routes)
    assert(
      fb.one?(
        what: 'pull-was-closed', where: 'github', who: 422, repository: 42, issue: 44, hoc: 17,
        comments: 0, comments_appreciated: 0, comments_by_author: 0, comments_by_reviewers: 0,
        comments_resolved: 0, comments_to_code: 0, succeeded_builds: 0, branch: '40',
        details: 'Apparently, foo/foo#44 has been "pull-was-closed".'
      )
    )
  end

  def test_pull_was_merged_with_exist_review
    routes = closed_pull_routes
    routes['GET /repos/foo/foo/pulls/44/reviews?per_page=100'] =
      [{ id: 123, user: { id: 142, login: 'user2' }, submitted_at: '2025-09-29 05:05:46 UTC' }]
    routes['GET /repos/foo/foo/pulls/44/reviews/123/comments?per_page=100'] = []
    routes['GET /repos/foo/foo/pulls/comments/100/reactions'] = []
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, routes)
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

  def test_merged_with_aggregated_review_suggestions
    routes = closed_pull_routes
    routes['GET /repos/foo/foo/pulls/44/reviews?per_page=100'] = [
      { id: 123, user: { id: 422, login: 'user2' }, body: 'Look good!', submitted_at: '2025-09-29 05:05:46 UTC' },
      { id: 124, user: { id: 421, login: 'user' }, body: '', submitted_at: '2025-09-29 05:55:00 UTC' },
      { id: 125, user: { id: 421, login: 'user' }, body: '', submitted_at: '2025-09-29 05:57:00 UTC' },
      { id: 126, user: { id: 422, login: 'user2' }, body: '', submitted_at: '2025-09-29 06:00:00 UTC' },
      { id: 127, user: { id: 422, login: 'user2' }, body: 'Perfect!', submitted_at: '2025-09-29 06:45:00 UTC' }
    ]
    suggestion = "```suggestion\nx\n```"
    comments = [
      { id: 1, pull_request_review_id: 123, user: { id: 422 }, body: suggestion },
      { id: 2, pull_request_review_id: 123, user: { id: 422 }, body: suggestion },
      { id: 3, pull_request_review_id: 126, user: { id: 422 }, body: suggestion },
      { id: 4, pull_request_review_id: 126, user: { id: 422 }, body: suggestion, in_reply_to_id: 1 },
      { id: 5, pull_request_review_id: 126, user: { id: 421 }, body: suggestion },
      { id: 6, pull_request_review_id: 124, user: { id: 422 }, body: suggestion }
    ]
    routes['GET /repos/foo/foo/pulls/44/comments?per_page=100'] = comments
    comments.each do |comment|
      routes["GET /repos/foo/foo/pulls/comments/#{comment[:id]}/reactions"] = []
    end
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, routes)
    assert(
      fb.one?(
        what: 'pull-was-closed', where: 'github', who: 422, repository: 42, issue: 44, hoc: 17,
        comments: 6, comments_appreciated: 0, comments_by_author: 1, comments_by_reviewers: 5,
        comments_resolved: 0, comments_to_code: 6, succeeded_builds: 0, branch: '40',
        suggestions: 3, review: Time.parse('2025-09-29 06:45:00 UTC'),
        details: 'Apparently, foo/foo#44 has been "pull-was-closed".'
      )
    )
  end

  def test_leaves_review_unset_when_only_the_author_and_bots_reviewed
    routes = pull_lookup(44)
    routes.merge!(issue_lookup(44))
    routes['GET /repos/foo/foo/pulls/44/reviews?per_page=100'] = [
      {
        id: 1, state: 'COMMENTED', user: { id: 421, login: 'user', type: 'User' },
        submitted_at: '2025-09-29 05:05:46 UTC'
      },
      {
        id: 2, state: 'APPROVED', user: { id: 9, login: 'copilot', type: 'Bot' },
        submitted_at: '2025-09-29 06:00:00 UTC'
      }
    ]
    routes['GET /repos/foo/foo/pulls/44/reviews/2/comments?per_page=100'] = []
    routes['GET /repos/foo/foo/pulls/44/comments?per_page=100'] = []
    routes['GET /repos/foo/foo/issues/44/comments?per_page=100'] = []
    routes['GET /repos/foo/foo/commits/aa123/check-runs?per_page=100'] = { check_runs: [] }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, routes)
    fact = fb.query('(eq what "pull-was-merged")').each.to_a.first
    refute_nil(fact)
    assert_nil(fact['review'])
  end

  def test_rescues_forbidden_on_pull_request_lookup
    routes = {}
    routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    routes['GET /repos/foo/foo'] = { id: 42, full_name: 'foo/foo' }
    rejected = 'GET /repos/foo/foo/pulls/44'
    routes[rejected] = [403, { message: 'Resource not accessible by integration' }]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(run_merge(fb, routes), rejected)
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_nil(f['stale'], '403 is transient — fact must NOT be marked stale; next cycle will retry the pull lookup')
  end

  def test_rescues_not_found_on_pull_request_lookup
    routes = {}
    routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    routes['GET /repos/foo/foo'] = { id: 42, full_name: 'foo/foo' }
    rejected = 'GET /repos/foo/foo/pulls/44'
    routes[rejected] = [
      404, {
        message: 'Not Found',
        documentation_url: 'https://docs.github.com/rest/pulls/pulls#get-a-pull-request',
        status: '404'
      }
    ]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(run_merge(fb, routes), rejected)
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_equal('issue', f.stale, 'Jp.issue_was_lost should mark the fact stale=issue when pull lookup returns 404')
  end

  def test_rescues_forbidden_on_issue_lookup
    routes = successful_pull(45)
    routes.merge!(pull_lookup(44))
    rejected = 'GET /repos/foo/foo/issues/44'
    routes[rejected] = [403, { message: 'Resource not accessible by integration' }]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-opened', repository: 42, issue: 45, where: 'github')
    assert_includes(run_merge(fb, routes), rejected)
    assert_nil(fb.pick(issue: 44, what: 'pull-was-opened')['stale'])
    assert(fb.none?(issue: 44, what: 'pull-was-merged'))
    assert(fb.one?(issue: 45, what: 'pull-was-merged', repository: 42, where: 'github', who: 422))
  end

  def test_rescues_deprecated_on_issue_lookup
    routes = pull_lookup(44)
    rejected = 'GET /repos/foo/foo/issues/44'
    routes[rejected] = [410, { message: 'Gone' }]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(run_merge(fb, routes), rejected)
    assert_equal('issue', fb.pick(issue: 44, what: 'pull-was-opened').stale)
    assert(fb.none?(issue: 44, what: 'pull-was-merged'))
  end

  def test_rescues_forbidden_on_reviews_lookup
    routes = successful_pull(45)
    routes.merge!(pull_lookup(44))
    routes.merge!(issue_lookup(44))
    rejected = 'GET /repos/foo/foo/pulls/44/reviews?per_page=100'
    routes[rejected] = [403, { message: 'Resource not accessible by integration' }]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-opened', repository: 42, issue: 45, where: 'github')
    assert_includes(run_merge(fb, routes), rejected)
    assert_nil(fb.pick(issue: 44, what: 'pull-was-opened')['stale'])
    assert(fb.none?(issue: 44, what: 'pull-was-merged'))
    assert(fb.one?(issue: 45, what: 'pull-was-merged', repository: 42, where: 'github', who: 422))
  end

  def test_skips_pull_when_code_comments_are_forbidden
    routes = successful_pull(44)
    rejected = 'GET /repos/foo/foo/pulls/44/comments?per_page=100'
    routes[rejected] = [403, { message: 'You have exceeded a secondary rate limit' }]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(run_merge(fb, routes), rejected)
    assert(fb.none?(issue: 44, what: 'pull-was-merged'), 'merged fact is saved with comments the api refused')
  end

  def test_rescues_deprecated_on_reviews_lookup
    routes = pull_lookup(44)
    routes.merge!(issue_lookup(44))
    rejected = 'GET /repos/foo/foo/pulls/44/reviews?per_page=100'
    routes[rejected] = [410, { message: 'Gone' }]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(run_merge(fb, routes), rejected)
    assert_equal('issue', fb.pick(issue: 44, what: 'pull-was-opened').stale)
    assert(fb.none?(issue: 44, what: 'pull-was-merged'))
  end

  def test_rescues_not_found_on_repo_name_lookup
    routes = {}
    routes['GET /repos/foo/foo'] = { id: 42, name: 'foo', full_name: 'foo/foo' }
    rejected = 'GET /repositories/42'
    routes[rejected] = [404, { message: 'Not Found' }]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    assert_includes(run_merge(fb, routes), rejected)
    assert_empty(
      fb.query("(eq what 'pull-was-merged')").each.to_a,
      'A vanished repository must produce no facts and must not abort the judge'
    )
  end

  def test_rescues_read_timeout_on_pull_request_lookup
    routes = successful_pull(45)
    fault = 'GET /repos/foo/foo/pulls/44'
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-opened', repository: 42, issue: 45, where: 'github')
    run_merge(fb, routes, fault:, failure: :timeout)
    assert(
      fb.one?(issue: 45, what: 'pull-was-merged', repository: 42, where: 'github', who: 422),
      'a read timeout on the pull lookup did not let the judge go on to the next pull'
    )
  end

  def test_rescues_socket_error_on_issue_lookup
    routes = successful_pull(45)
    routes.merge!(pull_lookup(44))
    fault = 'GET /repos/foo/foo/issues/44'
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-opened', repository: 42, issue: 45, where: 'github')
    run_merge(fb, routes, fault:, failure: :disconnect)
    assert(
      fb.one?(issue: 45, what: 'pull-was-merged', repository: 42, where: 'github', who: 422),
      'a socket error on the issue lookup did not let the judge go on to the next pull'
    )
  end

  def test_rescues_connection_reset_on_reviews_lookup
    routes = successful_pull(45)
    routes.merge!(pull_lookup(44))
    routes.merge!(issue_lookup(44))
    fault = 'GET /repos/foo/foo/pulls/44/reviews?per_page=100'
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-opened', repository: 42, issue: 45, where: 'github')
    run_merge(fb, routes, fault:, failure: :reset)
    assert(
      fb.one?(issue: 45, what: 'pull-was-merged', repository: 42, where: 'github', who: 422),
      'a connection reset on the reviews lookup did not let the judge go on to the next pull'
    )
  end

  def test_dont_crash_when_pull_has_no_hoc
    routes = {}
    routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    routes['GET /repos/foo/foo'] = { id: 42, name: 'foo', full_name: 'foo/foo' }
    routes['GET /repos/foo/foo/pulls/44'] = {
      id: 50, number: 44, user: { id: 421, login: 'user' }, state: 'closed',
      merged_at: Time.parse('2025-09-30 18:00:00 UTC'),
      closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
      created_at: Time.parse('2025-09-30 15:35:30 UTC'),
      changed_files: 1,
      head: { ref: '40', sha: 'aa123' },
      base: { repo: { id: 42, full_name: 'foo/foo' } }
    }
    routes['GET /repos/foo/foo/issues/44'] = {
      number: 44, title: 'some title', state: 'closed',
      closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
      closed_by: { login: 'user2', id: 422 }
    }
    routes['GET /repos/foo/foo/pulls/44/reviews?per_page=100'] = []
    routes['GET /repos/foo/foo/pulls/44/comments?per_page=100'] = []
    routes['GET /repos/foo/foo/issues/44/comments?per_page=100'] = []
    routes['GET /repos/foo/foo/commits/aa123/check-runs?per_page=100'] = { check_runs: [] }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, routes)
    assert_equal(
      0, fb.pick(what: 'pull-was-merged', issue: 44).hoc,
      'A pull request that reports no additions and no deletions cannot abort the judge'
    )
  end

  def test_merges_pull_when_first_fact_is_stale
    routes = successful_pull(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github', stale: 'who')
      .with(_id: 2, what: 'code-was-reviewed', repository: 42, issue: 44, where: 'github')
    run_merge(fb, routes)
    assert(
      fb.one?(what: 'pull-was-merged', repository: 42, issue: 44),
      'pull with a stale opening fact is not merged by its clean review fact'
    )
  end

  def test_merges_pull_when_first_fact_is_foreign
    routes = successful_pull(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'label-was-attached', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, routes)
    assert(
      fb.one?(what: 'pull-was-merged', repository: 42, issue: 44),
      'pull with a foreign fact ahead of its opening fact is not merged'
    )
  end

  def test_merges_pull_when_first_fact_is_elsewhere
    routes = successful_pull(44)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'gitlab')
      .with(_id: 2, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, routes)
    assert(
      fb.one?(what: 'pull-was-merged', repository: 42, issue: 44, where: 'github'),
      'pull with a gitlab fact ahead of its github opening fact is not merged'
    )
  end

  def test_records_the_merged_pulls_changed_files
    routes = successful_pull(44, files: 7)
    fb = Factbase.new
    fb.with(what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, routes)
    assert_equal(7, fb.pick(what: 'pull-was-merged').files, 'the merged fact must keep the changed-file count')
  end

  def test_merged_with_ghost_user_closed_by
    routes = pull_lookup(44)
    routes['GET /repos/foo/foo/issues/44'] = {
      number: 44, title: 'some title 44', state: 'closed',
      closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
      closed_by: { login: 'ghost', id: nil }
    }
    routes['GET /repos/foo/foo/pulls/44/reviews?per_page=100'] = []
    routes['GET /repos/foo/foo/pulls/44/comments?per_page=100'] = []
    routes['GET /repos/foo/foo/issues/44/comments?per_page=100'] = []
    routes['GET /repos/foo/foo/commits/aa123/check-runs?per_page=100'] = { check_runs: [] }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, routes)
    assert(fb.one?(what: 'pull-was-merged', where: 'github', stale: 'who', repository: 42, issue: 44, hoc: 17))
  end

  def test_merged_with_nil_closed_by
    routes = pull_lookup(45)
    routes['GET /repos/foo/foo/issues/45'] = {
      number: 45, title: 'some title 45', state: 'closed',
      closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
      closed_by: nil
    }
    routes['GET /repos/foo/foo/pulls/45/reviews?per_page=100'] = []
    routes['GET /repos/foo/foo/pulls/45/comments?per_page=100'] = []
    routes['GET /repos/foo/foo/issues/45/comments?per_page=100'] = []
    routes['GET /repos/foo/foo/commits/aa123/check-runs?per_page=100'] = { check_runs: [] }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 45, where: 'github')
    run_merge(fb, routes)
    assert(fb.one?(what: 'pull-was-merged', where: 'github', stale: 'who', repository: 42, issue: 45, hoc: 17))
  end

  def test_does_not_request_already_merged_pull
    refute_includes(ignores('pull-was-merged').last, 'GET /repos/foo/foo/pulls/44')
  end

  def test_does_not_request_already_closed_pull
    refute_includes(ignores('pull-was-closed').last, 'GET /repos/foo/foo/pulls/44')
  end

  def test_keeps_factbase_unchanged_for_already_merged_pull
    assert_equal(2, ignores('pull-was-merged').first.size)
  end

  def test_keeps_factbase_unchanged_for_already_closed_pull
    assert_equal(2, ignores('pull-was-closed').first.size)
  end

  def test_records_hijack_when_closed_issue_belongs_to_another_user
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, successful_pull(44), graph: stub_closing_issues({ 40 => [7_001] }))
    assert(
      fb.one?(issue: 44, what: 'pull-was-merged', repository: 42, where: 'github', assignee: 7_001, hijacks: 1),
      'the hijacked issue and its assignee are not recorded on the merged pull'
    )
  end

  def test_records_every_assignee_of_every_hijacked_issue
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, successful_pull(44), graph: stub_closing_issues({ 40 => [7_001], 41 => [7_002, 7_003] }))
    assert_equal(
      [7_001, 7_002, 7_003],
      fb.pick(issue: 44, what: 'pull-was-merged')['assignee'],
      'the assignees of both hijacked issues are not all recorded'
    )
  end

  def test_forgives_pull_that_closes_issue_assigned_to_its_own_author
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, successful_pull(44), graph: stub_closing_issues({ 40 => [7_001, 421] }))
    assert(
      fb.one?(issue: 44, what: 'pull-was-merged', repository: 42, where: 'github', hijacks: 0),
      'an author who is among the assignees is punished anyway'
    )
  end

  def test_forgives_pull_that_closes_issue_assigned_to_nobody
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, successful_pull(44), graph: stub_closing_issues({ 40 => [] }))
    assert(
      fb.one?(issue: 44, what: 'pull-was-merged', repository: 42, where: 'github', hijacks: 0),
      'an unassigned issue is treated as a hijack'
    )
  end

  def test_leaves_assignee_absent_when_closed_issue_has_none
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, successful_pull(44), graph: stub_closing_issues({ 40 => [] }))
    refute_includes(
      fb.pick(issue: 44, what: 'pull-was-merged').all_properties,
      'assignee',
      'an assignee is invented for an issue that has none'
    )
  end

  def test_counts_no_hijacks_when_pull_closes_no_issue
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, successful_pull(44), graph: stub_closing_issues({}))
    assert(
      fb.one?(issue: 44, what: 'pull-was-merged', repository: 42, where: 'github', hijacks: 0),
      'a pull request that closes nothing is not counted as clean'
    )
  end

  def test_records_merged_pull_when_closing_issues_cannot_be_read
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, successful_pull(44), graph: stub_broken_closing_issues)
    assert(
      fb.one?(issue: 44, what: 'pull-was-merged', repository: 42, where: 'github'),
      'a merged pull is forgotten only because its closing issues are unreadable'
    )
  end

  def test_leaves_hijacks_unknown_when_closing_issues_cannot_be_read
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, successful_pull(44), graph: stub_broken_closing_issues)
    refute_includes(
      fb.pick(issue: 44, what: 'pull-was-merged').all_properties,
      'hijacks',
      'a merged pull with unreadable closing issues is guessed to be clean'
    )
  end

  def test_records_merged_pull_when_graphql_reports_errors
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    graph =
      Class.new(Fbe::Graph::Fake) do
        define_method(:query) do |qry|
          next {} unless qry.include?('closingIssuesReferences')
          raise(Fbe::Error, 'GitHub GraphQL query failed: API rate limit exceeded')
        end
      end.new
    run_merge(fb, successful_pull(44), graph: graph)
    refute_includes(
      fb.pick(issue: 44, what: 'pull-was-merged', repository: 42, where: 'github').all_properties,
      'hijacks',
      'a merged pull is not recorded, or is guessed to be clean, when GraphQL reports errors'
    )
  end

  def test_ignores_closing_issues_of_pull_that_was_not_merged
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
    run_merge(fb, closed_pull_routes, graph: stub_closing_issues({ 40 => [7_001] }))
    refute_includes(
      fb.pick(issue: 44, what: 'pull-was-closed').all_properties,
      'hijacks',
      'a pull request that was closed without merging is judged for hijacking'
    )
  end

  private

  def ignores(what)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-opened', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what:, repository: 42, issue: 44, where: 'github')
    [fb, run_merge(fb, successful_pull(44))]
  end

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

  def run_merge(fb, routes, fault: nil, failure: nil, graph: Fbe::Graph::Fake.new)
    routes['GET /rate_limit'] =
      { rate: { remaining: 1000, limit: 1000 }, resources: { search: { remaining: 30, limit: 30 } } }
    server = Jp::FakeGithub.new(routes)
    pending = []
    rackenv = ENV.fetch('RACK_ENV', nil)
    log = Loog::Buffer.new
    ENV['RACK_ENV'] = 'test'
    if fault
      server.define_singleton_method(:answer) do |socket, method, path|
        return super(socket, method, path) unless "#{method} #{path}" == fault
        case failure
        when :timeout then pending << socket.dup
        when :reset then socket.setsockopt(Socket::Option.linger(true, 0))
        end
      end
    end
    server.run do
      call = -> { Fbe.stub(:github_graph, graph) { load_it('pull-was-merged', fb, loog: log) } }
      if failure == :timeout
        client = Octokit::Client.new
        client.define_singleton_method(:connection_options=) do |opts|
          super(opts.merge(request: opts.fetch(:request).merge(timeout: 0.2)))
        end
        Octokit::Client.stub(:new, client) { call.call }
      else
        call.call
      end
    end
    if fault
      assert_includes(server.requests, fault)
      assert_includes(log.to_s, failure == :timeout ? 'Faraday::TimeoutError' : 'Faraday::ConnectionFailed')
      refute(fb.one?(issue: 44, what: 'pull-was-merged'))
    end
    assert_empty(server.requests - routes.keys - [fault])
    server.requests
  ensure
    ENV['RACK_ENV'] = rackenv
    pending.each(&:close)
  end

  def closed_pull_routes
    routes = {}
    routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    routes['GET /repos/foo/foo'] = { id: 42, name: 'foo', full_name: 'foo/foo' }
    routes['GET /repos/foo/foo/pulls/44'] = {
      id: 50, number: 44, user: { id: 421, login: 'user' }, state: 'closed',
      closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
      closed_by: { login: 'user2', id: 422 },
      created_at: Time.parse('2025-09-30 15:35:30 UTC'),
      additions: 12, deletions: 5,
      head: { ref: '40', sha: 'aa123' },
      base: { repo: { id: 42, full_name: 'foo/foo' } }
    }
    routes['GET /repos/foo/foo/issues/44'] = {
      number: 50, title: 'some title 50', state: 'closed',
      closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
      closed_by: { login: 'user2', id: 422 }
    }
    routes['GET /repos/foo/foo/pulls/44/reviews?per_page=100'] = []
    routes['GET /repos/foo/foo/pulls/44/comments?per_page=100'] = []
    routes['GET /repos/foo/foo/issues/44/comments?per_page=100'] = []
    routes['GET /repos/foo/foo/commits/aa123/check-runs?per_page=100'] = { check_runs: [] }
    routes
  end

  def successful_pull(issue, files: 1)
    routes = pull_lookup(issue, files:)
    routes.merge!(issue_lookup(issue))
    routes["GET /repos/foo/foo/pulls/#{issue}/reviews?per_page=100"] = []
    routes["GET /repos/foo/foo/pulls/#{issue}/comments?per_page=100"] = []
    routes["GET /repos/foo/foo/issues/#{issue}/comments?per_page=100"] = []
    routes['GET /repos/foo/foo/commits/aa123/check-runs?per_page=100'] = { check_runs: [] }
    routes
  end

  def pull_lookup(issue, files: 1)
    routes = {}
    routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    routes['GET /repos/foo/foo'] = { id: 42, name: 'foo', full_name: 'foo/foo' }
    routes["GET /repos/foo/foo/pulls/#{issue}"] = {
      id: 50, number: issue, user: { id: 421, login: 'user' }, state: 'closed',
      merged_at: Time.parse('2025-09-30 18:00:00 UTC'),
      closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
      created_at: Time.parse('2025-09-30 15:35:30 UTC'),
      additions: 12, deletions: 5, changed_files: files,
      head: { ref: '40', sha: 'aa123' },
      base: { repo: { id: 42, full_name: 'foo/foo' } }
    }
    routes
  end

  def issue_lookup(issue)
    routes = {}
    routes["GET /repos/foo/foo/issues/#{issue}"] = {
      number: issue, title: "some title #{issue}", state: 'closed',
      closed_at: Time.parse('2025-09-30 18:00:00 UTC'),
      closed_by: { login: 'user2', id: 422 }
    }
    routes
  end
end
