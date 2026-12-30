# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/github_graph'
require 'fbe/unmask_repos'
require 'judges/options'
require 'loog'
require 'uri'
require_relative '../../lib/patches/unmask_repos'
require_relative '../fake_github'
require_relative '../test__helper'

class TestQuantityOfDeliverables < Jp::Test
  using SmartFactbase

  def with_github(routes, remaining: nil, &)
    quota =
      if remaining
        { rate: { remaining: } }
      else
        { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000, limit: 1000 } }
      end
    routes = routes.merge('GET /rate_limit' => quota)
    server = Jp::FakeGithub.new(routes)
    begin
      server.run(&)
    ensure
      assert_empty(server.requests - routes.keys)
    end
  end

  def runs_path(repo, since, upper)
    query = URI.encode_www_form(created: "#{since}..#{upper}", per_page: 1)
    "GET /repos/#{repo}/actions/runs?#{query}"
  end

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

  def directreviews(repos, graph)
    routes = {}
    repos.each_with_index do |repo, idx|
      routes["GET /repos/#{repo}"] = { id: 100 + idx, full_name: repo, open_issues: 0, archived: false, size: 100 }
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
      with_github(routes) { total_reviews_submitted(fact) }
    end
  end

  def test_counts_commits_with_zero_repository_size
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo', open_issues: 0, size: 0 },
      runs_path('foo/foo', '2024-07-11T21:00:00Z', '2024-08-12T21:00:00Z') => { total_count: 0, workflow_runs: [] }
    }
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-08-12 21:00:00 UTC')) do
        with_github(routes, remaining: 222) { load_it('quantity-of-deliverables', fb) }
        f = fb.query("(eq what 'quantity-of-deliverables')").each.to_a
        assert_equal(29, f.first.total_commits_pushed)
        assert_equal(1857, f.first.total_hoc_committed)
        assert_equal(17, f.first.total_issues_created)
        assert_equal(8, f.first.total_pulls_submitted)
      end
    end
  end

  def test_processes_empty_repository
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo', open_issues: 0, size: 0 },
      runs_path('foo/foo', '2024-07-11T21:00:00Z', '2024-08-12T21:00:00Z') => { total_count: 0, workflow_runs: [] }
    }
    fb = Factbase.new
    graph = Fbe::Graph::Fake.new
    graph.define_singleton_method(:total_commits_pushed) { |*| { 'commits' => 0, 'hoc' => 0 } }
    Fbe.stub(:github_graph, graph) do
      Time.stub(:now, Time.parse('2024-08-12 21:00:00 UTC')) do
        with_github(routes, remaining: 222) { load_it('quantity-of-deliverables', fb) }
        f = fb.query("(eq what 'quantity-of-deliverables')").each.to_a
        assert_equal(0, f.first.total_commits_pushed)
        assert_equal(0, f.first.total_hoc_committed)
        assert_equal(17, f.first.total_issues_created)
        assert_equal(8, f.first.total_pulls_submitted)
      end
    end
  end

  def test_total_commits_pushed_skips_unavailable
    routes = {
      'GET /repos/foo/missing' => [404, { message: 'Not Found' }],
      'GET /repos/foo/blocked' => [403, { message: 'Forbidden' }],
      'GET /repos/foo/good' => { id: 42, full_name: 'foo/good', open_issues: 0, size: 100 }
    }
    graph = Object.new
    graph.define_singleton_method(:total_commits_pushed) do |_owner, name, _since|
      { 'commits' => name.length, 'hoc' => name.length * 100 }
    end
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    unmask = proc { |&block| %w[foo/missing foo/blocked foo/good].each { |repo| block.call(repo) } }
    $global = {}
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    Fbe.stub(:unmask_repos, unmask) do
      Fbe.stub(:github_graph, graph) do
        load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_commits_pushed.rb'))
        result = with_github(routes) { total_commits_pushed(fact) }
        assert_equal({ total_commits_pushed: 4, total_hoc_committed: 400 }, result)
      end
    end
  end

  def test_total_commits_pushed_includes_repositories_without_size
    routes = {
      'GET /repos/foo/nosize' => { id: 42, full_name: 'foo/nosize', open_issues: 0 },
      'GET /repos/foo/good' => { id: 43, full_name: 'foo/good', open_issues: 0, size: 100 }
    }
    graph = Object.new
    graph.define_singleton_method(:total_commits_pushed) do |_owner, name, _since|
      { 'commits' => name.length, 'hoc' => name.length * 100 }
    end
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    unmask = proc { |&block| %w[foo/nosize foo/good].each { |repo| block.call(repo) } }
    $global = {}
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    Fbe.stub(:unmask_repos, unmask) do
      Fbe.stub(:github_graph, graph) do
        load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_commits_pushed.rb'))
        result = with_github(routes) { total_commits_pushed(fact) }
        assert_equal({ total_commits_pushed: 10, total_hoc_committed: 1000 }, result)
      end
    end
  end

  def test_total_commits_pushed_skips_graph_failures
    routes = {}
    %w[bad good].each do |name|
      routes["GET /repos/foo/#{name}"] = { id: 42, full_name: "foo/#{name}", open_issues: 0, size: 100 }
    end
    graph = Object.new
    graph.define_singleton_method(:total_commits_pushed) do |owner, name, _since|
      repo = "#{owner}/#{name}"
      raise(Net::OpenTimeout, 'timeout') if repo == 'foo/bad'
      { 'commits' => name.length, 'hoc' => name.length * 100 }
    end
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    unmask = proc { |&block| %w[foo/bad foo/good].each { |repo| block.call(repo) } }
    $global = {}
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    Fbe.stub(:unmask_repos, unmask) do
      Fbe.stub(:github_graph, graph) do
        load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_commits_pushed.rb'))
        result = with_github(routes) { total_commits_pushed(fact) }
        assert_equal({ total_commits_pushed: 4, total_hoc_committed: 400 }, result)
      end
    end
  end

  def test_total_commits_pushed_keeps_code_errors
    routes = { 'GET /repos/foo/bad' => { id: 42, full_name: 'foo/bad', open_issues: 0, size: 100 } }
    graph = Object.new
    graph.define_singleton_method(:total_commits_pushed) do |_owner, _name, _since|
      raise(NoMethodError, 'unexpected')
    end
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    unmask = proc { |&block| block.call('foo/bad') }
    $global = {}
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    Fbe.stub(:unmask_repos, unmask) do
      Fbe.stub(:github_graph, graph) do
        load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_commits_pushed.rb'))
        assert_raises(NoMethodError) { with_github(routes) { total_commits_pushed(fact) } }
      end
    end
  end

  def test_total_releases_published
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo', open_issues: 0, size: 100 },
      runs_path('foo/foo', '2024-08-02T21:00:00Z', '2024-08-09T21:00:00Z') => { total_count: 0, workflow_runs: [] }
    }
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'scope'
    f.qod_days = 7
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
        with_github(routes, remaining: 222) { load_it('quantity-of-deliverables', fb) }
        f = fb.query('(eq what "quantity-of-deliverables")').each.first
        assert_equal(Time.parse('2024-08-03 00:00:00 +03:00'), f.since)
        assert_equal(Time.parse('2024-08-09 21:00:00 UTC'), f.when)
        assert_equal(7, f.total_releases_published)
      end
    end
  end

  def test_total_reviews_submitted
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo', open_issues: 0, size: 100 },
      runs_path('foo/foo', '2025-09-29T21:00:00Z', '2025-10-06T21:00:00Z') => { total_count: 0, workflow_runs: [] }
    }
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'scope'
    f.qod_days = 7
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2025-10-06 21:00:00 UTC')) do
        with_github(routes, remaining: 222) { load_it('quantity-of-deliverables', fb) }
        f = fb.query('(eq what "quantity-of-deliverables")').each.first
        assert_equal(Time.parse('2025-09-30 00:00:00 +03:00'), f.since)
        assert_equal(Time.parse('2025-10-06 21:00:00 UTC'), f.when)
        assert_equal(4, f.total_reviews_submitted)
      end
    end
  end

  def test_total_reviews_submitted_counts_pulls_on_the_next_page
    graph = Fbe::Graph::Fake.new
    pages = {
      nil => { 'pulls_with_reviews' => [{ 'number' => 20 }], 'has_next_page' => true, 'next_cursor' => 'next' },
      'next' => { 'pulls_with_reviews' => [{ 'number' => 21 }], 'has_next_page' => false }
    }
    graph.define_singleton_method(:pull_requests_with_reviews) do |_owner, _name, _since, cursor:|
      pages.delete(cursor) { raise(KeyError, "Unexpected pull-request cursor #{cursor.inspect}") }
    end
    submitted = { 20 => [Time.utc(2025, 10, 1)], 21 => [Time.utc(2025, 10, 2), Time.utc(2025, 10, 3)] }
    author = { 'login' => 'reviewer', '__typename' => 'User' }
    graph.define_singleton_method(:pull_request_reviews) do |_owner, _name, pulls:|
      pulls.map do |number, _|
        {
          'number' => number,
          'reviews' => submitted.fetch(number).map { |time| { 'submitted_at' => time, 'author' => author } },
          'reviews_has_next_page' => false
        }
      end
    end
    assert_equal({ total_reviews_submitted: 3 }, directreviews(['foo/paged'], graph))
  end

  def test_total_reviews_submitted_excludes_after
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo', open_issues: 0, size: 100 },
      runs_path('foo/foo', '2025-09-26T00:00:00Z', '2025-10-03T00:00:00Z') => { total_count: 0, workflow_runs: [] }
    }
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'scope'
    f.qod_days = 7
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2025-10-03 00:00:00 UTC')) do
        with_github(routes, remaining: 222) { load_it('quantity-of-deliverables', fb) }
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
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo', open_issues: 0, size: 100 },
      runs_path('foo/foo', '2024-08-02T21:00:00Z', '2024-08-09T21:00:00Z') => {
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
    }
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'scope'
    f.qod_days = 7
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
        with_github(routes, remaining: 222) { load_it('quantity-of-deliverables', fb) }
        f = fb.query('(eq what "quantity-of-deliverables")').each.first
        assert_equal(Time.parse('2024-08-03 00:00:00 +03:00'), f.since)
        assert_equal(Time.parse('2024-08-09 21:00:00 UTC'), f.when)
        assert_equal(3, f.total_builds_ran)
      end
    end
  end

  def test_dont_report_total_when_forbidden
    routes = {
      runs_path('foo/blocked', '2025-10-01T00:00:00Z', '2025-10-06T00:00:00Z') => [403, { message: 'Forbidden' }]
    }
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    fact.define_singleton_method(:when) { Time.parse('2025-10-06 00:00:00 UTC') }
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'foo/blocked' })
    Fbe.stub(:unmask_repos, ['foo/blocked']) do
      load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_builds_ran.rb'))
      result = with_github(routes) { total_builds_ran(fact) }
      assert_empty(result, 'forbidden repository is reported as a total instead of being omitted')
    end
  end

  def test_dont_report_total_when_one_repo_forbidden
    seed = Random.new_seed
    runs = Random.new(seed).rand(1..999)
    routes = {
      runs_path('foo/good', '2025-10-01T00:00:00Z', '2025-10-06T00:00:00Z') => { total_count: runs, workflow_runs: [] },
      runs_path('foo/blocked', '2025-10-01T00:00:00Z', '2025-10-06T00:00:00Z') => [403, { message: 'Forbidden' }]
    }
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    fact.define_singleton_method(:when) { Time.parse('2025-10-06 00:00:00 UTC') }
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'foo/good,foo/blocked' })
    Fbe.stub(:unmask_repos, %w[foo/good foo/blocked]) do
      load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_builds_ran.rb'))
      result = with_github(routes) { total_builds_ran(fact) }
      assert_equal({ total_builds_ran: runs }, result)
    end
  end

  def test_total_builds_ran_skips_repo_on_server_error
    assert_equal(
      { total_builds_ran: 7 }, builds_with_broken_repo(status: 502),
      'a 502 on one repository stops the count'
    )
  end

  def test_total_builds_ran_skips_repo_on_dropped_connection
    assert_equal(
      { total_builds_ran: 7 }, builds_with_broken_repo(timeout: true),
      'a dropped connection on one repository stops the count'
    )
  end

  def test_total_commits_pushed_skips_repo_on_server_error
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 41, full_name: 'foo/foo', size: 100 })
    stub_github('https://api.github.com/repos/foo/bad', status: 502, body: { message: 'Bad Gateway' })
    stub_github(
      'https://api.github.com/repos/foo/good',
      body: { id: 43, full_name: 'foo/good', open_issues: 0, size: 100 }
    )
    graph = Object.new
    graph.define_singleton_method(:total_commits_pushed) do |_owner, name, _since|
      { 'commits' => name.length, 'hoc' => name.length * 100 }
    end
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    unmask = proc { |&block| %w[foo/bad foo/good].each { |repo| block.call(repo) } }
    $global = {}
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    Fbe.stub(:unmask_repos, unmask) do
      Fbe.stub(:github_graph, graph) do
        load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_commits_pushed.rb'))
        assert_equal(
          { total_commits_pushed: 4, total_hoc_committed: 400 }, total_commits_pushed(fact),
          'a 502 on one repository stops the count of pushed commits'
        )
      end
    end
  end

  def test_dont_report_total_when_runs_are_absent
    routes = {
      runs_path('foo/gone', '2025-10-01T00:00:00Z', '2025-10-06T00:00:00Z') => [404, { message: 'Not Found' }]
    }
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    fact.define_singleton_method(:when) { Time.parse('2025-10-06 00:00:00 UTC') }
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'foo/gone' })
    Fbe.stub(:unmask_repos, ['foo/gone']) do
      load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_builds_ran.rb'))
      result = with_github(routes) { total_builds_ran(fact) }
      assert_empty(result, 'unreadable repository is reported as a total instead of being omitted')
    end
  end

  def test_quantity_of_deliverables_fix_gap
    routes = { 'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo', open_issues: 0, size: 100 } }
    [
      %w[2025-09-01T15:00:00Z 2025-09-05T15:00:00Z],
      %w[2025-09-05T15:00:00Z 2025-09-15T15:00:00Z],
      %w[2025-09-15T15:00:00Z 2025-09-25T15:00:00Z]
    ].each do |since, upper|
      routes[runs_path('foo/foo', since, upper)] = { total_count: 0, workflow_runs: [] }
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
        with_github(routes) { load_it('quantity-of-deliverables', fb) }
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

  private

  def builds_with_broken_repo(status: nil, timeout: false)
    WebMock.disable_net_connect!
    rate_limit_up
    url = 'https://api.github.com/repos/foo/%s/actions/runs?created=2025-10-01T00:00:00Z..2025-10-06T00:00:00Z&per_page=1'
    %w[foo bad good].each do |name|
      stub_github("https://api.github.com/repos/foo/#{name}", body: { id: 42, full_name: "foo/#{name}", size: 100 })
    end
    stub_github(format(url, 'good'), body: { total_count: 7, workflow_runs: [] })
    if timeout
      stub_request(:get, format(url, 'bad')).to_raise(Faraday::ConnectionFailed.new('connection reset'))
    else
      stub_github(format(url, 'bad'), status:, body: { message: 'Server Error' })
    end
    fact = Object.new
    fact.define_singleton_method(:since) { Time.parse('2025-10-01 00:00:00 UTC') }
    fact.define_singleton_method(:when) { Time.parse('2025-10-06 00:00:00 UTC') }
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'foo/bad,foo/good' })
    Fbe.stub(:unmask_repos, %w[foo/bad foo/good]) do
      load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_builds_ran.rb'))
      total_builds_ran(fact)
    end
  end
end
