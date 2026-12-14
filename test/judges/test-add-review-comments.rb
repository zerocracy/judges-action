# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../test__helper'

class TestAddReviewComments < Jp::Test
  def test_leaves_a_missing_count_for_retry_and_keeps_processing_the_other_pull
    WebMock.disable_net_connect!
    stub(42, { id: 93, comments: nil }, { id: 94, comments: 0 })
    fb = Factbase.new
    [93, 94].each do |issue|
      fact = fb.insert
      fact.what = 'pull-was-reviewed'
      fact.issue = issue
      fact.repository = 42
      fact.where = 'github'
    end
    load_it('add-review-comments', fb)
    assert_nil(fb.query('(eq issue 93)').each.first['review_comments'])
    assert_equal([0], fb.query('(eq issue 94)').each.first['review_comments'])
    stub(42, { id: 93, comments: 2 })
    load_it('add-review-comments', fb)
    assert_equal([2], fb.query('(eq issue 93)').each.first['review_comments'])
  end

  def test_sets_review_comments_when_missing
    WebMock.disable_net_connect!
    pl = { id: 93, comments: 2 }
    repo = 42
    stub(repo, pl)
    what = 'pull-was-reviewed'
    fb = Factbase.new
    fact = fb.insert
    fact.what = what
    fact.issue = pl[:id]
    fact.repository = repo
    fact.where = 'github'
    load_it('add-review-comments', fb)
    facts = fb.query("(eq what \"#{what}\")").each.to_a
    assert_equal(pl[:id], facts.first.issue)
    assert_equal(2, facts.first.review_comments)
  end

  def test_does_not_overwrite_existing_review_comments
    WebMock.disable_net_connect!
    pl = { id: 93, comments: 2 }
    repo = 42
    stub(repo, pl)
    what = 'pull-was-reviewed'
    fb = Factbase.new
    fact = fb.insert
    fact.what = what
    fact.issue = pl[:id]
    fact.repository = repo
    fact.where = 'github'
    fact.review_comments = 1
    load_it('add-review-comments', fb)
    facts = fb.query("(eq what \"#{what}\")").each.to_a
    assert_equal(pl[:id], facts.first.issue)
    assert_equal(1, facts.first.review_comments)
  end

  def test_adds_review_comments_to_bare_facts
    WebMock.disable_net_connect!
    pulls = [{ id: 93, comments: 2 }, { id: 94, comments: 1 }, { id: 95, comments: 4 }]
    repo = 42
    stub(repo, *pulls)
    what = 'pull-was-reviewed'
    fb = Factbase.new
    pulls.each do |pl|
      fact = fb.insert
      fact.what = what
      fact.issue = pl[:id]
      fact.repository = repo
      fact.where = 'github'
    end
    load_it('add-review-comments', fb)
    facts = fb.query("(eq what \"#{what}\")").each.to_a
    assert_equal(pulls.size, facts.size)
    facts.each do |f|
      assert_equal(pulls.find { |pl| pl[:id] == f.issue }[:comments], f.review_comments)
    end
  end

  def test_handles_not_found_repo
    WebMock.disable_net_connect!
    pl = { id: 93, comments: 2 }
    repo = 90
    stub(repo, pl)
    what = 'pull-was-reviewed'
    fb = Factbase.new
    fact = fb.insert
    fact.what = what
    fact.issue = pl[:id]
    fact.repository = repo
    fact.where = 'github'
    load_it('add-review-comments', fb)
    facts = fb.query("(eq what '#{what}')").each.to_a
    assert_equal(pl[:id], facts.first.issue)
    assert_equal('repository', facts.first['stale'].first)
  end

  def test_skips_fact_already_marked_stale
    WebMock.disable_net_connect!
    rate_limit_up
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = 93
    fact.repository = 90
    fact.where = 'github'
    fact.stale = 'repository'
    load_it('add-review-comments', fb)
    assert_nil(fb.query('(eq issue 93)').each.first['review_comments'])
  end

  def test_marks_stale_on_deprecated_repo
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/91', status: 410, body: { message: 'Repository access blocked' })
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = 93
    fact.repository = 91
    fact.where = 'github'
    load_it('add-review-comments', fb)
    assert_equal('repository', fb.query('(eq issue 93)').each.first['stale'].first)
  end

  def test_leaves_other_facts_unaffected_by_stale_repo
    WebMock.disable_net_connect!
    good = { id: 94, comments: 3 }
    stub(42, good)
    stub_github('https://api.github.com/repositories/91', status: 404, body: { message: 'Not Found' })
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
    load_it('add-review-comments', fb)
    assert_equal(good[:comments], fb.query("(eq issue #{good[:id]})").each.first.review_comments)
  end

  def test_rescues_forbidden_on_repo_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repositories/42',
      status: 403,
      body: { message: 'Resource not accessible by integration' }
    )
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = 44
    fact.repository = 42
    fact.where = 'github'
    load_it('add-review-comments', fb)
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_nil(
      f['stale'],
      '403 is transient — seed fact must NOT be marked stale=repository; next cycle will retry the repo lookup'
    )
  end

  def test_rescues_forbidden_on_pull_request_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44',
      status: 403,
      body: { message: 'Resource not accessible by integration' }
    )
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = 44
    fact.repository = 42
    fact.where = 'github'
    load_it('add-review-comments', fb)
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_nil(f['stale'], '403 is transient — fact must NOT be marked stale; pull lookup will retry next cycle')
  end

  def test_rescues_server_error_on_repo_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', status: 500, body: { message: 'Internal Server Error' })
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = 44
    fact.repository = 42
    fact.where = 'github'
    load_it('add-review-comments', fb)
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_nil(
      f['stale'],
      '500 is transient — seed fact must NOT be marked stale=repository; next cycle will retry the repo lookup'
    )
  end

  def test_rescues_server_error_on_pull_request_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/44',
      status: 500,
      body: { message: 'Internal Server Error' }
    )
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = 44
    fact.repository = 42
    fact.where = 'github'
    load_it('add-review-comments', fb)
    f = fb.query('(eq issue 44)').each.first
    refute_nil(f)
    assert_nil(f['stale'], '500 is transient — fact must NOT be marked stale; pull lookup will retry next cycle')
  end

  def test_sets_review_comments_for_merged_pulls
    WebMock.disable_net_connect!
    pl = { id: 96, comments: 5 }
    repo = 42
    stub(repo, pl)
    what = 'pull-was-merged'
    fb = Factbase.new
    fact = fb.insert
    fact.what = what
    fact.issue = pl[:id]
    fact.repository = repo
    fact.where = 'github'
    load_it('add-review-comments', fb)
    facts = fb.query("(eq what \"#{what}\")").each.to_a
    assert_equal(1, facts.size)
    assert_equal(
      pl[:comments], facts.first.review_comments,
      "the 'pull-was-merged' branch of the judge's 'or' term is not picked up"
    )
  end

  def test_sets_zero_review_comments
    WebMock.disable_net_connect!
    pl = { id: 97, comments: 0 }
    repo = 42
    stub(repo, pl)
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = pl[:id]
    fact.repository = repo
    fact.where = 'github'
    load_it('add-review-comments', fb)
    f = fb.query("(eq issue #{pl[:id]})").each.first
    refute_nil(f['review_comments'], "a pull with no review comments must get 'review_comments' set to zero")
    assert_equal(0, f.review_comments)
  end

  def test_ignores_facts_from_other_platforms
    WebMock.disable_net_connect!
    pl = { id: 98, comments: 3 }
    repo = 42
    stub(repo, pl)
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pull-was-reviewed'
    fact.issue = pl[:id]
    fact.repository = repo
    fact.where = 'gitlab'
    load_it('add-review-comments', fb)
    f = fb.query("(eq issue #{pl[:id]})").each.first
    assert_nil(f['review_comments'], "the fact about ##{pl[:id]} is not from GitHub, the judge must not touch it")
  end

  def stub(repo, *pulls)
    pulls.each do |pl|
      stub_github(
        "https://api.github.com/repos/foo/foo/pulls/#{pl[:id]}",
        body: {
          default_branch: 'master',
          additions: 1,
          deletions: 1,
          comments: 1,
          review_comments: pl[:comments],
          commits: 2,
          changed_files: 3
        }
      )
    end
    stub_github(
      "https://api.github.com/repositories/#{repo}",
      status: repo == 90 ? 404 : 200,
      body: { id: 820_463_873, name: 'foo', full_name: 'foo/foo' }
    )
    stub_github(
      'https://api.github.com/rate_limit',
      body: {
        rate: { limit: 600, remaining: 590, reset: 1_728_464_472, used: 1, resource: 'core' }
      }
    )
  end

  def test_keeps_the_only_value_of_existing_review_comments
    fb = review_comments_of(44 => { review_comments: 1 })
    assert_equal([1], fb.query('(eq issue 44)').each.first['review_comments'], 'a second value was appended')
  end

  def test_skips_done_fact
    fb = review_comments_of(45 => { done: 1 })
    assert_nil(fb.query('(eq issue 45)').each.first['review_comments'], 'a done fact got review comments')
  end

  def test_skips_buried_fact
    fb = review_comments_of(46 => { tombstone: 'yes' })
    assert_nil(fb.query('(eq issue 46)').each.first['review_comments'], 'a buried fact got review comments')
  end

  def test_fills_plain_fact_next_to_closed_out_ones
    fb = review_comments_of(44 => { review_comments: 1 }, 45 => { done: 1 }, 46 => { tombstone: 'yes' }, 47 => {})
    assert_equal([8], fb.query('(eq issue 47)').each.first['review_comments'], 'the plain fact was not filled')
    assert_nil(fb.query('(eq issue 45)').each.first['review_comments'], 'the done fact was filled')
  end

  private

  def review_comments_of(facts)
    WebMock.disable_net_connect!
    stub(42, *facts.keys.map { |n| { id: n, comments: n - 39 } })
    fb = Factbase.new
    facts.each do |n, extra|
      f = fb.insert
      f.what = 'pull-was-reviewed'
      f.issue = n
      f.repository = 42
      f.where = 'github'
      extra.each { |k, v| f.public_send(:"#{k}=", v) }
    end
    load_it('add-review-comments', fb)
    fb
  end
end
