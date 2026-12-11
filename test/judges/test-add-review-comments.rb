# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestAddReviewComments < Jp::Test
  def test_leaves_a_missing_count_for_retry_and_keeps_processing_the_other_pull
    routes = responses(42, { id: 93, comments: nil }, { id: 94, comments: 0 })
    fb = Factbase.new
    [93, 94].each do |issue|
      fact = fb.insert
      fact.what = 'pull-was-reviewed'
      fact.issue = issue
      fact.repository = 42
      fact.where = 'github'
    end
    assert_equal(%w[93 94], scan(fb, routes).grep(%r{/pulls/}).map { |path| path.split('/').last }.sort!)
    assert_nil(fb.query('(eq issue 93)').each.first['review_comments'])
    assert_equal([0], fb.query('(eq issue 94)').each.first['review_comments'])
    routes = responses(42, { id: 93, comments: 2 })
    assert_equal(['GET /repos/foo/foo/pulls/93'], scan(fb, routes).grep(%r{/pulls/}))
    assert_equal([2], fb.query('(eq issue 93)').each.first['review_comments'])
  end

  def test_sets_review_comments_when_missing
    pl = { id: 93, comments: 2 }
    repo = 42
    routes = responses(repo, pl)
    what = 'pull-was-reviewed'
    fb = Factbase.new
    fact = fb.insert
    fact.what = what
    fact.issue = pl[:id]
    fact.repository = repo
    fact.where = 'github'
    assert_includes(scan(fb, routes), "GET /repos/foo/foo/pulls/#{pl[:id]}")
    facts = fb.query("(eq what \"#{what}\")").each.to_a
    assert_equal(pl[:id], facts.first.issue)
    assert_equal(2, facts.first.review_comments)
  end

  def test_does_not_overwrite_existing_review_comments
    pl = { id: 93, comments: 2 }
    repo = 42
    routes = responses(repo, pl)
    what = 'pull-was-reviewed'
    fb = Factbase.new
    fact = fb.insert
    fact.what = what
    fact.issue = pl[:id]
    fact.repository = repo
    fact.where = 'github'
    fact.review_comments = 1
    assert_empty(scan(fb, routes).grep(%r{/repositories/|/pulls/}))
    facts = fb.query("(eq what \"#{what}\")").each.to_a
    assert_equal(pl[:id], facts.first.issue)
    assert_equal(1, facts.first.review_comments)
  end

  def test_adds_review_comments_to_bare_facts
    pulls = [{ id: 93, comments: 2 }, { id: 94, comments: 1 }, { id: 95, comments: 4 }]
    repo = 42
    routes = responses(repo, *pulls)
    what = 'pull-was-reviewed'
    fb = Factbase.new
    pulls.each do |pl|
      fact = fb.insert
      fact.what = what
      fact.issue = pl[:id]
      fact.repository = repo
      fact.where = 'github'
    end
    assert_equal(3, scan(fb, routes).grep(%r{/pulls/}).uniq.size)
    facts = fb.query("(eq what \"#{what}\")").each.to_a
    assert_equal(pulls.size, facts.size)
    facts.each do |f|
      assert_equal(pulls.find { |pl| pl[:id] == f.issue }[:comments], f.review_comments)
    end
  end

  def test_handles_not_found_repo
    pl = { id: 93, comments: 2 }
    repo = 90
    routes = responses(repo, pl)
    what = 'pull-was-reviewed'
    fb = Factbase.new
    fact = fb.insert
    fact.what = what
    fact.issue = pl[:id]
    fact.repository = repo
    fact.where = 'github'
    requests = scan(fb, routes)
    assert_includes(requests, 'GET /repositories/90')
    assert_empty(requests.grep(%r{/pulls/}))
    facts = fb.query("(eq what '#{what}')").each.to_a
    assert_equal(pl[:id], facts.first.issue)
    assert_equal('repository', facts.first['stale'].first)
  end

  def test_skips_fact_already_marked_stale
    routes = {}
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = 93
    fact.repository = 90
    fact.where = 'github'
    fact.stale = 'repository'
    assert_empty(scan(fb, routes).grep(%r{/repositories/|/pulls/}))
    assert_nil(fb.query('(eq issue 93)').each.first['review_comments'])
  end

  def test_marks_stale_on_deprecated_repo
    routes = {}
    routes['GET /repositories/91'] = [410, { message: 'Repository access blocked' }]
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = 93
    fact.repository = 91
    fact.where = 'github'
    requests = scan(fb, routes)
    assert_includes(requests, 'GET /repositories/91')
    assert_equal('repository', fb.query('(eq issue 93)').each.first['stale'].first)
  end

  def test_leaves_other_facts_unaffected_by_stale_repo
    good = { id: 94, comments: 3 }
    routes = responses(42, good)
    routes['GET /repositories/91'] = [404, { message: 'Not Found' }]
    fb = Factbase.new
    lost = fb.insert
    lost.what = 'pull-was-reviewed'
    lost.issue = 93
    lost.repository = 91
    lost.where = 'github'
    found = fb.insert
    found.what = 'pull-was-reviewed'
    found.issue = good[:id]
    found.repository = 42
    found.where = 'github'
    requests = scan(fb, routes)
    assert_includes(requests, 'GET /repositories/91')
    assert_includes(requests, 'GET /repos/foo/foo/pulls/94')
    assert_equal(good[:comments], fb.query("(eq issue #{good[:id]})").each.first.review_comments)
  end

  def test_rescues_forbidden_on_repo_lookup
    routes = {}
    routes['GET /repositories/42'] = [403, { message: 'Resource not accessible by integration' }]
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = 44
    fact.repository = 42
    fact.where = 'github'
    requests = scan(fb, routes)
    assert_includes(requests, 'GET /repositories/42')
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_nil(
      f['stale'],
      '403 is transient — seed fact must NOT be marked stale=repository; next cycle will retry the repo lookup'
    )
  end

  def test_rescues_forbidden_on_pull_request_lookup
    routes = {}
    routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    routes['GET /repos/foo/foo/pulls/44'] = [403, { message: 'Resource not accessible by integration' }]
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = 44
    fact.repository = 42
    fact.where = 'github'
    requests = scan(fb, routes)
    assert_includes(requests, 'GET /repos/foo/foo/pulls/44')
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_nil(f['stale'], '403 is transient — fact must NOT be marked stale; pull lookup will retry next cycle')
  end

  def test_rescues_server_error_on_repo_lookup
    routes = {}
    routes['GET /repositories/42'] = [500, { message: 'Internal Server Error' }]
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = 44
    fact.repository = 42
    fact.where = 'github'
    requests = scan(fb, routes)
    assert_includes(requests, 'GET /repositories/42')
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_nil(
      f['stale'],
      '500 is transient — seed fact must NOT be marked stale=repository; next cycle will retry the repo lookup'
    )
  end

  def test_rescues_server_error_on_pull_request_lookup
    routes = {}
    routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    routes['GET /repos/foo/foo/pulls/44'] = [500, { message: 'Internal Server Error' }]
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = 44
    fact.repository = 42
    fact.where = 'github'
    requests = scan(fb, routes)
    assert_includes(requests, 'GET /repos/foo/foo/pulls/44')
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_nil(f['stale'], '500 is transient — fact must NOT be marked stale; pull lookup will retry next cycle')
  end

  def test_sets_review_comments_for_merged_pulls
    pl = { id: 96, comments: 5 }
    repo = 42
    routes = responses(repo, pl)
    what = 'pull-was-merged'
    fb = Factbase.new
    fact = fb.insert
    fact.what = what
    fact.issue = pl[:id]
    fact.repository = repo
    fact.where = 'github'
    assert_includes(scan(fb, routes), "GET /repos/foo/foo/pulls/#{pl[:id]}")
    facts = fb.query("(eq what \"#{what}\")").each.to_a
    assert_equal(1, facts.size)
    assert_equal(
      pl[:comments], facts.first.review_comments,
      "the 'pull-was-merged' branch of the judge's 'or' term is not picked up"
    )
  end

  def test_sets_zero_review_comments
    pl = { id: 97, comments: 0 }
    repo = 42
    routes = responses(repo, pl)
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = pl[:id]
    fact.repository = repo
    fact.where = 'github'
    assert_includes(scan(fb, routes), "GET /repos/foo/foo/pulls/#{pl[:id]}")
    f = fb.query("(eq issue #{pl[:id]})").each.first
    refute_nil(f['review_comments'], "a pull with no review comments must get 'review_comments' set to zero")
    assert_equal(0, f.review_comments)
  end

  def test_ignores_facts_from_other_platforms
    pl = { id: 98, comments: 3 }
    repo = 42
    routes = responses(repo, pl)
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = pl[:id]
    fact.repository = repo
    fact.where = 'gitlab'
    assert_empty(scan(fb, routes).grep(%r{/repositories/|/pulls/}))
    f = fb.query("(eq issue #{pl[:id]})").each.first
    assert_nil(f['review_comments'], "the fact about ##{pl[:id]} is not from GitHub, the judge must not touch it")
  end

  private

  def scan(fb, routes)
    routes = routes.merge(
      'GET /rate_limit' => { rate: { limit: 600, remaining: 590, reset: 1_728_464_472, used: 1, resource: 'core' } }
    )
    server = Jp::FakeGithub.new(routes)
    server.run { load_it('add-review-comments', fb) }
    assert_empty(server.requests - routes.keys)
    server.requests
  end

  def responses(repo, *pulls)
    info = { id: 820_463_873, name: 'foo', full_name: 'foo/foo' }
    routes = { "GET /repositories/#{repo}" => repo == 90 ? [404, info] : info }
    pulls.each do |pull|
      routes["GET /repos/foo/foo/pulls/#{pull[:id]}"] = {
        default_branch: 'master', additions: 1, deletions: 1, comments: 1,
        review_comments: pull[:comments], commits: 2, changed_files: 3
      }
    end
    routes
  end
end
