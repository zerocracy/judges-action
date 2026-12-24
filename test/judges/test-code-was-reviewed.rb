# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestCodeWasReviewed < Jp::Test
  using SmartFactbase

  class ReviewServer < Jp::FakeGithub
    private

    def answer(socket, method, path)
      case @routes["#{method} #{path}"]
      when :timeout then socket.read
      when :disconnect then socket.close
      when :reset then socket.setsockopt(Socket::SOL_SOCKET, Socket::SO_LINGER, [1, 0].pack('ii'))
      else super
      end
    end
  end

  class ShortRead < Faraday::Adapter::NetHttp
    def call(env)
      env.request.read_timeout = 0.2 if env.url.path == '/repos/foo/foo/pulls/91'
      super
    end
  end

  def setup
    super
    @routes = {
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000, limit: 1000 }
      }
    }
    @github = ReviewServer.new(@routes)
  end

  def run_judge(fb, *options, required: nil, loog: nil)
    @github.run { load_it('code-was-reviewed', fb, *options, loog:) }
    assert_empty(@github.requests - @routes.keys)
    assert_includes(@github.requests, required) if required
  end

  def test_find_absent_code_was_reviewed_facts
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/44'] = {
      id: 50, number: 44, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 12, deletions: 5
    }
    @routes['GET /repos/foo/foo/pulls/44/reviews?per_page=100'] = [
      { id: 49_111, user: { id: 422, login: 'user2' }, submitted_at: Time.parse('2025-09-02 10:39:20 UTC') }
    ]
    @routes['GET /repos/foo/foo/issues/44/comments?per_page=100'] = [
      { id: 48_119, user: { id: 421, login: 'user' } },
      { id: 48_120, user: { id: 422, login: 'user2' } }
    ]
    @routes['GET /repos/foo/foo/pulls/44/reviews/49111/comments?per_page=100'] = [
      { id: 47_120, user: { id: 422, login: 'user2' } },
      { id: 47_121, user: { id: 422, login: 'user2' } },
      { id: 47_122, user: { id: 422, login: 'user2' } }
    ]
    @routes['GET /user/421'] = { id: 421, login: 'user1' }
    @routes['GET /user/422'] = { id: 422, login: 'user2' }
    @routes['GET /repos/foo/foo/pulls/45'] = {
      id: 50, number: 45, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-02 17:05:30 UTC'), additions: 2, deletions: 8
    }
    @routes['GET /repos/foo/foo/pulls/45/reviews?per_page=100'] = []
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 40, where: 'github')
      .with(_id: 2, what: 'code-was-reviewed', repository: 42, issue: 40, where: 'github')
      .with(_id: 3, what: 'pull-was-closed', repository: 42, issue: 44, where: 'github')
      .with(_id: 4, what: 'pull-was-merged', repository: 42, issue: 45, where: 'github')
    run_judge(fb)
    assert_equal(5, fb.all.size)
    assert(
      fb.one?(
        what: 'code-was-reviewed', where: 'github', repository: 42, issue: 44, who: 422, hoc: 17, author: 421,
        when: Time.parse('2025-09-02 10:39:20 UTC'), comments: 2, review_comments: 3, seconds: 68_630,
        details:
          'The pull request foo/foo#44 with 17 HoC created by @user1 ' \
          'was reviewed by @user2 after 19h3m and 3 comments.'
      )
    )
  end

  def test_counts_only_the_comments_that_people_made
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/50'] = {
      id: 60, number: 50, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 12, deletions: 5
    }
    @routes['GET /repos/foo/foo/pulls/50/reviews?per_page=100'] = [
      { id: 49_211, user: { id: 422, login: 'user2' }, submitted_at: Time.parse('2025-09-02 10:39:20 UTC') }
    ]
    @routes['GET /repos/foo/foo/issues/50/comments?per_page=100'] = [
      { id: 48_219, user: { id: 421, login: 'user', type: 'User' } },
      { id: 48_220, user: { id: 900, login: 'github-actions', type: 'Bot' } },
      { id: 48_221, user: { id: 901, login: 'rultor', type: 'User' } }
    ]
    @routes['GET /repos/foo/foo/pulls/50/reviews/49211/comments?per_page=100'] = []
    @routes['GET /user/421'] = { id: 421, login: 'user1' }
    @routes['GET /user/422'] = { id: 422, login: 'user2' }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 50, where: 'github')
    run_judge(fb, Judges::Options.new({ 'repositories' => 'foo/foo', 'bots' => 'rultor' }))
    assert(fb.one?(what: 'code-was-reviewed', issue: 50, who: 422, comments: 1))
  end

  def test_counts_only_the_review_comments_that_people_made
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/51'] = {
      id: 61, number: 51, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 12, deletions: 5
    }
    @routes['GET /repos/foo/foo/pulls/51/reviews?per_page=100'] = [
      { id: 49_212, user: { id: 422, login: 'user2' }, submitted_at: Time.parse('2025-09-02 10:39:20 UTC') }
    ]
    @routes['GET /repos/foo/foo/issues/51/comments?per_page=100'] = []
    @routes['GET /repos/foo/foo/pulls/51/reviews/49212/comments?per_page=100'] = [
      { id: 58_219, user: { id: 422, login: 'user2', type: 'User' } },
      { id: 58_220, user: { id: 900, login: 'github-actions', type: 'Bot' } },
      { id: 58_221, user: { id: 901, login: 'rultor', type: 'User' } }
    ]
    @routes['GET /user/421'] = { id: 421, login: 'user1' }
    @routes['GET /user/422'] = { id: 422, login: 'user2' }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 51, where: 'github')
    run_judge(fb, Judges::Options.new({ 'repositories' => 'foo/foo', 'bots' => 'rultor' }))
    assert(fb.one?(what: 'code-was-reviewed', issue: 51, who: 422, review_comments: 1))
  end

  def test_fetches_issue_comments_once_for_multiple_reviews
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/60'] = {
      id: 60, number: 60, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 1, deletions: 1
    }
    @routes['GET /repos/foo/foo/pulls/60/reviews?per_page=100'] = [
      { id: 61_001, user: { id: 422, login: 'user2' }, submitted_at: Time.parse('2025-09-02 10:00:00 UTC') },
      { id: 61_002, user: { id: 423, login: 'user3' }, submitted_at: Time.parse('2025-09-02 11:00:00 UTC') }
    ]
    lookup = 'GET /repos/foo/foo/issues/60/comments?per_page=100'
    @routes[lookup] = []
    @routes['GET /repos/foo/foo/pulls/60/reviews/61001/comments?per_page=100'] = []
    @routes['GET /repos/foo/foo/pulls/60/reviews/61002/comments?per_page=100'] = []
    @routes['GET /user/421'] = { id: 421, login: 'user1' }
    @routes['GET /user/422'] = { id: 422, login: 'user2' }
    @routes['GET /user/423'] = { id: 423, login: 'user3' }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 60, where: 'github')
    run_judge(fb)
    assert_equal(1, @github.requests.count(lookup))
  end

  def test_reviews_count_excludes_self_reviews
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/70'] = {
      id: 70, number: 70, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 1, deletions: 1
    }
    @routes['GET /repos/foo/foo/pulls/70/reviews?per_page=100'] = [
      { id: 71_001, user: { id: 421, login: 'user' }, submitted_at: Time.parse('2025-09-02 09:00:00 UTC') },
      { id: 71_002, user: { id: 422, login: 'user2' }, submitted_at: Time.parse('2025-09-02 10:00:00 UTC') }
    ]
    @routes['GET /repos/foo/foo/issues/70/comments?per_page=100'] = []
    @routes['GET /repos/foo/foo/pulls/70/reviews/71002/comments?per_page=100'] = []
    @routes['GET /user/421'] = { id: 421, login: 'user1' }
    @routes['GET /user/422'] = { id: 422, login: 'user2' }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 70, where: 'github')
    run_judge(fb)
    assert(
      fb.one?(what: 'pull-was-closed', repository: 42, issue: 70, where: 'github', reviews: 1),
      'a self-review must not be counted in the reviews property'
    )
  end

  def test_marks_a_pull_without_reviews_as_checked
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/45'] = {
      id: 45, number: 45, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-02 17:05:30 UTC'), additions: 2, deletions: 8
    }
    @routes['GET /repos/foo/foo/pulls/45/reviews?per_page=100'] = []
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-merged', repository: 42, issue: 45, where: 'github')
    run_judge(fb)
    assert(
      fb.one?(what: 'pull-was-merged', repository: 42, issue: 45, where: 'github', reviews: 0),
      'a pull with no reviews cannot stay unmarked'
    )
  end

  def test_skips_a_pull_that_was_already_checked
    lookup = 'GET /repos/foo/foo/pulls/45/reviews?per_page=100'
    @routes[lookup] = []
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-merged', repository: 42, issue: 45, where: 'github', reviews: 0)
    run_judge(fb)
    refute_includes(@github.requests, lookup, 'a pull that was checked already cannot be fetched again')
  end

  def test_skips_a_pull_that_is_already_stale
    lookup = 'GET /repos/foo/foo/pulls/45/reviews?per_page=100'
    @routes[lookup] = []
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-merged', repository: 42, issue: 45, where: 'github', stale: 'repository')
    run_judge(fb)
    refute_includes(@github.requests, lookup, 'a pull already marked stale cannot be fetched again')
  end

  def test_rescues_not_found_on_pull_request_lookup
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    failed = 'GET /repos/foo/foo/pulls/77'
    @routes[failed] = [404, { message: 'Not Found', documentation_url: 'https://docs.github.com/...' }]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 77, where: 'github')
    run_judge(fb, required: failed)
    assert(
      fb.one?(what: 'pull-was-closed', repository: 42, issue: 77, stale: 'issue'),
      'expected the sibling pull-was-closed fact to be marked stale by Jp.issue_was_lost ' \
      'after the unrescued 404 on Fbe.octo.pull_request'
    )
  end

  def test_rescues_forbidden_on_pull_request_lookup
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    failed = 'GET /repos/foo/foo/pulls/88'
    @routes[failed] = [403, { message: 'Resource not accessible by integration' }]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 88, where: 'github')
    run_judge(fb, required: failed)
    refute(
      fb.one?(what: 'issue-was-lost', where: 'github', repository: 42, issue: 88),
      'forbidden error must not produce an issue-was-lost tombstone'
    )
    refute(
      fb.one?(what: 'pull-was-closed', repository: 42, issue: 88, stale: 'issue'),
      'forbidden error must leave the original fact untouched'
    )
  end

  def test_rescues_read_timeout_on_pull_request_lookup
    rackenv = ENV.fetch('RACK_ENV', nil)
    ENV['RACK_ENV'] = 'test'
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    failed = 'GET /repos/foo/foo/pulls/91'
    @routes[failed] = :timeout
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 91, where: 'github')
    loog = Loog::Buffer.new
    Faraday.stub(:default_adapter, ShortRead) do
      run_judge(fb, required: failed, loog:)
    end
    assert_match(/Transient error fetching pull #91 .*Faraday::TimeoutError/, loog.to_s)
    refute(
      fb.one?(what: 'pull-was-closed', repository: 42, issue: 91, stale: 'issue'),
      'a transient read timeout must leave the original fact untouched'
    )
  ensure
    rackenv.nil? ? ENV.delete('RACK_ENV') : ENV['RACK_ENV'] = rackenv
  end

  def test_rescues_closed_connection_on_reviews_lookup
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/92'] = {
      id: 92, number: 92, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 1, deletions: 2
    }
    failed = 'GET /repos/foo/foo/pulls/92/reviews?per_page=100'
    @routes[failed] = :disconnect
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 92, where: 'github')
    loog = Loog::Buffer.new
    run_judge(fb, required: failed, loog:)
    assert_match(/Transient error fetching reviews for pull #92 .*Faraday::ConnectionFailed/, loog.to_s)
    refute(
      fb.one?(what: 'pull-was-closed', repository: 42, issue: 92, stale: 'issue'),
      'a transient socket error must leave the original fact untouched'
    )
  end

  def test_rescues_connection_reset_on_issue_comments_lookup
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/93'] = {
      id: 93, number: 93, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 1, deletions: 2
    }
    @routes['GET /repos/foo/foo/pulls/93/reviews?per_page=100'] = [
      { id: 49_222, user: { id: 422, login: 'user2' }, submitted_at: Time.parse('2025-09-02 10:39:20 UTC') }
    ]
    failed = 'GET /repos/foo/foo/issues/93/comments?per_page=100'
    @routes[failed] = :reset
    @routes['GET /repos/foo/foo/pulls/93/reviews/49222/comments?per_page=100'] = []
    @routes['GET /user/421'] = { id: 421, login: 'user1' }
    @routes['GET /user/422'] = { id: 422, login: 'user2' }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 93, where: 'github')
    loog = Loog::Buffer.new
    run_judge(fb, required: failed, loog:)
    assert_match(%r{Transient error fetching issue comments for foo/foo#93 .*Faraday::ConnectionFailed}, loog.to_s)
    n = fb.query('(eq what "code-was-reviewed")').each.first
    refute_nil(n, 'a code-was-reviewed fact must still exist for the reviewer')
    refute_includes(n.all_properties, 'comments', 'a transient connection reset cannot invent a zero comment count')
  end

  def test_rescues_deprecated_on_reviews_lookup
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/99'] = {
      id: 99, number: 99, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 1, deletions: 2
    }
    failed = 'GET /repos/foo/foo/pulls/99/reviews?per_page=100'
    @routes[failed] = [410, { message: 'Gone' }]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 99, where: 'github')
    run_judge(fb, required: failed)
    assert(
      fb.one?(what: 'pull-was-closed', repository: 42, issue: 99, stale: 'issue'),
      'deprecated reviews lookup must mark the sibling pull fact stale through Jp.issue_was_lost'
    )
  end

  def test_rescues_forbidden_on_reviews_lookup
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/99'] = {
      id: 99, number: 99, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 1, deletions: 2
    }
    failed = 'GET /repos/foo/foo/pulls/99/reviews?per_page=100'
    @routes[failed] = [403, { message: 'Resource not accessible by integration' }]
    @routes['GET /repos/foo/foo/pulls/100'] = {
      id: 100, number: 100, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 3, deletions: 4
    }
    @routes['GET /repos/foo/foo/pulls/100/reviews?per_page=100'] = [
      { id: 50_100, user: { id: 422, login: 'user2' }, submitted_at: Time.parse('2025-09-02 10:39:20 UTC') }
    ]
    @routes['GET /repos/foo/foo/issues/100/comments?per_page=100'] = []
    @routes['GET /repos/foo/foo/pulls/100/reviews/50100/comments?per_page=100'] = []
    @routes['GET /user/421'] = { id: 421, login: 'user1' }
    @routes['GET /user/422'] = { id: 422, login: 'user2' }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 99, where: 'github')
      .with(_id: 2, what: 'pull-was-closed', repository: 42, issue: 100, where: 'github')
    run_judge(fb, required: failed)
    refute(
      fb.one?(what: 'pull-was-closed', repository: 42, issue: 99, stale: 'issue'),
      'forbidden reviews lookup must leave the original pull fact untouched'
    )
    assert(
      fb.one?(what: 'code-was-reviewed', repository: 42, issue: 100, who: 422, hoc: 7, author: 421),
      'forbidden reviews lookup must not abort later candidates in the same judge batch'
    )
  end

  def test_rescues_not_found_on_repo_name_lookup
    failed = 'GET /repositories/42'
    @routes[failed] = [404, { message: 'Not Found' }]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 44, where: 'github')
    run_judge(fb, required: failed)
    assert(
      fb.one?(what: 'pull-was-closed', repository: 42, stale: 'repository'),
      'The fact of a vanished repository must be marked stale instead of aborting the judge'
    )
  end

  def test_rescues_server_error_on_repo_name_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', status: 500, body: { message: 'Internal Server Error' })
    stub_github('https://api.github.com/repositories/43', body: { id: 43, full_name: 'foo/bar' })
    stub_github(
      'https://api.github.com/repos/foo/bar/pulls/55',
      body: {
        id: 60, number: 55, user: { id: 421, login: 'user' },
        created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 1, deletions: 2
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/bar/pulls/55/reviews?per_page=100',
      body: [
        { id: 49_111, user: { id: 422, login: 'user2' }, submitted_at: Time.parse('2025-09-02 10:39:20 UTC') }
      ]
    )
    stub_github('https://api.github.com/repos/foo/bar/issues/55/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/bar/pulls/55/reviews/49111/comments?per_page=100', body: [])
    stub_github('https://api.github.com/user/421', body: { id: 421, login: 'user' })
    stub_github('https://api.github.com/user/422', body: { id: 422, login: 'user2' })
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 44, where: 'github')
      .with(_id: 2, what: 'pull-was-closed', repository: 43, issue: 55, where: 'github')
    load_it('code-was-reviewed', fb)
    refute(
      fb.one?(what: 'pull-was-closed', repository: 42, issue: 44, stale: 'repository'),
      'a transient server error on the repository lookup must not mark the fact stale'
    )
    assert(
      fb.one?(what: 'code-was-reviewed', repository: 43, issue: 55, who: 422, author: 421),
      'a transient server error on one repository lookup must not abort later candidates in the same batch'
    )
  end

  def test_rescues_unauthorized_on_repo_name_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repositories/42', status: 401, body: { message: 'Bad credentials' })
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 44, where: 'github')
    load_it('code-was-reviewed', fb)
    refute(
      fb.one?(what: 'pull-was-closed', repository: 42, issue: 44, stale: 'repository'),
      'an unauthorized error on the repository lookup must not mark the fact stale'
    )
  end

  def test_does_not_record_a_review_from_a_deleted_account
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/70'] = {
      id: 70, number: 70, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 1, deletions: 1
    }
    @routes['GET /repos/foo/foo/pulls/70/reviews?per_page=100'] = [
      { id: 71_001, user: nil, submitted_at: Time.parse('2025-09-02 10:00:00 UTC') }
    ]
    @routes['GET /user/421'] = { id: 421, login: 'user1' }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 70, where: 'github')
    run_judge(fb)
    refute(
      fb.one?(what: 'code-was-reviewed', repository: 42, issue: 70),
      'a review submitted by a deleted account has no id to attribute it to and must not be recorded'
    )
  end

  def test_leaves_comments_unset_when_issue_comments_forbidden
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/44'] = {
      id: 50, number: 44, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 12, deletions: 5
    }
    @routes['GET /repos/foo/foo/pulls/44/reviews?per_page=100'] = [
      { id: 49_111, user: { id: 422, login: 'user2' }, submitted_at: Time.parse('2025-09-02 10:39:20 UTC') }
    ]
    failed = 'GET /repos/foo/foo/issues/44/comments?per_page=100'
    @routes[failed] = [403, { message: 'Resource not accessible by integration' }]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 44, where: 'github')
    run_judge(fb, required: failed)
    n = fb.query('(eq what "code-was-reviewed")').each.first
    refute_nil(n, 'a code-was-reviewed fact must still exist for the reviewer')
    refute_includes(
      n.all_properties, 'comments',
      'a forbidden issue-comments fetch cannot invent a zero comment count'
    )
  end

  def test_leaves_review_comments_unset_when_review_comments_forbidden
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/44'] = {
      id: 50, number: 44, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 12, deletions: 5
    }
    @routes['GET /repos/foo/foo/pulls/44/reviews?per_page=100'] = [
      { id: 49_111, user: { id: 422, login: 'user2' }, submitted_at: Time.parse('2025-09-02 10:39:20 UTC') }
    ]
    @routes['GET /repos/foo/foo/issues/44/comments?per_page=100'] = []
    failed = 'GET /repos/foo/foo/pulls/44/reviews/49111/comments?per_page=100'
    @routes[failed] = [403, { message: 'Resource not accessible by integration' }]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 44, where: 'github')
    run_judge(fb, required: failed)
    n = fb.query('(eq what "code-was-reviewed")').each.first
    refute_nil(n, 'a code-was-reviewed fact must still exist for the reviewer')
    refute_includes(
      n.all_properties, 'review_comments',
      'a forbidden review-comments fetch cannot invent a zero comment count'
    )
  end

  def test_dont_crash_when_pull_has_no_hoc
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/44'] = {
      id: 50, number: 44, user: { id: 421, login: 'user' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC')
    }
    @routes['GET /repos/foo/foo/pulls/44/reviews?per_page=100'] = [
      { id: 49_111, user: { id: 422, login: 'user2' }, submitted_at: Time.parse('2025-09-02 10:39:20 UTC') }
    ]
    @routes['GET /repos/foo/foo/issues/44/comments?per_page=100'] = []
    @routes['GET /repos/foo/foo/pulls/44/reviews/49111/comments?per_page=100'] = []
    @routes['GET /user/421'] = { id: 421, login: 'user' }
    @routes['GET /user/422'] = { id: 422, login: 'user2' }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 44, where: 'github')
    run_judge(fb)
    assert_equal(
      0, fb.pick(what: 'code-was-reviewed', issue: 44).hoc,
      'A pull request that reports no additions and no deletions cannot abort the judge'
    )
  end

  def test_records_review_when_reviewer_account_is_deleted
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/44'] = {
      id: 44, number: 44, user: { id: 421, login: 'user1' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 2, deletions: 1
    }
    @routes['GET /repos/foo/foo/pulls/44/reviews?per_page=100'] = [
      { id: 49_222, user: { id: 422, login: 'user2' }, submitted_at: Time.parse('2025-09-02 10:39:20 UTC') }
    ]
    @routes['GET /repos/foo/foo/issues/44/comments?per_page=100'] = []
    @routes['GET /repos/foo/foo/pulls/44/reviews/49222/comments?per_page=100'] = []
    @routes['GET /user/421'] = { id: 421, login: 'user1' }
    failed = 'GET /user/422'
    @routes[failed] = 404
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-merged', repository: 42, issue: 44, where: 'github')
    run_judge(fb, required: failed)
    f = fb.pick(what: 'code-was-reviewed', issue: 44)
    refute_nil(f, 'the review fact should be created even if reviewer account is gone')
    assert_equal(422, f.who)
    assert_includes(f.details, 'was reviewed by user #422')
  end

  def test_records_review_when_author_account_is_deleted
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/45'] = {
      id: 45, number: 45, user: { id: 431, login: 'author1' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 4, deletions: 2
    }
    @routes['GET /repos/foo/foo/pulls/45/reviews?per_page=100'] = [
      { id: 49_333, user: { id: 432, login: 'rev1' }, submitted_at: Time.parse('2025-09-02 10:39:20 UTC') }
    ]
    @routes['GET /repos/foo/foo/issues/45/comments?per_page=100'] = []
    @routes['GET /repos/foo/foo/pulls/45/reviews/49333/comments?per_page=100'] = []
    failed = 'GET /user/431'
    @routes[failed] = 404
    @routes['GET /user/432'] = { id: 432, login: 'rev1' }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-merged', repository: 42, issue: 45, where: 'github')
    run_judge(fb, required: failed)
    f = fb.pick(what: 'code-was-reviewed', issue: 45)
    refute_nil(f, 'the review fact should be created even if author account is gone')
    assert_equal(431, f.author)
    assert_includes(f.details, 'created by user #431')
  end

  def test_skips_author_review_after_earlier_reviewer_fact
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/46'] = {
      id: 46, number: 46, user: { id: 441, login: 'author1' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 4, deletions: 2
    }
    @routes['GET /repos/foo/foo/pulls/46/reviews?per_page=100'] = [
      { id: 49_441, user: { id: 442, login: 'rev1' }, submitted_at: Time.parse('2025-09-02 10:39:20 UTC') },
      { id: 49_442, user: { id: 441, login: 'author1' }, submitted_at: Time.parse('2025-09-02 11:00:00 UTC') }
    ]
    @routes['GET /repos/foo/foo/issues/46/comments?per_page=100'] = []
    @routes['GET /repos/foo/foo/pulls/46/reviews/49441/comments?per_page=100'] = []
    @routes['GET /repos/foo/foo/pulls/46/reviews/49442/comments?per_page=100'] = []
    @routes['GET /user/441'] = { id: 441, login: 'author1' }
    @routes['GET /user/442'] = { id: 442, login: 'rev1' }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-merged', repository: 42, issue: 46, where: 'github')
    run_judge(fb)
    facts = fb.query('(and (eq what "code-was-reviewed") (eq issue 46))').each.to_a
    assert_equal(1, facts.size, 'author self-review after another review must be skipped')
    assert_equal(442, facts.first.who)
  end

  def test_skips_pending_reviews_with_nil_submitted_at
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/47'] = {
      id: 47, number: 47, user: { id: 451, login: 'author1' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 4, deletions: 2
    }
    @routes['GET /repos/foo/foo/pulls/47/reviews?per_page=100'] = [
      { id: 49_551, user: { id: 452, login: 'rev1' }, submitted_at: Time.parse('2025-09-02 10:39:20 UTC') },
      { id: 49_552, user: { id: 453, login: 'rev2' }, state: 'PENDING', submitted_at: nil }
    ]
    @routes['GET /repos/foo/foo/issues/47/comments?per_page=100'] = []
    @routes['GET /repos/foo/foo/pulls/47/reviews/49551/comments?per_page=100'] = []
    @routes['GET /user/451'] = { id: 451, login: 'author1' }
    @routes['GET /user/452'] = { id: 452, login: 'rev1' }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-merged', repository: 42, issue: 47, where: 'github')
    run_judge(fb)
    facts = fb.query('(and (eq what "code-was-reviewed") (eq issue 47))').each.to_a
    assert_equal(1, facts.size, 'pending review without submitted_at must be skipped')
    assert_equal(452, facts.first.who)
    assert_equal(1, fb.pick(what: 'pull-was-merged', issue: 47).reviews)
  end

  def test_counts_zero_reviews_when_only_pending_reviews_exist
    @routes['GET /repositories/42'] = { id: 42, full_name: 'foo/foo' }
    @routes['GET /repos/foo/foo/pulls/48'] = {
      id: 48, number: 48, user: { id: 461, login: 'author1' },
      created_at: Time.parse('2025-09-01 15:35:30 UTC'), additions: 4, deletions: 2
    }
    @routes['GET /repos/foo/foo/pulls/48/reviews?per_page=100'] = [
      { id: 49_661, user: { id: 462, login: 'rev1' }, state: 'PENDING', submitted_at: nil },
      { id: 49_662, user: { id: 463, login: 'rev2' }, state: 'PENDING', submitted_at: '  ' }
    ]
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-merged', repository: 42, issue: 48, where: 'github')
    run_judge(fb)
    facts = fb.query('(and (eq what "code-was-reviewed") (eq issue 48))').each.to_a
    assert_empty(facts, 'only-pending reviews must not create code-was-reviewed facts')
    assert_equal(0, fb.pick(what: 'pull-was-merged', issue: 48).reviews)
  end
end
