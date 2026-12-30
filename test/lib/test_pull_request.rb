# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require_relative '../../lib/pull_request'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPullRequest < Jp::Test
  def setup
    super
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    @routes = {
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } },
        rate: { remaining: 1000, limit: 1000 }
      }
    }
  end

  def with_github(required = nil)
    server = Jp::FakeGithub.new(@routes)
    server.run { yield(server) }
    assert_empty(server.requests - @routes.keys)
    assert_includes(server.requests, required) if required
  end

  def test_fetch_workflows_counts_each_workflow_once
    pr = { head: { sha: 'many-jobs' }, base: { repo: { full_name: 'foo/foo' } } }
    @routes['GET /repos/foo/foo/commits/many-jobs/check-runs?per_page=100'] = {
      check_runs: (1..6).map do |id|
        { id: id, app: { slug: 'github-actions' } }
      end
    }
    (1..6).each do |id|
      @routes["GET /repos/foo/foo/actions/jobs/#{id}"] = { run_id: (id - 1) / 2 }
    end
    %w[success success failure].each_with_index do |conclusion, id|
      @routes["GET /repos/foo/foo/actions/runs/#{id}"] = { event: 'pull_request', conclusion: conclusion }
    end
    with_github do |server|
      2.times do
        assert_equal({ succeeded_builds: 2, failed_builds: 1 }, Jp.fetch_workflows(pr))
      end
      3.times do |id|
        assert_equal(2, server.requests.count("GET /repos/foo/foo/actions/runs/#{id}"))
      end
    end
  end

  def test_fetch_workflows_retries_missing_workflow_for_another_job
    pr = { head: { sha: 'retry-job' }, base: { repo: { full_name: 'foo/foo' } } }
    @routes['GET /repos/foo/foo/commits/retry-job/check-runs?per_page=100'] = {
      check_runs: [1, 2].map do |id|
        { id: id, app: { slug: 'github-actions' } }
      end
    }
    [1, 2].each do |id|
      @routes["GET /repos/foo/foo/actions/jobs/#{id}"] = { run_id: 9001 }
    end
    run = 'GET /repos/foo/foo/actions/runs/9001'
    @routes[run] = { event: 'pull_request', conclusion: 'success' }
    missing = true
    @routes.define_singleton_method(:fetch) do |path, fallback|
      if path == run && missing
        missing = false
        404
      else
        super(path, fallback)
      end
    end
    with_github do |server|
      assert_equal({ succeeded_builds: 1, failed_builds: 0 }, Jp.fetch_workflows(pr))
      assert_equal(2, server.requests.count(run))
    end
  end

  def test_fetch_workflows_skips_nil_app_check_runs
    pr = { number: 44, head: { sha: 'aa123' }, base: { repo: { full_name: 'foo/foo' } } }
    @routes['GET /repos/foo/foo/commits/aa123/check-runs?per_page=100'] = {
      check_runs: [
        { id: 1, app: nil },
        { id: 2, app: { slug: 'some-other-app' } }
      ]
    }
    with_github do
      result = Jp.fetch_workflows(pr)
      assert_equal({ succeeded_builds: 0, failed_builds: 0 }, result)
    end
  end

  def test_fetch_workflows_counts_github_actions_runs
    pr = { number: 55, head: { sha: 'bb456' }, base: { repo: { full_name: 'foo/foo' } } }
    @routes['GET /repos/foo/foo/commits/bb456/check-runs?per_page=100'] = {
      check_runs: [
        { id: 1, app: nil },
        { id: 2, app: { slug: 'github-actions' } }
      ]
    }
    @routes['GET /repos/foo/foo/actions/jobs/2'] = { id: 2, run_id: 9001 }
    @routes['GET /repos/foo/foo/actions/runs/9001'] = { id: 9001, event: 'pull_request', conclusion: 'success' }
    with_github do
      result = Jp.fetch_workflows(pr)
      assert_equal({ succeeded_builds: 1, failed_builds: 0 }, result)
    end
  end

  def test_counts_reactions_when_reaction_user_is_nil
    @routes['GET /repos/foo/foo/issues/comments/101/reactions'] = [
      { user: nil, content: '+1' },
      { user: { id: 42 }, content: '+1' }
    ]
    with_github do
      count = Jp.count_appreciated_comments(
        { base: { repo: { full_name: 'foo/foo' } } },
        [{ id: 101, user: { id: 7 } }],
        []
      )
      assert_equal(2, count)
    end
  end

  def test_counts_reactions_when_comment_user_is_nil
    @routes['GET /repos/foo/foo/pulls/comments/202/reactions'] = [
      { user: { id: 42 }, content: '+1' },
      { user: nil, content: '+1' }
    ]
    with_github do
      pr = { base: { repo: { full_name: 'foo/foo' } } }
      count = Jp.count_appreciated_comments(pr, [], [{ id: 202, user: nil }])
      assert_equal(1, count)
    end
  end

  def test_fetch_workflows_empty_on_not_found_runs
    pr = { number: 44, head: { sha: 'aa123' }, base: { repo: { full_name: 'foo/foo' } } }
    failed = 'GET /repos/foo/foo/commits/aa123/check-runs?per_page=100'
    @routes[failed] = 404
    with_github(failed) do
      result = Jp.fetch_workflows(pr)
      assert_equal({ succeeded_builds: 0, failed_builds: 0 }, result)
    end
  end

  def test_fetch_workflows_raises_on_forbidden_runs
    pr = { number: 44, head: { sha: 'aa123' }, base: { repo: { full_name: 'foo/foo' } } }
    failed = 'GET /repos/foo/foo/commits/aa123/check-runs?per_page=100'
    @routes[failed] = [403, { message: 'Forbidden' }]
    with_github(failed) do
      assert_raises(Octokit::Forbidden, 'refused check runs are counted as zero builds') { Jp.fetch_workflows(pr) }
    end
  end

  def test_fetch_workflows_skips_not_found_run_job
    pr = { number: 55, head: { sha: 'bb456' }, base: { repo: { full_name: 'foo/foo' } } }
    @routes['GET /repos/foo/foo/commits/bb456/check-runs?per_page=100'] = {
      check_runs: [
        { id: 1, app: { slug: 'github-actions' } },
        { id: 2, app: { slug: 'github-actions' } }
      ]
    }
    failed = 'GET /repos/foo/foo/actions/jobs/1'
    @routes[failed] = 404
    @routes['GET /repos/foo/foo/actions/jobs/2'] = { id: 2, run_id: 9002 }
    @routes['GET /repos/foo/foo/actions/runs/9002'] = { id: 9002, event: 'pull_request', conclusion: 'success' }
    with_github(failed) do
      result = Jp.fetch_workflows(pr)
      assert_equal({ succeeded_builds: 1, failed_builds: 0 }, result)
    end
  end

  def test_fetch_workflows_skips_forbidden_run_job
    pr = { number: 55, head: { sha: 'bb456' }, base: { repo: { full_name: 'foo/foo' } } }
    @routes['GET /repos/foo/foo/commits/bb456/check-runs?per_page=100'] = {
      check_runs: [
        { id: 1, app: { slug: 'github-actions' } },
        { id: 2, app: { slug: 'github-actions' } }
      ]
    }
    failed = 'GET /repos/foo/foo/actions/jobs/1'
    @routes[failed] = [403, { message: 'Forbidden' }]
    @routes['GET /repos/foo/foo/actions/jobs/2'] = { id: 2, run_id: 9002 }
    @routes['GET /repos/foo/foo/actions/runs/9002'] = { id: 9002, event: 'pull_request', conclusion: 'success' }
    with_github(failed) do
      result = Jp.fetch_workflows(pr)
      assert_equal({ succeeded_builds: 1, failed_builds: 0 }, result)
    end
  end

  def test_fetch_workflows_skips_not_found_run
    pr = { number: 55, head: { sha: 'bb456' }, base: { repo: { full_name: 'foo/foo' } } }
    @routes['GET /repos/foo/foo/commits/bb456/check-runs?per_page=100'] = {
      check_runs: [
        { id: 1, app: { slug: 'github-actions' } },
        { id: 2, app: { slug: 'github-actions' } }
      ]
    }
    @routes['GET /repos/foo/foo/actions/jobs/1'] = { id: 1, run_id: 9001 }
    @routes['GET /repos/foo/foo/actions/jobs/2'] = { id: 2, run_id: 9002 }
    failed = 'GET /repos/foo/foo/actions/runs/9001'
    @routes[failed] = 404
    @routes['GET /repos/foo/foo/actions/runs/9002'] = { id: 9002, event: 'pull_request', conclusion: 'success' }
    with_github(failed) do
      result = Jp.fetch_workflows(pr)
      assert_equal({ succeeded_builds: 1, failed_builds: 0 }, result)
    end
  end

  def test_fetch_workflows_skips_forbidden_run
    pr = { number: 55, head: { sha: 'cc456' }, base: { repo: { full_name: 'foo/foo' } } }
    @routes['GET /repos/foo/foo/commits/cc456/check-runs?per_page=100'] = {
      check_runs: [
        { id: 3, app: { slug: 'github-actions' } },
        { id: 4, app: { slug: 'github-actions' } }
      ]
    }
    @routes['GET /repos/foo/foo/actions/jobs/3'] = { id: 3, run_id: 9003 }
    @routes['GET /repos/foo/foo/actions/jobs/4'] = { id: 4, run_id: 9004 }
    failed = 'GET /repos/foo/foo/actions/runs/9003'
    @routes[failed] = [403, { message: 'Forbidden' }]
    @routes['GET /repos/foo/foo/actions/runs/9004'] = { id: 9004, event: 'pull_request', conclusion: 'failure' }
    with_github(failed) do
      result = Jp.fetch_workflows(pr)
      assert_equal({ succeeded_builds: 0, failed_builds: 1 }, result)
    end
  end

  def test_counts_appreciated_skips_issue_not_found
    failed = 'GET /repos/foo/foo/issues/comments/301/reactions'
    @routes[failed] = 404
    @routes['GET /repos/foo/foo/issues/comments/302/reactions'] = [{ user: { id: 99 }, content: '+1' }]
    with_github(failed) do
      pr = { base: { repo: { full_name: 'foo/foo' } } }
      count = Jp.count_appreciated_comments(pr, [{ id: 301, user: { id: 1 } }, { id: 302, user: { id: 1 } }], [])
      assert_equal(1, count)
    end
  end

  def test_counts_appreciated_skips_issue_forbidden
    failed = 'GET /repos/foo/foo/issues/comments/401/reactions'
    @routes[failed] = 403
    with_github(failed) do
      pr = { base: { repo: { full_name: 'foo/foo' } } }
      count = Jp.count_appreciated_comments(pr, [{ id: 401, user: { id: 1 } }], [])
      assert_equal(0, count)
    end
  end

  def test_counts_appreciated_skips_code_not_found
    failed = 'GET /repos/foo/foo/pulls/comments/501/reactions'
    @routes[failed] = 404
    @routes['GET /repos/foo/foo/pulls/comments/502/reactions'] = [{ user: { id: 88 }, content: '+1' }]
    with_github(failed) do
      pr = { base: { repo: { full_name: 'foo/foo' } } }
      count = Jp.count_appreciated_comments(pr, [], [{ id: 501, user: { id: 1 } }, { id: 502, user: { id: 1 } }])
      assert_equal(1, count)
    end
  end

  def test_counts_appreciated_skips_code_forbidden
    failed = 'GET /repos/foo/foo/pulls/comments/601/reactions'
    @routes[failed] = 403
    with_github(failed) do
      pr = { base: { repo: { full_name: 'foo/foo' } } }
      count = Jp.count_appreciated_comments(pr, [], [{ id: 601, user: { id: 1 } }])
      assert_equal(0, count)
    end
  end

  def test_counts_appreciated_skips_issue_deprecated
    WebMock.disable_net_connect!
    rate_limit_up
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    stub_request(:get, 'https://api.github.com/repos/foo/foo/issues/comments/701/reactions')
      .to_return(status: 410, headers: { 'Content-Type': 'application/json' }, body: '{}')
    pr = { base: { repo: { full_name: 'foo/foo' } } }
    count = Jp.count_appreciated_comments(pr, [{ id: 701, user: { id: 1 } }], [])
    assert_equal(0, count)
    assert_requested(:get, 'https://api.github.com/repos/foo/foo/issues/comments/701/reactions')
  end

  def test_counts_appreciated_skips_code_deprecated
    WebMock.disable_net_connect!
    rate_limit_up
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    stub_request(:get, 'https://api.github.com/repos/foo/foo/pulls/comments/702/reactions')
      .to_return(status: 410, headers: { 'Content-Type': 'application/json' }, body: '{}')
    pr = { base: { repo: { full_name: 'foo/foo' } } }
    count = Jp.count_appreciated_comments(pr, [], [{ id: 702, user: { id: 1 } }])
    assert_equal(0, count)
    assert_requested(:get, 'https://api.github.com/repos/foo/foo/pulls/comments/702/reactions')
  end

  def test_counts_only_the_comments_that_people_made
    $options = Judges::Options.new({ 'bots' => 'rultor' })
    @routes['GET /repos/foo/foo/pulls/7/comments?per_page=100'] = [
      { id: 20, user: { id: 5, login: 'jeff', type: 'User' } },
      { id: 21, user: { id: 9, login: 'github-actions', type: 'Bot' } }
    ]
    @routes['GET /repos/foo/foo/issues/7/comments?per_page=100'] = [
      { id: 22, user: { id: 6, login: 'walter', type: 'User' } },
      { id: 23, user: { id: 7, login: '0crat', type: 'Bot' } },
      { id: 24, user: { id: 8, login: 'rultor', type: 'User' } }
    ]
    [20, 22, 24].each { |i| @routes["GET /repos/foo/foo/issues/comments/#{i}/reactions"] = [] }
    @routes['GET /repos/foo/foo/pulls/comments/20/reactions'] = []
    with_github do
      Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
        pr = { number: 7, comments: 3, review_comments: 2, user: { id: 5 }, base: { repo: { full_name: 'foo/foo' } } }
        info = Jp.comments_info(pr)
        assert_equal(2, info[:comments], 'bots and the named bot must not be counted')
        assert_equal(1, info[:comments_to_code])
        assert_equal(1, info[:comments_by_author])
        assert_equal(1, info[:comments_by_reviewers])
      end
    end
  end

  def test_only_attributes_comments_when_the_pull_author_is_known
    @routes['GET /repos/foo/foo/pulls/8/comments?per_page=100'] = [{ id: 30, user: nil }]
    @routes['GET /repos/foo/foo/issues/8/comments?per_page=100'] = [{ id: 31, user: { id: 5 } }]
    @routes['GET /repos/foo/foo/pulls/comments/30/reactions'] = []
    @routes['GET /repos/foo/foo/issues/comments/31/reactions'] = []
    with_github do
      Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
        missing = Jp.comments_info({ number: 8, user: nil }, repo: 'foo/foo')
        counts = missing.values_at(:comments, :comments_to_code, :comments_by_author, :comments_by_reviewers)
        assert_equal([2, 1, 0, 0], counts)
        known = Jp.comments_info({ number: 8, user: { id: 5 } }, repo: 'foo/foo')
        assert_equal([1, 1], known.values_at(:comments_by_author, :comments_by_reviewers))
      end
    end
  end

  def test_counts_every_comment_when_no_bot_wrote_one
    @routes['GET /repos/foo/foo/pulls/8/comments?per_page=100'] =
      [{ id: 30, user: { id: 5, login: 'jeff', type: 'User' } }]
    @routes['GET /repos/foo/foo/issues/8/comments?per_page=100'] =
      [{ id: 31, user: { id: 6, login: 'walter', type: 'User' } }]
    @routes['GET /repos/foo/foo/issues/comments/31/reactions'] = []
    @routes['GET /repos/foo/foo/pulls/comments/30/reactions'] = []
    with_github do
      Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
        pr = { number: 8, user: { id: 5 }, base: { repo: { full_name: 'foo/foo' } } }
        info = Jp.comments_info(pr)
        assert_equal(2, info[:comments])
      end
    end
  end

  def test_skips_pr_comments_on_not_found
    failed = 'GET /repos/foo/foo/pulls/1/comments?per_page=100'
    @routes[failed] = [404, { message: 'Not Found' }]
    @routes['GET /repos/foo/foo/issues/1/comments?per_page=100'] = [{ id: 10, user: { id: 5 } }]
    @routes['GET /repos/foo/foo/issues/comments/10/reactions'] = []
    with_github(failed) do
      Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
        pr = { number: 1, comments: 2, review_comments: 1, user: { id: 5 }, base: { repo: { full_name: 'foo/foo' } } }
        info = Jp.comments_info(pr)
        refute_nil(info)
        assert_equal(0, info[:comments_to_code])
      end
    end
  end

  def test_skips_pr_comments_on_deprecated
    WebMock.disable_net_connect!
    rate_limit_up
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/90/comments?per_page=100',
      status: 410, body: { message: 'Gone' }
    )
    stub_github('https://api.github.com/repos/foo/foo/issues/90/comments?per_page=100', body: [])
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      pr = { number: 90, user: { id: 5 }, base: { repo: { full_name: 'foo/foo' } } }
      info = Jp.comments_info(pr)
      assert_equal(0, info[:comments_to_code])
      assert_requested(:get, 'https://api.github.com/repos/foo/foo/pulls/90/comments?per_page=100')
    end
  end

  def test_skips_issue_comments_on_deprecated
    WebMock.disable_net_connect!
    rate_limit_up
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    stub_github('https://api.github.com/repos/foo/foo/pulls/91/comments?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/91/comments?per_page=100',
      status: 410, body: { message: 'Gone' }
    )
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      pr = { number: 91, user: { id: 5 }, base: { repo: { full_name: 'foo/foo' } } }
      info = Jp.comments_info(pr)
      assert_equal(0, info[:comments])
      assert_equal(0, info[:comments_by_author])
      assert_equal(0, info[:comments_by_reviewers])
      assert_requested(:get, 'https://api.github.com/repos/foo/foo/issues/91/comments?per_page=100')
    end
  end

  def test_skips_issue_comments_on_not_found
    WebMock.disable_net_connect!
    rate_limit_up
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    stub_github('https://api.github.com/repos/foo/foo/pulls/92/comments?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/issues/92/comments?per_page=100',
      status: 404, body: { message: 'Not Found' }
    )
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      pr = { number: 92, user: { id: 5 }, base: { repo: { full_name: 'foo/foo' } } }
      info = Jp.comments_info(pr)
      assert_equal(0, info[:comments])
      assert_equal(0, info[:comments_by_author])
      assert_equal(0, info[:comments_by_reviewers])
      assert_requested(:get, 'https://api.github.com/repos/foo/foo/issues/92/comments?per_page=100')
    end
  end

  def test_raises_on_forbidden_issue_comments
    @routes['GET /repos/foo/foo/pulls/2/comments?per_page=100'] = []
    failed = 'GET /repos/foo/foo/issues/2/comments?per_page=100'
    @routes[failed] = [403, { message: 'Forbidden' }]
    with_github(failed) do
      Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
        pr = { number: 2, user: { id: 5 }, base: { repo: { full_name: 'foo/foo' } } }
        assert_raises(Octokit::Forbidden, 'refused issue comments are counted as zero') { Jp.comments_info(pr) }
      end
    end
  end

  def test_raises_on_forbidden_code_comments
    failed = 'GET /repos/foo/foo/pulls/3/comments?per_page=100'
    @routes[failed] = [403, { message: 'Forbidden' }]
    @routes['GET /repos/foo/foo/issues/3/comments?per_page=100'] = []
    with_github(failed) do
      Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
        pr = { number: 3, comments: 0, user: { id: 5 }, base: { repo: { full_name: 'foo/foo' } } }
        assert_raises(Octokit::Forbidden, 'refused code comments are counted as zero') { Jp.comments_info(pr) }
      end
    end
  end

  def test_suggests_ignores_examples_inside_code_fences
    [
      "````markdown\n```suggestion\nexample\n```\n````",
      "~~~markdown\n```suggestion\nexample\n```\n~~~",
      "````markdown\n```\n```suggestion\nexample\n````"
    ].each do |body|
      refute(Jp.suggests?(body), body)
    end
  end

  def test_suggests_requires_a_complete_fence_language
    refute(Jp.suggests?("```suggestion-example\nreplacement\n```"))
    refute(Jp.suggests?("```suggestion.js\nreplacement\n```"))
    refute(Jp.suggests?("```suggestion:example\nreplacement\n```"))
    assert(Jp.suggests?("```suggestion:-1+2\nreplacement\n```"))
    assert(Jp.suggests?("```suggestion\nreplacement\n```"))
  end

  def test_suggests_reads_a_real_suggestion_after_a_code_example
    body = "````markdown\n```suggestion\nexample\n```\n````\n```suggestion\nreplacement\n```"
    assert(Jp.suggests?(body))
  end

  def test_suggests_does_not_close_a_fence_with_a_different_marker
    refute(Jp.suggests?("````markdown\n~~~~\n```suggestion\nexample\n```"))
  end

  def test_count_suggestions_with_provided_reviews
    reviews = [{ id: 10, user: { id: 100 } }, { id: 20, user: { id: 200 } }, { id: 30, user: { id: 300 } }]
    @routes['GET /repos/foo/foo/pulls/1/reviews/10/comments?per_page=100'] = [
      { id: 1, user: { id: 100 }, in_reply_to_id: nil, body: "```suggestion\nx\n```" },
      { id: 8, user: { id: 100 }, in_reply_to_id: nil, body: "````markdown\n```suggestion\nexample\n```\n````" },
      { id: 2, user: { id: 300 }, in_reply_to_id: nil, body: "```suggestion\nx\n```" },
      { id: 3, user: { id: 100 }, in_reply_to_id: 1, body: "```suggestion\nx\n```" }
    ]
    @routes['GET /repos/foo/foo/pulls/1/reviews/20/comments?per_page=100'] = [
      { id: 4, user: { id: 200 }, in_reply_to_id: nil, body: "```suggestion\nx\n```" }
    ]
    with_github do
      count = Jp.count_suggestions('foo/foo', 1, 300, reviews)
      assert_equal(2, count)
      assert_equal(count, Jp.count_suggestions('foo/foo', 1, 300, reviews, comments: [{ id: 1 }]))
    end
  end

  def test_count_suggestions_skips_author_reviews
    reviews = [{ id: 40, user: { id: 400 } }, { id: 50, user: { id: 500 } }]
    @routes['GET /repos/foo/foo/pulls/2/reviews/40/comments?per_page=100'] = [
      { id: 5, user: { id: 400 }, in_reply_to_id: nil, body: "```suggestion\nx\n```" }
    ]
    @routes['GET /repos/foo/foo/pulls/2/reviews/50/comments?per_page=100'] = [
      { id: 6, user: { id: 500 }, in_reply_to_id: nil, body: "```suggestion\nx\n```" }
    ]
    with_github do
      count = Jp.count_suggestions('foo/foo', 2, 500, reviews)
      assert_equal(1, count)
    end
  end

  def test_count_suggestions_returns_zero_when_no_suggestions
    reviews = [{ id: 60, user: { id: 600 } }]
    @routes['GET /repos/foo/foo/pulls/3/reviews/60/comments?per_page=100'] = [
      { id: 7, user: { id: 600 }, in_reply_to_id: 5, body: "```suggestion\nx\n```" }
    ]
    with_github do
      count = Jp.count_suggestions('foo/foo', 3, 700, reviews)
      assert_equal(0, count)
    end
  end

  def test_resolved_graphql_error_returns_zero
    @routes['GET /repos/foo/foo/pulls/4/comments?per_page=100'] = []
    @routes['GET /repos/foo/foo/issues/4/comments?per_page=100'] = []
    with_github do
      queried = false
      graph = Object.new
      graph.define_singleton_method(:query) do |_q|
        queried = true
        raise(GraphQL::Client::Error, 'test')
      end
      Fbe.stub(:github_graph, graph) do
        pr = { number: 4, user: { id: 5 }, base: { repo: { full_name: 'foo/foo' } } }
        info = Jp.comments_info(pr)
        assert(queried, 'the resolved thread lookup was skipped')
        assert_equal(0, info[:comments_resolved])
      end
    end
  end

  def test_resolved_forbidden_returns_zero
    @routes['GET /repos/foo/foo/pulls/5/comments?per_page=100'] = []
    @routes['GET /repos/foo/foo/issues/5/comments?per_page=100'] = []
    with_github do
      queried = false
      graph = Object.new
      graph.define_singleton_method(:query) do |_q|
        queried = true
        raise(Octokit::Forbidden.new(method: :get, url: 'https://api.github.com', status: 403, body: 'Forbidden'))
      end
      Fbe.stub(:github_graph, graph) do
        pr = { number: 5, user: { id: 5 }, base: { repo: { full_name: 'foo/foo' } } }
        info = Jp.comments_info(pr)
        assert(queried, 'the resolved thread lookup was skipped')
        assert_equal(0, info[:comments_resolved])
      end
    end
  end
end
