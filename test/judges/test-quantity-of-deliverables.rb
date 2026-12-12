# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/github_graph'
require 'fbe/unmask_repos'
require 'json'
require 'judges/options'
require 'loog'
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

  def issuesfact(since, upper)
    fact = Object.new
    fact.define_singleton_method(:since) { since }
    fact.define_singleton_method(:when) { upper }
    fact
  end

  def countissues(fact, graph, repos)
    $global = {}
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => repos.join(',') })
    unmask = proc { |&block| repos.each { |repo| block.call(repo) } }
    Fbe.stub(:unmask_repos, unmask) do
      Fbe.stub(:github_graph, graph) do
        load(File.join(__dir__, '../../judges/quantity-of-deliverables/total_issues_created.rb'))
        total_issues_created(fact)
      end
    end
  end

  def test_total_issues_created_is_bounded_by_the_fact_window
    graph = Fbe::Graph::Fake.new
    windows = []
    graph.define_singleton_method(:total_issues_created) do |owner, name, since|
      windows.push([owner, name, since])
      { 'issues' => 3, 'pulls' => 2 }
    end
    since = Time.parse('2025-09-30 00:00:00 +03:00')
    upper = Time.parse('2025-10-06 21:00:00 UTC')
    assert_equal(
      { total_issues_created: 3, total_pulls_submitted: 2 },
      countissues(issuesfact(since, upper), graph, %w[foo/foo]),
      'issues created after fact.when must not be counted in a closed slice'
    )
    assert_equal(
      [['foo', 'foo', since..upper]], windows,
      'the probe must carry fact.since..fact.when, not an open-ended window'
    )
  end

  def test_total_issues_created_patch_renders_the_half_open_window
    require_relative('../../lib/patches/total_issues_created')
    graph = Fbe::Graph.allocate
    queries = []
    graph.define_singleton_method(:query) do |qry|
      queries.push(qry)
      { 'issues' => { 'issueCount' => 3 }, 'pulls' => { 'issueCount' => 2 } }
    end
    since = Time.parse('2025-09-30 00:00:00 +03:00')
    upper = Time.parse('2025-10-06 21:00:00 UTC')
    assert_equal({ 'issues' => 3, 'pulls' => 2 }, graph.total_issues_created('foo', 'foo', since..upper))
    assert_equal(1, queries.size, 'both search terms must share one GraphQL request')
    [
      'type:issue created:2025-09-29T21:00:01Z..2025-10-06T21:00:00Z',
      'type:pr created:2025-09-29T21:00:01Z..2025-10-06T21:00:00Z'
    ].each do |term|
      assert_includes(
        queries.first, term,
        'the window must be UTC and half-open: an issue created exactly at fact.since ' \
        'belongs to the previous slice, one created exactly at fact.when belongs here'
      )
    end
  end

  def test_total_issues_created_keeps_counts_when_search_answers_nothing
    graph = Fbe::Graph.allocate
    graph.define_singleton_method(:query) { |_qry| {} }
    fact = issuesfact(Time.parse('2025-10-01 00:00:00 UTC'), Time.parse('2025-10-08 00:00:00 UTC'))
    assert_equal(
      { total_issues_created: 0, total_pulls_submitted: 0 },
      countissues(fact, graph, %w[foo/foo]),
      'an empty search answer must be counted as zero, not crash on nil arithmetic'
    )
  end

  def test_total_issues_created_skips_graph_failures
    graph = Fbe::Graph::Fake.new
    counts = graph.method(:total_issues_created)
    graph.define_singleton_method(:total_issues_created) do |owner, name, since|
      raise(Net::OpenTimeout, 'timeout') if "#{owner}/#{name}" == 'foo/bad'
      counts.call(owner, name, since)
    end
    fact = issuesfact(Time.parse('2025-10-01 00:00:00 UTC'), Time.parse('2025-10-08 00:00:00 UTC'))
    assert_equal(
      { total_issues_created: 17, total_pulls_submitted: 8 },
      countissues(fact, graph, %w[foo/bad foo/good]),
      'a failed repo is skipped instead of zeroing or crashing the count'
    )
  end

  def test_counts_commits
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: { id: 42, full_name: 'foo/foo', open_issues: 0, size: 10 }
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
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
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

  def test_total_commits_pushed_skips_unavailable
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/missing', status: 404, body: { message: 'Not Found' })
    stub_github('https://api.github.com/repos/foo/blocked', status: 403, body: { message: 'Forbidden' })
    stub_github(
      'https://api.github.com/repos/foo/good',
      body: { id: 42, full_name: 'foo/good', open_issues: 0, size: 100 }
    )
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
        assert_equal({ total_commits_pushed: 4, total_hoc_committed: 400 }, total_commits_pushed(fact))
      end
    end
  end

  def test_total_commits_pushed_skips_nil_size
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/nosize', body: { id: 42, full_name: 'foo/nosize', open_issues: 0 })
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
    unmask = proc { |&block| %w[foo/nosize foo/good].each { |repo| block.call(repo) } }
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

  def test_total_commits_pushed_skips_graph_failures
    WebMock.disable_net_connect!
    rate_limit_up
    %w[bad good].each do |name|
      stub_github(
        "https://api.github.com/repos/foo/#{name}",
        body: { id: 42, full_name: "foo/#{name}", open_issues: 0, size: 100 }
      )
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
