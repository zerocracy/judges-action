# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/github_graph'
require 'fbe/unmask_repos'
require 'json'
require 'judges/options'
require 'loog'
require 'timeout'
require_relative '../../lib/patches/unmask_repos'
require_relative '../test__helper'

class TestQuantityOfDeliverables < Jp::Test
  using SmartFactbase

  def reviewgraph(repo, call, err)
    graph = Fbe::Graph::Fake.new
    pulls = graph.method(:pull_requests_with_reviews)
    reviews = graph.method(:pull_request_reviews)
    graph.define_singleton_method(:pull_requests_with_reviews) do |owner, name, since, cursor:|
      raise(err) if repo == "#{owner}/#{name}" && call == :pulls
      pulls.call(owner, name, since, cursor:)
    end
    graph.define_singleton_method(:pull_request_reviews) do |owner, name, pulls:|
      raise(err) if repo == "#{owner}/#{name}" && call == :reviews
      reviews.call(owner, name, pulls:)
    end
    graph
  end

  def pagedgraph(repo, err)
    graph = Fbe::Graph::Fake.new
    reviews = graph.method(:pull_request_reviews)
    seen = []
    graph.define_singleton_method(:pull_request_reviews) do |owner, name, pulls:|
      slug = "#{owner}/#{name}"
      raise(err) if slug == repo && seen.include?(slug)
      seen.push(slug)
      reviews.call(owner, name, pulls:).map { |p| slug == repo ? p.merge('reviews_has_next_page' => true) : p }
    end
    graph
  end

  def commits_payload(history)
    { 'repository' => { 'defaultBranchRef' => { 'target' => { 'history' => history } } } }
  end

  def commitgraph(&)
    graph = Object.new
    graph.define_singleton_method(:total_commits_pushed, &)
    graph
  end

  def directreviews(repos, graph)
    WebMock.disable_net_connect!
    rate_limit_up
    repos.each_with_index do |repo, idx|
      stub_github(
        "https://api.github.com/repos/#{repo}",
        body: { id: 100 + idx, full_name: repo, open_issues: 0, archived: false, size: 100 }
      )
    end
    $global = {}
    $local = {}
    $judge = 'quantity-of-deliverables'
    $options = Judges::Options.new({ 'repositories' => repos.join(',') })
    $loog = Loog::NULL
    $epoch = Time.parse('2025-10-06 21:00:00 UTC')
    $kickoff = $epoch
    fact = Factbase.new.insert
    fact.since = Time.parse('2025-09-30 00:00:00 +03:00')
    fact.when = Time.parse('2025-10-06 21:00:00 UTC')
    Fbe.stub(:github_graph, graph) do
      load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_reviews_submitted.rb'))
      total_reviews_submitted(fact)
    end
  end

  def test_counts_commits_with_zero_repository_size
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: { id: 42, full_name: 'foo/foo', open_issues: 0, size: 0 }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-07-11T21:00:00Z..2024-08-12T21:00:00Z&per_page=1',
      body: { total_count: 0, workflow_runs: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-08-12 21:00:00 UTC')) do
        load_it('quantity-of-deliverables', fb)
        f = fb.query("(eq what 'quantity-of-deliverables')").each.to_a
        assert_equal(29, f.first.total_commits_pushed)
        assert_equal(1857, f.first.total_hoc_committed)
        assert_equal(17, f.first.total_issues_created)
        assert_equal(8, f.first.total_pulls_submitted)
      end
    end
  end

  def test_processes_empty_repository
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: { id: 42, full_name: 'foo/foo', open_issues: 0, size: 0 }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-07-11T21:00:00Z..2024-08-12T21:00:00Z&per_page=1',
      body: { total_count: 0, workflow_runs: [] }
    )
    fb = Factbase.new
    graph = Fbe::Graph::Fake.new
    graph.define_singleton_method(:total_commits_pushed) { |*| { 'commits' => 0, 'hoc' => 0 } }
    Fbe.stub(:github_graph, graph) do
      Time.stub(:now, Time.parse('2024-08-12 21:00:00 UTC')) do
        load_it('quantity-of-deliverables', fb)
        f = fb.query("(eq what 'quantity-of-deliverables')").each.to_a
        assert_equal(0, f.first.total_commits_pushed)
        assert_equal(0, f.first.total_hoc_committed)
        assert_equal(17, f.first.total_issues_created)
        assert_equal(8, f.first.total_pulls_submitted)
      end
    end
  end

  def test_total_commits_pushed_bounds_the_history_by_when
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/good',
      body: { id: 42, full_name: 'foo/good', open_issues: 0, size: 100 }
    )
    queries = []
    payload = commits_payload(
      'totalCount' => 3, 'nodes' => [{ 'additions' => 20, 'deletions' => 1 }],
      'pageInfo' => { 'endCursor' => 'cur1', 'hasNextPage' => false }
    )
    graph = Fbe::Graph.new(token: 'fake')
    graph.define_singleton_method(:query) do |qry|
      queries.push(qry)
      payload
    end
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    fact.define_singleton_method(:when) { Time.parse('2025-10-06 00:00:00 UTC') }
    unmask = proc { |&block| block.call('foo/good') }
    $global = {}
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    Fbe.stub(:unmask_repos, unmask) do
      Fbe.stub(:github_graph, graph) do
        load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_commits_pushed.rb'))
        assert_equal({ total_commits_pushed: 3, total_hoc_committed: 21 }, total_commits_pushed(fact))
      end
    end
    assert_equal(1, queries.size, 'the bounded history must be queried once')
    assert_includes(queries.first, 'since: "2025-10-01T00:00:00Z"')
    assert_includes(queries.first, 'until: "2025-10-06T00:00:00Z"')
  end

  def test_total_commits_pushed_pages_the_bounded_history
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/good',
      body: { id: 42, full_name: 'foo/good', open_issues: 0, size: 100 }
    )
    queries = []
    pages = [
      commits_payload(
        'totalCount' => 5, 'nodes' => [{ 'additions' => 10, 'deletions' => 5 }],
        'pageInfo' => { 'endCursor' => 'cur1', 'hasNextPage' => true }
      ),
      commits_payload(
        'totalCount' => 5, 'nodes' => [{ 'additions' => 7, 'deletions' => 3 }],
        'pageInfo' => { 'endCursor' => 'cur2', 'hasNextPage' => false }
      )
    ]
    graph = Fbe::Graph.new(token: 'fake')
    graph.define_singleton_method(:query) do |qry|
      queries.push(qry)
      pages.shift
    end
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    fact.define_singleton_method(:when) { Time.parse('2025-10-06 00:00:00 UTC') }
    unmask = proc { |&block| block.call('foo/good') }
    $global = {}
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    Fbe.stub(:unmask_repos, unmask) do
      Fbe.stub(:github_graph, graph) do
        load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_commits_pushed.rb'))
        assert_equal({ total_commits_pushed: 5, total_hoc_committed: 25 }, total_commits_pushed(fact))
      end
    end
    assert_equal(2, queries.size, 'both pages of the bounded history must be queried')
    assert_includes(queries.last, 'after: "cur1"')
    assert_includes(queries.last, 'until: "2025-10-06T00:00:00Z"')
  end

  def test_total_commits_pushed_stops_on_a_repeated_cursor
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/good',
      body: { id: 42, full_name: 'foo/good', open_issues: 0, size: 100 }
    )
    queries = []
    payload = commits_payload(
      'totalCount' => 5, 'nodes' => [{ 'additions' => 10, 'deletions' => 5 }],
      'pageInfo' => { 'endCursor' => 'cur1', 'hasNextPage' => true }
    )
    graph = Fbe::Graph.new(token: 'fake')
    graph.define_singleton_method(:query) do |qry|
      queries.push(qry)
      payload
    end
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    fact.define_singleton_method(:when) { Time.parse('2025-10-06 00:00:00 UTC') }
    unmask = proc { |&block| block.call('foo/good') }
    $global = {}
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    Fbe.stub(:unmask_repos, unmask) do
      Fbe.stub(:github_graph, graph) do
        load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_commits_pushed.rb'))
        result = Timeout.timeout(2) { total_commits_pushed(fact) }
        assert_equal({ total_commits_pushed: 5, total_hoc_committed: 30 }, result)
      end
    end
    assert_equal(2, queries.size, 'a repeated endCursor must stop the pagination')
  end

  def test_total_commits_pushed_skips_unavailable
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/missing', status: 404, body: { message: 'Not Found' })
    stub_github('https://api.github.com/repos/foo/blocked', status: 403, body: { message: 'Forbidden' })
    stub_github(
      'https://api.github.com/repos/foo/good',
      body: { id: 42, full_name: 'foo/good', open_issues: 0, size: 100 }
    )
    graph = commitgraph { |_owner, _name, _since, _till| { 'commits' => 4, 'hoc' => 400 } }
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    fact.define_singleton_method(:when) { Time.parse('2025-10-06 00:00:00 UTC') }
    unmask = proc { |&block| %w[foo/missing foo/blocked foo/good].each { |repo| block.call(repo) } }
    $global = {}
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    Fbe.stub(:unmask_repos, unmask) do
      Fbe.stub(:github_graph, graph) do
        load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_commits_pushed.rb'))
        assert_equal({ total_commits_pushed: 4, total_hoc_committed: 400 }, total_commits_pushed(fact))
      end
    end
  end

  def test_total_commits_pushed_includes_repositories_without_size
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/nosize', body: { id: 42, full_name: 'foo/nosize', open_issues: 0 })
    stub_github(
      'https://api.github.com/repos/foo/good',
      body: { id: 43, full_name: 'foo/good', open_issues: 0, size: 100 }
    )
    graph = commitgraph { |_owner, _name, _since, _till| { 'commits' => 4, 'hoc' => 400 } }
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    fact.define_singleton_method(:when) { Time.parse('2025-10-06 00:00:00 UTC') }
    unmask = proc { |&block| %w[foo/nosize foo/good].each { |repo| block.call(repo) } }
    $global = {}
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    Fbe.stub(:unmask_repos, unmask) do
      Fbe.stub(:github_graph, graph) do
        load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_commits_pushed.rb'))
        assert_equal({ total_commits_pushed: 10, total_hoc_committed: 1000 }, total_commits_pushed(fact))
      end
    end
  end

  def test_total_commits_pushed_skips_graph_failures
    WebMock.disable_net_connect!
    rate_limit_up
    %w[bad good].each do |name|
      stub_github(
        "https://api.github.com/repos/foo/#{name}",
        body: { id: 42, full_name: "foo/#{name}", open_issues: 0, size: 100 }
      )
    end
    graph =
      commitgraph do |_owner, name, _since, _till|
        raise(Net::OpenTimeout, 'timeout') if name == 'bad'
        { 'commits' => 4, 'hoc' => 400 }
      end
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    fact.define_singleton_method(:when) { Time.parse('2025-10-06 00:00:00 UTC') }
    unmask = proc { |&block| %w[foo/bad foo/good].each { |repo| block.call(repo) } }
    $global = {}
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    Fbe.stub(:unmask_repos, unmask) do
      Fbe.stub(:github_graph, graph) do
        load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_commits_pushed.rb'))
        assert_equal({ total_commits_pushed: 4, total_hoc_committed: 400 }, total_commits_pushed(fact))
      end
    end
  end

  def test_total_commits_pushed_keeps_code_errors
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/bad',
      body: { id: 42, full_name: 'foo/bad', open_issues: 0, size: 100 }
    )
    graph = commitgraph { |_owner, _name, _since, _till| raise(NoMethodError, 'unexpected') }
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    fact.define_singleton_method(:when) { Time.parse('2025-10-06 00:00:00 UTC') }
    unmask = proc { |&block| block.call('foo/bad') }
    $global = {}
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    Fbe.stub(:unmask_repos, unmask) do
      Fbe.stub(:github_graph, graph) do
        load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_commits_pushed.rb'))
        assert_raises(NoMethodError) { total_commits_pushed(fact) }
      end
    end
  end

  def test_total_releases_published
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: { id: 42, full_name: 'foo/foo', open_issues: 0, size: 100 }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-08-02T21:00:00Z..2024-08-09T21:00:00Z&per_page=1',
      body: { total_count: 0, workflow_runs: [] }
    )
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'scope'
    f.qod_days = 7
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
        load_it('quantity-of-deliverables', fb)
        f = fb.query('(eq what "quantity-of-deliverables")').each.first
        assert_equal(Time.parse('2024-08-03 00:00:00 +03:00'), f.since)
        assert_equal(Time.parse('2024-08-09 21:00:00 UTC'), f.when)
        assert_equal(7, f.total_releases_published)
      end
    end
  end

  def test_total_reviews_submitted
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: { id: 42, full_name: 'foo/foo', open_issues: 0, size: 100 }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2025-09-29T21:00:00Z..2025-10-06T21:00:00Z&per_page=1',
      body: {
        total_count: 0,
        workflow_runs: []
      }
    )
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'scope'
    f.qod_days = 7
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2025-10-06 21:00:00 UTC')) do
        load_it('quantity-of-deliverables', fb)
        f = fb.query('(eq what "quantity-of-deliverables")').each.first
        assert_equal(Time.parse('2025-09-30 00:00:00 +03:00'), f.since)
        assert_equal(Time.parse('2025-10-06 21:00:00 UTC'), f.when)
        assert_equal(4, f.total_reviews_submitted)
      end
    end
  end

  def test_total_reviews_submitted_excludes_after
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: { id: 42, full_name: 'foo/foo', open_issues: 0, size: 100 }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2025-09-26T00:00:00Z..2025-10-03T00:00:00Z&per_page=1',
      body: {
        total_count: 0,
        workflow_runs: []
      }
    )
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'scope'
    f.qod_days = 7
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2025-10-03 00:00:00 UTC')) do
        load_it('quantity-of-deliverables', fb)
        f = fb.query('(eq what "quantity-of-deliverables")').each.first
        assert_equal(
          2, f.total_reviews_submitted,
          'reviews submitted on 2025-10-03 15:58:42 UTC and 2025-10-04 15:58:42 UTC ' \
          'must be excluded (after fact.when 2025-10-03 00:00:00 UTC); ' \
          'only the two 2025-10-02 reviews should be counted'
        )
      end
    end
  end

  def test_total_reviews_submitted_skips_pull_list
    graph = reviewgraph('foo/bad', :pulls, GraphQL::Client::Error.new('GraphQL failed'))
    assert_equal({ total_reviews_submitted: 4 }, directreviews(%w[foo/bad foo/good], graph))
  end

  def test_total_reviews_submitted_skips_reviews
    graph = reviewgraph('foo/bad', :reviews, GraphQL::Client::Error.new('GraphQL failed'))
    assert_equal({ total_reviews_submitted: 4 }, directreviews(%w[foo/bad foo/good], graph))
  end

  def test_total_reviews_submitted_dont_count_partial_repo
    seed = Random.new_seed
    good = Random.new(seed).rand(1..3)
    graph = pagedgraph('foo/bad', GraphQL::Client::Error.new('GraphQL failed'))
    assert_equal(
      { total_reviews_submitted: 4 * good },
      directreviews(['foo/bad'] + Array.new(good) { |i| "foo/good-#{i}" }, graph),
      "reviews counted in foo/bad before its second page failed are not excluded (seed: #{seed})"
    )
  end

  def test_total_reviews_submitted_dont_count_partial_repo_when_forbidden
    graph = pagedgraph('foo/bad', Octokit::Forbidden.new)
    assert_equal(
      { total_reviews_submitted: 4 },
      directreviews(%w[foo/bad foo/good], graph),
      'reviews counted in the forbidden foo/bad are not excluded from the total'
    )
  end

  def test_discards_a_repository_when_its_pull_page_returns_no_next_cursor
    graph = Fbe::Graph::Fake.new
    original = graph.method(:pull_requests_with_reviews)
    calls = 0
    graph.define_singleton_method(:pull_requests_with_reviews) do |owner, name, since, cursor:|
      page = original.call(owner, name, since, cursor:)
      next page unless name == 'bad'
      calls += 1
      raise(RuntimeError, 'the pull page was read twice') if calls > 1
      page.merge('has_next_page' => true, 'next_cursor' => nil)
    end
    assert_equal({ total_reviews_submitted: 4 }, directreviews(%w[foo/bad foo/good], graph))
  end

  def test_discards_a_repository_when_its_review_cursor_repeats
    graph = Fbe::Graph::Fake.new
    original = graph.method(:pull_request_reviews)
    calls = 0
    graph.define_singleton_method(:pull_request_reviews) do |owner, name, pulls:|
      page = original.call(owner, name, pulls:)
      next page unless name == 'bad'
      calls += 1
      raise(RuntimeError, 'the stalled review page was read again') if calls > 2
      page.map { |p| p.merge('reviews_has_next_page' => true, 'reviews_next_cursor' => 'same') }
    end
    assert_equal({ total_reviews_submitted: 4 }, directreviews(%w[foo/bad foo/good], graph))
  end

  def test_total_reviews_submitted_keeps_code_errors
    graph = reviewgraph('foo/bad', :pulls, NoMethodError.new('bad fake'))
    assert_raises(NoMethodError) { directreviews(%w[foo/bad], graph) }
  end

  def test_quantity_of_deliverables_total_builds_ran
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: { id: 42, full_name: 'foo/foo', open_issues: 0, size: 100 }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-08-02T21:00:00Z..2024-08-09T21:00:00Z&per_page=1',
      body: {
        total_count: 3,
        workflow_runs: [
          {
            id: 710,
            display_title: 'some title',
            run_number: 2615,
            event: 'dynamic',
            status: 'completed',
            conclusion: 'success',
            workflow_id: 141
          }
        ]
      }
    )
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'scope'
    f.qod_days = 7
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
        load_it('quantity-of-deliverables', fb)
        f = fb.query('(eq what "quantity-of-deliverables")').each.first
        assert_equal(Time.parse('2024-08-03 00:00:00 +03:00'), f.since)
        assert_equal(Time.parse('2024-08-09 21:00:00 UTC'), f.when)
        assert_equal(3, f.total_builds_ran)
      end
    end
  end

  def test_dont_report_total_when_forbidden
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/blocked/actions/runs?created=2025-10-01T00:00:00Z..2025-10-06T00:00:00Z&per_page=1',
      status: 403, body: { message: 'Forbidden' }
    )
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    fact.define_singleton_method(:when) { Time.parse('2025-10-06 00:00:00 UTC') }
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'foo/blocked' })
    Fbe.stub(:unmask_repos, ['foo/blocked']) do
      load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_builds_ran.rb'))
      assert_empty(total_builds_ran(fact), 'forbidden repository is reported as a total instead of being omitted')
    end
  end

  def test_dont_report_total_when_one_repo_forbidden
    WebMock.disable_net_connect!
    rate_limit_up
    seed = Random.new_seed
    runs = Random.new(seed).rand(1..999)
    stub_github(
      'https://api.github.com/repos/foo/good/actions/runs?created=2025-10-01T00:00:00Z..2025-10-06T00:00:00Z&per_page=1',
      body: { total_count: runs, workflow_runs: [] }
    )
    stub_github(
      'https://api.github.com/repos/foo/blocked/actions/runs?created=2025-10-01T00:00:00Z..2025-10-06T00:00:00Z&per_page=1',
      status: 403, body: { message: 'Forbidden' }
    )
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    fact.define_singleton_method(:when) { Time.parse('2025-10-06 00:00:00 UTC') }
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'foo/good,foo/blocked' })
    Fbe.stub(:unmask_repos, %w[foo/good foo/blocked]) do
      load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_builds_ran.rb'))
      assert_equal({ total_builds_ran: runs }, total_builds_ran(fact))
    end
  end

  def test_dont_report_total_when_runs_are_absent
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/gone/actions/runs?created=2025-10-01T00:00:00Z..2025-10-06T00:00:00Z&per_page=1',
      status: 404, body: { message: 'Not Found' }
    )
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    fact.define_singleton_method(:when) { Time.parse('2025-10-06 00:00:00 UTC') }
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'foo/gone' })
    Fbe.stub(:unmask_repos, ['foo/gone']) do
      load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_builds_ran.rb'))
      assert_empty(total_builds_ran(fact), 'unreadable repository is reported as a total instead of being omitted')
    end
  end

  def test_quantity_of_deliverables_fix_gap
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: { id: 42, full_name: 'foo/foo', open_issues: 0, size: 100 }
    )
    [
      %w[2025-09-01T15:00:00Z 2025-09-05T15:00:00Z],
      %w[2025-09-05T15:00:00Z 2025-09-15T15:00:00Z],
      %w[2025-09-15T15:00:00Z 2025-09-25T15:00:00Z]
    ].each do |since, upper|
      stub_github(
        "https://api.github.com/repos/foo/foo/actions/runs?created=#{since}..#{upper}&per_page=1",
        body: {
          total_count: 0,
          workflow_runs: []
        }
      )
    end
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'scope'
    f.qod_days = 7
    fb.with(
      _id: 1, what: 'quantity-of-deliverables',
      since: Time.parse('2025-09-01 15:00:00 UTC'), when: Time.parse('2025-09-05 15:00:00 UTC')
    ).with(
      _id: 2, what: 'quantity-of-deliverables',
      since: Time.parse('2025-09-15 15:00:00 UTC'), when: Time.parse('2025-09-25 15:00:00 UTC')
    )
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2025-09-20 15:00:00 UTC')) do
        load_it('quantity-of-deliverables', fb)
        assert(
          fb.one?(
            what: 'quantity-of-deliverables',
            since: Time.parse('2025-09-05 15:00:00 UTC'),
            when: Time.parse('2025-09-15 15:00:00 UTC')
          )
        )
      end
    end
  end
end
