# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/github_graph'
require 'fbe/octo'
require 'json'
require 'judges/options'
require 'loog'
require_relative '../test__helper'

class TestDimensionsOfTerrain < Jp::Test
  def test_records_the_terrain_fact_type
    f = terrain_with_archived_repository
    assert_equal('dimensions-of-terrain', f.what, 'the measurement has the wrong fact type')
  end

  def test_counts_only_unarchived_repositories
    f = terrain_with_archived_repository
    assert_equal(3, f.total_repositories, 'the repository count must include the three unarchived repositories')
  end

  def terrain_with_archived_repository
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      {
        body: '{"rate":{"remaining":222},"resources":{"search":{"remaining":30,"limit":30}}}',
        headers: { 'X-RateLimit-Remaining' => '222' }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: {
        name: 'foo',
        full_name: 'foo/foo',
        private: false,
        created_at: Time.parse('2024-07-11 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-23 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-23 20:22:51 UTC'),
        size: 19_366,
        stargazers_count: 8,
        forks: 5,
        default_branch: 'master',
        archived: false
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/bar',
      body: {
        name: 'bar',
        full_name: 'foo/bar',
        private: false,
        created_at: Time.parse('2024-07-08 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-22 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-22 20:22:51 UTC'),
        size: 20_065,
        stargazers_count: 9,
        forks: 3,
        default_branch: 'master',
        archived: false
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/qwe',
      body: {
        name: 'qwe',
        full_name: 'foo/qwe',
        private: false,
        created_at: Time.parse('2024-07-06 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-22 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-21 20:22:51 UTC'),
        size: 15_387,
        stargazers_count: 3,
        forks: 4,
        default_branch: 'master',
        archived: true
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/asd',
      body: {
        name: 'asd',
        full_name: 'foo/asd',
        private: false,
        created_at: Time.parse('2024-07-05 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-27 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-20 20:22:51 UTC'),
        size: 25_741,
        stargazers_count: 9,
        forks: 12,
        default_branch: 'master',
        archived: false
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/bar/releases?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/qwe/releases?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/asd/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/git/trees/master?recursive=true',
      body: { sha: 'abc012340f', tree: [], truncated: false }
    )
    stub_github(
      'https://api.github.com/repos/foo/bar/git/trees/master?recursive=true',
      body: { sha: 'abc012341f', tree: [], truncated: false }
    )
    stub_github(
      'https://api.github.com/repos/foo/qwe/git/trees/master?recursive=true',
      body: { sha: 'abc012342f', tree: [], truncated: false }
    )
    stub_github(
      'https://api.github.com/repos/foo/asd/git/trees/master?recursive=true',
      body: { sha: 'abc012343f', tree: [], truncated: false }
    )
    stub_github('https://api.github.com/repos/foo/foo/contributors?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/bar/contributors?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/qwe/contributors?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/asd/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/foo%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/bar%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/qwe%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/asd%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it(
          'dimensions-of-terrain', fb,
          Judges::Options.new({ 'repositories' => 'foo/foo,foo/bar,foo/qwe,foo/asd' })
        )
        fb.query('(always)').each.first
      end
    end
  end

  def test_total_repositories_does_not_refetch_repos_unmask_repos_already_checked
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { full_name: 'foo/foo', archived: false })
    stub_github('https://api.github.com/repos/foo/bar', body: { full_name: 'foo/bar', archived: false })
    stub_github('https://api.github.com/repos/foo/qwe', body: { full_name: 'foo/qwe', archived: true })
    $fb = Factbase.new
    $global = {}
    $local = {}
    Jp.qoreset
    $judge = 'dimensions-of-terrain'
    $options = Judges::Options.new({ 'repositories' => 'foo/foo,foo/bar,foo/qwe' })
    $loog = Loog::NULL
    $epoch = Time.now
    $kickoff = Time.now
    load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_repositories.rb'))
    total_repositories($fb.insert)
    assert_requested(:get, 'https://api.github.com/repos/foo/foo', times: 1)
  end

  def test_total_releases_skips_non_array_response
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: {
        name: 'foo', full_name: 'foo/foo', private: false,
        created_at: Time.parse('2024-07-11 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-23 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-23 20:22:51 UTC'),
        size: 1, stargazers_count: 1, forks: 1, default_branch: 'master'
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/releases?per_page=100',
      body: { message: 'Not Found', documentation_url: 'https://docs.github.com/rest' }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/git/trees/master?recursive=true',
      body: { sha: 'abc', tree: [], truncated: false }
    )
    stub_github('https://api.github.com/repos/foo/foo/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/foo%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb)
        f = fb.query("(eq what 'dimensions-of-terrain')").each.first
        assert_equal(0, f.total_releases, 'a non-array releases response contributes to the release count')
      end
    end
  end

  def test_total_contributors_skips_non_array_response
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: {
        name: 'foo', full_name: 'foo/foo', private: false,
        created_at: Time.parse('2024-07-11 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-23 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-23 20:22:51 UTC'),
        size: 1, stargazers_count: 1, forks: 1, default_branch: 'master'
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/git/trees/master?recursive=true',
      body: { sha: 'abc', tree: [], truncated: false }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/contributors?per_page=100',
      body: { message: 'Not Found', documentation_url: 'https://docs.github.com/rest' }
    )
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/foo%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb)
        f = fb.query("(eq what 'dimensions-of-terrain')").each.first
        assert_nil(f['total_contributors'], 'a contributor count is recorded from a non-array response')
      end
    end
  end

  def test_dates_the_fact_by_today
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/yegor256/empty-repo', body: {
        name: 'empty-repo', full_name: 'yegor256/empty-repo', size: 0,
        stargazers_count: 0, forks: 0, default_branch: 'master', archived: false
      }
    )
    stub_github('https://api.github.com/repos/yegor256/empty-repo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/yegor256/empty-repo/git/trees/master?recursive=true',
      body: { sha: 'a', tree: [], truncated: false }
    )
    stub_github('https://api.github.com/repos/yegor256/empty-repo/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:yegor256/empty-repo%20author-date:%3E2024-08-30',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'repositories' => 'yegor256/empty-repo' }))
        f = fb.query("(eq what 'dimensions-of-terrain')").each.first
        assert_equal(
          Time.parse('2024-09-29 21:00:00 UTC'), f.when,
          'the fact of dimensions-of-terrain is dated by today'
        )
      end
    end
  end

  def test_total_releases
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      {
        body: '{"rate":{"remaining":222},"resources":{"search":{"remaining":30,"limit":30}}}',
        headers: { 'X-RateLimit-Remaining' => '222' }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: {
        name: 'foo',
        full_name: 'foo/foo',
        private: false,
        created_at: Time.parse('2024-07-11 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-23 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-23 20:22:51 UTC'),
        size: 19_366,
        stargazers_count: 1,
        forks: 1,
        default_branch: 'master'
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/releases?per_page=100',
      body: [
        { id: 50, tag_name: '0.0.9', draft: false, published_at: Time.parse('2024-08-22 21:00:00 UTC') },
        { id: 44, tag_name: '0.0.8', draft: false, published_at: Time.parse('2024-08-19 21:00:00 UTC') },
        { id: 32, tag_name: '0.0.7', draft: false, published_at: Time.parse('2024-08-15 21:00:00 UTC') },
        { id: 25, tag_name: '0.0.6', draft: false, published_at: Time.parse('2024-08-14 21:00:00 UTC') },
        { id: 18, tag_name: '0.0.5', draft: false, published_at: Time.parse('2024-08-12 21:00:00 UTC') },
        { id: 12, tag_name: '0.0.4', draft: true, published_at: Time.parse('2024-08-10 21:00:00 UTC') },
        { id: 5, tag_name: '0.0.3', draft: false, published_at: nil },
        { id: 3, tag_name: '0.0.2', draft: false, published_at: Time.parse('2024-08-03 21:00:00 UTC') },
        { id: 1, tag_name: '0.0.1', draft: false, published_at: Time.parse('2024-07-25 21:00:00 UTC') }
      ]
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/git/trees/master?recursive=true',
      body: { sha: 'abc012345f', tree: [], truncated: false }
    )
    stub_github('https://api.github.com/repos/foo/foo/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/foo%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb)
        f = fb.query("(eq what 'dimensions-of-terrain')").each.first
        assert_equal(8, f.total_releases, 'the release count does not match the list returned for foo/foo')
      end
    end
  end

  def test_sums_stars_across_repositories
    f = terrain_with_stars_and_forks
    assert_equal(20, f.total_stars, 'the star count does not equal the sum across repositories')
  end

  def test_sums_forks_across_repositories
    f = terrain_with_stars_and_forks
    assert_equal(15, f.total_forks, 'the fork count does not equal the sum across repositories')
  end

  def terrain_with_stars_and_forks
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      {
        body: '{"rate":{"remaining":222},"resources":{"search":{"remaining":30,"limit":30}}}',
        headers: { 'X-RateLimit-Remaining' => '222' }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: {
        name: 'foo',
        full_name: 'foo/foo',
        private: false,
        created_at: Time.parse('2024-07-11 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-23 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-23 20:22:51 UTC'),
        size: 19_366,
        stargazers_count: 12,
        forks: 8,
        default_branch: 'master'
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/bar',
      body: {
        name: 'bar',
        full_name: 'foo/bar',
        private: false,
        created_at: Time.parse('2024-07-08 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-22 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-22 20:22:51 UTC'),
        size: 20_065,
        stargazers_count: 8,
        forks: 7,
        default_branch: 'master'
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/bar/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/git/trees/master?recursive=true',
      body: { sha: 'abc012345f', tree: [], truncated: false }
    )
    stub_github(
      'https://api.github.com/repos/foo/bar/git/trees/master?recursive=true',
      body: { sha: 'abc012346f', tree: [], truncated: false }
    )
    stub_github('https://api.github.com/repos/foo/foo/contributors?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/bar/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/foo%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/bar%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'repositories' => 'foo/foo,foo/bar' }))
        fb.query("(eq what 'dimensions-of-terrain')").each.first
      end
    end
  end

  def test_records_the_issue_total_from_the_graph
    f = terrain_from_graph
    assert_equal(23, f.total_issues, 'the issue count differs from the graph result')
  end

  def test_records_the_pull_request_total_from_the_graph
    f = terrain_from_graph
    assert_equal(19, f.total_pulls, 'the pull request count differs from the graph result')
  end

  def terrain_from_graph
    WebMock.disable_net_connect!
    fb = Factbase.new
    load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'repositories' => 'foo/foo', 'testing' => true }))
    fb.query("(eq what 'dimensions-of-terrain')").each.first
  end

  def test_total_issues_skips_failing_graph_repo
    WebMock.disable_net_connect!
    rate_limit_up
    %w[bad good].each do |name|
      stub_github("https://api.github.com/repos/foo/#{name}", body: { full_name: "foo/#{name}", archived: false })
    end
    $judge = 'dimensions-of-terrain'
    $global = {}
    $local = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/bad,foo/good' })
    graph = Class.new(Fbe::Graph::Fake) do
      define_method(:total_issues_and_pulls) do |_owner, name|
        raise(GraphQL::Client::Error, 'GraphQL failed') if name == 'bad'
        { 'issues' => 7, 'pulls' => 5 }
      end
    end.new
    Fbe.stub(:github_graph, graph) do
      load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_issues.rb'))
      assert_equal(
        { total_issues: 7, total_pulls: 5 }, total_issues(nil),
        'a GraphQL failure changes the totals from the reachable repository'
      )
    end
  end

  def test_total_issues_skips_repo_on_fbe_error
    WebMock.disable_net_connect!
    rate_limit_up
    %w[bad good].each do |name|
      stub_github("https://api.github.com/repos/foo/#{name}", body: { full_name: "foo/#{name}", archived: false })
    end
    $judge = 'dimensions-of-terrain'
    $global = {}
    $local = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/bad,foo/good' })
    graph = Class.new(Fbe::Graph::Fake) do
      define_method(:total_issues_and_pulls) do |_owner, name|
        raise(Fbe::Error, 'GitHub GraphQL query failed') if name == 'bad'
        { 'issues' => 7, 'pulls' => 5 }
      end
    end.new
    Fbe.stub(:github_graph, graph) do
      load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_issues.rb'))
      assert_equal(
        { total_issues: 7, total_pulls: 5 }, total_issues(nil),
        'an Fbe error changes the totals from the reachable repository'
      )
    end
  end

  def test_total_issues_lets_unrescued_errors_propagate
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/bad', body: { full_name: 'foo/bad', archived: false })
    $judge = 'dimensions-of-terrain'
    $global = {}
    $local = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/bad' })
    unrescued = Class.new(StandardError)
    graph = Class.new(Fbe::Graph::Fake) do
      define_method(:total_issues_and_pulls) do |_owner, _name|
        raise(unrescued, 'not one of the transient errors the judge rescues')
      end
    end.new
    Fbe.stub(:github_graph, graph) do
      load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_issues.rb'))
      assert_raises(unrescued, 'an unexpected graph error is swallowed') { total_issues(nil) }
    end
  end

  def test_total_issues_does_not_rescue_octokit_unauthorized
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/bad', body: { full_name: 'foo/bad', archived: false })
    $judge = 'dimensions-of-terrain'
    $global = {}
    $local = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/bad' })
    graph = Class.new(Fbe::Graph::Fake) do
      define_method(:total_issues_and_pulls) do |_owner, _name|
        raise(
          Octokit::Unauthorized.new(method: :get, url: 'https://api.github.com', status: 401, body: 'bad credentials')
        )
      end
    end.new
    Fbe.stub(:github_graph, graph) do
      load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_issues.rb'))
      assert_raises(Octokit::Unauthorized, 'invalid GitHub credentials are silently ignored') { total_issues(nil) }
    end
  end

  def test_total_commits
    WebMock.disable_net_connect!
    fb = Factbase.new
    load_it(
      'dimensions-of-terrain', fb,
      Judges::Options.new({ 'repositories' => 'foo/foo,yegor256/empty-repo', 'testing' => true })
    )
    f = fb.query("(eq what 'dimensions-of-terrain')").each.first
    assert_equal(1484, f.total_commits, 'the commit total differs from the count returned by the graph')
  end

  def test_counts_a_repository_with_unknown_size
    f = terrain_with_unknown_repository_size
    assert_equal(2, f.total_repositories, 'a missing size excludes the repository from the repository count')
  end

  def test_skips_commits_from_a_repository_with_unknown_size
    f = terrain_with_unknown_repository_size
    assert_equal(0, f.total_commits, 'a repository of unknown size contributes commits')
  end

  def test_skips_files_from_a_repository_with_unknown_size
    f = terrain_with_unknown_repository_size
    assert_equal(0, f.total_files, 'a repository of unknown size contributes files')
  end

  def test_skips_contributors_from_a_repository_with_unknown_size
    f = terrain_with_unknown_repository_size
    assert_equal(0, f.total_contributors, 'a repository of unknown size contributes contributors')
  end

  def terrain_with_unknown_repository_size
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      {
        body: '{"rate":{"remaining":222},"resources":{"search":{"remaining":30,"limit":30}}}',
        headers: { 'X-RateLimit-Remaining' => '222' }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: {
        name: 'foo',
        full_name: 'foo/foo',
        private: false,
        created_at: Time.parse('2024-07-11 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-23 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-23 20:22:51 UTC'),
        size: 19_366,
        stargazers_count: 1,
        forks: 1,
        default_branch: 'master'
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/nil-size',
      body: {
        name: 'nil-size',
        full_name: 'foo/nil-size',
        private: false,
        created_at: Time.parse('2024-07-10 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-22 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-22 20:22:51 UTC'),
        size: nil,
        stargazers_count: 0,
        forks: 0,
        default_branch: 'master'
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/nil-size/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/git/trees/master?recursive=true',
      body: { sha: 'abc012345f', tree: [], truncated: false }
    )
    stub_github('https://api.github.com/repos/foo/foo/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/foo%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/nil-size%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    graph = Class.new(Fbe::Graph::Fake) do
      define_method(:total_commits) do |*_args, **_kwargs|
        [{ 'total_commits' => 0 }]
      end
    end.new
    Fbe.stub(:github_graph, graph) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'repositories' => 'foo/foo,foo/nil-size' }))
        fb.query("(eq what 'dimensions-of-terrain')").each.first
      end
    end
  end

  def test_records_a_terrain_fact_with_a_missing_default_branch
    f = terrain_with_missing_default_branch
    refute_nil(f, 'the missing default branch prevents recording a terrain fact')
  end

  def test_omits_the_commit_total_with_a_missing_default_branch
    f = terrain_with_missing_default_branch
    assert_nil(f['total_commits'], 'a commit count is recorded without a default branch')
  end

  def terrain_with_missing_default_branch
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/nobranch', body: {
        name: 'nobranch', full_name: 'foo/nobranch', size: 1,
        stargazers_count: 0, forks: 0, default_branch: nil, archived: false
      }
    )
    stub_github('https://api.github.com/repos/foo/nobranch/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/nobranch/git/trees/?recursive=true',
      status: 404, body: { message: 'Not Found' }
    )
    stub_github('https://api.github.com/repos/foo/nobranch/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/nobranch%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'repositories' => 'foo/nobranch' }))
        fb.query("(eq what 'dimensions-of-terrain')").each.first
      end
    end
  end

  def test_total_dimensions_skip_when_all_repositories_are_unscanned
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/yegor256/empty-repo', body: {
        name: 'empty-repo', full_name: 'yegor256/empty-repo', size: 0,
        stargazers_count: 0, forks: 0, default_branch: 'master', archived: false
      }
    )
    stub_github('https://api.github.com/repos/yegor256/empty-repo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/yegor256/empty-repo/git/trees/master?recursive=true',
      body: { sha: 'a', tree: [], truncated: false }
    )
    stub_github('https://api.github.com/repos/yegor256/empty-repo/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:yegor256/empty-repo%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'repositories' => 'yegor256/empty-repo' }))
        fact = fb.query("(eq what 'dimensions-of-terrain')").each.first
        refute_nil(fact, 'empty repositories prevent recording the terrain fact')
        assert_nil(fact['total_commits'], 'a commit count is recorded without scanning a repository')
        assert_nil(fact['total_files'], 'a file count is recorded without scanning a repository')
        assert_nil(fact['total_contributors'], 'a contributor count is recorded without scanning a repository')
      end
    end
  end

  def test_total_commits_skips_property_on_fbe_error
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/bad', body: {
        name: 'bad', full_name: 'foo/bad', size: 1,
        stargazers_count: 0, forks: 0, default_branch: 'master', archived: false
      }
    )
    $judge = 'dimensions-of-terrain'
    $global = {}
    $local = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/bad' })
    graph = Class.new(Fbe::Graph::Fake) do
      define_method(:total_commits) do |*_args, **_kwargs|
        raise(Fbe::Error, "Repository 'foo/bad' or branch 'master' not found")
      end
    end.new
    Fbe.stub(:github_graph, graph) do
      load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_commits.rb'))
      assert_equal({}, total_commits(nil), 'a failed graph query produces a commit count')
    end
  end

  def test_total_commits_skips_property_on_network_error
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/unreachable', body: {
        name: 'unreachable', full_name: 'foo/unreachable', size: 42,
        stargazers_count: 0, forks: 0, default_branch: 'main', archived: false
      }
    )
    $judge = 'dimensions-of-terrain'
    $global = {}
    $local = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/unreachable' })
    graph = Class.new(Fbe::Graph::Fake) do
      define_method(:total_commits) do |*_args, **_kwargs|
        raise(Net::ReadTimeout, 'api.github.com kept silent for 60 seconds')
      end
    end.new
    Fbe.stub(:github_graph, graph) do
      load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_commits.rb'))
      assert_equal({}, total_commits(nil), 'a network timeout produces a commit count')
    end
  end

  def test_total_commits_keeps_repos_counted_after_batch_failure
    WebMock.disable_net_connect!
    rate_limit_up
    seed = Random.new_seed
    count = Random.new(seed).rand(1..10_000)
    %w[alive broken].each do |name|
      stub_github(
        "https://api.github.com/repos/foo/#{name}", body: {
          name:, full_name: "foo/#{name}", size: 42,
          stargazers_count: 0, forks: 0, default_branch: 'master', archived: false
        }
      )
    end
    $judge = 'dimensions-of-terrain'
    $global = {}
    $local = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/alive,foo/broken' })
    graph = Class.new(Fbe::Graph::Fake) do
      define_method(:total_commits) do |owner = nil, name = nil, branch = nil, repos: nil|
        raise(Fbe::Error, 'Repository or branch not found') unless repos.nil?
        raise(Fbe::Error, "Repository '#{owner}/#{name}' or branch '#{branch}' not found") if name == 'broken'
        count
      end
    end.new
    Fbe.stub(:github_graph, graph) do
      load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_commits.rb'))
      assert_equal(
        { total_commits: count }, total_commits(nil),
        "commits of the reachable repository are not kept, seed: #{seed}"
      )
    end
  end

  def test_dont_write_total_commits_when_graph_breaks
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/broken', body: {
        name: 'broken', full_name: 'foo/broken', size: 3,
        stargazers_count: 0, forks: 0, default_branch: 'master', archived: false
      }
    )
    stub_github('https://api.github.com/repos/foo/broken/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/broken/git/trees/master?recursive=true',
      body: { sha: 'a', tree: [], truncated: false }
    )
    stub_github('https://api.github.com/repos/foo/broken/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/broken%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    graph = Class.new(Fbe::Graph::Fake) do
      define_method(:total_commits) do |*_args, **_kwargs|
        raise(Fbe::Error, "Repository 'foo/broken' or branch 'master' not found")
      end
    end.new
    fb = Factbase.new
    Fbe.stub(:github_graph, graph) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'repositories' => 'foo/broken' }))
        assert_nil(
          fb.query("(eq what 'dimensions-of-terrain')").each.first['total_commits'],
          'the terrain fact records a commit count after the graph fails'
        )
      end
    end
  end

  def test_total_files
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      {
        body: '{"rate":{"remaining":222},"resources":{"search":{"remaining":30,"limit":30}}}',
        headers: { 'X-RateLimit-Remaining' => '222' }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: {
        name: 'foo',
        full_name: 'foo/foo',
        private: false,
        created_at: Time.parse('2024-07-11 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-23 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-23 20:22:51 UTC'),
        size: 19_366,
        stargazers_count: 1,
        forks: 1,
        default_branch: 'master'
      }
    )
    stub_github(
      'https://api.github.com/repos/yegor256/empty-repo',
      body: {
        name: 'yegor256',
        full_name: 'yegor256/empty-repo',
        private: false,
        created_at: Time.parse('2024-07-10 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-22 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-22 20:22:51 UTC'),
        size: 0,
        stargazers_count: 0,
        forks: 0,
        default_branch: 'master'
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github('https://api.github.com/repos/yegor256/empty-repo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/git/trees/master?recursive=true',
      body: {
        sha: '492072971ad3c8644a191f',
        tree: [
          {
            path: '.github',
            mode: '040000',
            type: 'tree',
            sha: '438682e07e45ccbf9ca58f294a'
          },
          {
            path: '.github/workflows',
            mode: '040000',
            type: 'tree',
            sha: 'dea8a01c236530cc92a63c5774'
          },
          {
            path: '.github/workflows/actionlint.yml',
            mode: '100644',
            type: 'blob',
            sha: 'ffed2deef2383d6f685489b289',
            size: 1671
          },
          {
            path: '.github/workflows/copyrights.yml',
            mode: '100644',
            type: 'blob',
            sha: 'ab8357cfd94e0628676aff34cd',
            size: 1293
          },
          {
            path: '.github/workflows/zerocracy.yml',
            mode: '100644',
            type: 'blob',
            sha: '5c224c7742e5ebeeb176b90605',
            size: 2005
          },
          {
            path: '.gitignore',
            mode: '100644',
            type: 'blob',
            sha: '9383e7111a173b44baa0692775',
            size: 27
          },
          {
            path: '.rubocop.yml',
            mode: '100644',
            type: 'blob',
            sha: 'cb9b62eb1979589daa18142008',
            size: 1963
          },
          {
            path: 'README.md',
            mode: '100644',
            type: 'blob',
            sha: '8011ad43c37edbaf1969417b94',
            size: 4877
          },
          {
            path: 'Rakefile',
            mode: '100644',
            type: 'blob',
            sha: 'a0ac9bf2643d9f5392e1119301',
            size: 1805
          }
        ],
        truncated: false
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/foo%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:yegor256/empty-repo%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'repositories' => 'foo/foo,yegor256/empty-repo' }))
        f = fb.query("(eq what 'dimensions-of-terrain')").each.first
        assert_equal(7, f.total_files, 'the file count differs from the number of blobs in the trees')
      end
    end
  end

  def test_records_a_terrain_fact_with_a_missing_tree_key
    f = terrain_with_missing_tree_key
    refute_nil(f, 'a missing tree key prevents recording the terrain fact')
  end

  def test_counts_files_in_the_other_repository_with_a_missing_tree_key
    f = terrain_with_missing_tree_key
    assert_equal(1, f.total_files, 'a missing tree key changes the count from the other repository')
  end

  def terrain_with_missing_tree_key
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/good', body: {
        name: 'good', full_name: 'foo/good', size: 1,
        stargazers_count: 3, forks: 1, default_branch: 'master', archived: false
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/malformed', body: {
        name: 'malformed', full_name: 'foo/malformed', size: 1,
        stargazers_count: 0, forks: 0, default_branch: 'master', archived: false
      }
    )
    stub_github('https://api.github.com/repos/foo/good/releases?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/malformed/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/good/git/trees/master?recursive=true',
      body: {
        sha: 'a', tree: [
        { path: 'f.rb', mode: '100644', type: 'blob', sha: 'b', size: 1 }
      ], truncated: false
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/malformed/git/trees/master?recursive=true',
      body: { sha: 'a', truncated: false }
    )
    stub_github('https://api.github.com/repos/foo/good/contributors?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/malformed/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/good%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/malformed%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'repositories' => 'foo/good,foo/malformed' }))
        fb.query("(eq what 'dimensions-of-terrain')").each.first
      end
    end
  end

  def test_records_a_terrain_fact_with_a_truncated_tree
    f = terrain_with_truncated_tree
    refute_nil(f, 'a truncated tree prevents recording the terrain fact')
  end

  def test_omits_the_file_total_with_a_truncated_tree
    f = terrain_with_truncated_tree
    assert_nil(f['total_files'], 'a partial tree produces a file count')
  end

  def terrain_with_truncated_tree
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/big', body: {
        name: 'big', full_name: 'foo/big', size: 1,
        stargazers_count: 0, forks: 0, default_branch: 'master', archived: false
      }
    )
    stub_github('https://api.github.com/repos/foo/big/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/big/git/trees/master?recursive=true',
      body: {
        sha: 'a', tree: [
        { path: 'f.rb', mode: '100644', type: 'blob', sha: 'b', size: 1 }
      ], truncated: true
      }
    )
    stub_github('https://api.github.com/repos/foo/big/git/trees/a', body: { sha: 'a', tree: [], truncated: true })
    stub_github('https://api.github.com/repos/foo/big/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/big%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'repositories' => 'foo/big' }))
        fb.query("(eq what 'dimensions-of-terrain')").each.first
      end
    end
  end

  def test_total_contributors
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      {
        body: '{"rate":{"remaining":222},"resources":{"search":{"remaining":30,"limit":30}}}',
        headers: { 'X-RateLimit-Remaining' => '222' }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: {
        name: 'foo',
        full_name: 'foo/foo',
        private: false,
        created_at: Time.parse('2024-07-11 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-23 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-23 20:22:51 UTC'),
        size: 19_366,
        stargazers_count: 1,
        forks: 1,
        default_branch: 'master'
      }
    )
    stub_github(
      'https://api.github.com/repos/yegor256/empty-repo',
      body: {
        name: 'yegor256',
        full_name: 'yegor256/empty-repo',
        private: false,
        created_at: Time.parse('2024-07-10 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-22 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-22 20:22:51 UTC'),
        size: 0,
        stargazers_count: 0,
        forks: 0,
        default_branch: 'master'
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github('https://api.github.com/repos/yegor256/empty-repo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/git/trees/master?recursive=true',
      body: { sha: 'abc012345f', tree: [], truncated: false }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/contributors?per_page=100',
      body: [
        { login: 'yegor256', id: 526_301, type: 'User', contributions: 500 },
        { login: 'renovate[bot]', id: 29_139_614, type: 'Bot', contributions: 320 },
        { login: 'user1', id: 2_476_362, type: 'User', contributions: 120 },
        { login: 'rultor', id: 8_086_956, type: 'Bot', contributions: 87 },
        { login: 'user2', id: 1_455_229, type: 'User', contributions: 65 },
        { login: 'user3', id: 3_411_938, type: 'User', contributions: 45 },
        { login: 'bot1', id: 4_122_600, type: 'Bot', contributions: 40 },
        { login: 'user4', id: 2_117_778, type: 'User', contributions: 32 },
        { login: 'user5', id: 5_427_638, type: 'User', contributions: 25 },
        { login: 'user6', id: 2_648_875, type: 'User', contributions: 10 },
        { login: 'user7', id: 7_125_293, type: 'User', contributions: 1 },
        { login: 'bot2', id: 4_199_655, type: 'Bot', contributions: 1 }
      ]
    )
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/foo%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:yegor256/empty-repo%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'repositories' => 'foo/foo,yegor256/empty-repo' }))
        f = fb.query("(eq what 'dimensions-of-terrain')").each.first
        assert_equal(12, f.total_contributors, 'the contributor total differs from the number of unique GitHub IDs')
      end
    end
  end

  def test_total_contributors_skips_entries_without_id
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: {
        name: 'foo', full_name: 'foo/foo', private: false,
        created_at: Time.parse('2024-07-11 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-23 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-23 20:22:51 UTC'),
        size: 1, stargazers_count: 1, forks: 1, default_branch: 'master'
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/git/trees/master?recursive=true',
      body: { sha: 'abc', tree: [], truncated: false }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/contributors?per_page=100',
      body: [
        { login: 'user1', id: 2_476_362, type: 'User', contributions: 120 },
        { login: 'ghost', type: 'User', contributions: 1 }
      ]
    )
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/foo%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb)
        f = fb.query("(eq what 'dimensions-of-terrain')").each.first
        assert_equal(1, f.total_contributors, 'a contributor without a GitHub ID increases the total')
      end
    end
  end

  def test_excludes_commits_after_the_measurement_time
    load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_active_contributors.rb'))
    fact = Factbase.new.insert
    fact.when = Time.iso8601('2026-10-02T12:00:00Z')
    inside = { author: { id: 101 }, commit: { author: { date: '2026-09-20T12:00:00Z' } } }
    boundary = { author: { id: 303 }, commit: { author: { date: fact.when } } }
    after = { author: { id: 202 }, commit: { author: { date: '2026-10-02T12:00:01Z' } } }
    Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
      [[after], [inside, after], [inside, inside, boundary, after]].zip([0, 1, 2]).each do |commits, expected|
        Jp.stub(:qosearch, { items: commits }) do
          assert_equal(
            expected, total_active_contributors(fact)[:total_active_contributors],
            'the active contributor count includes a duplicate or a commit outside the measurement window'
          )
        end
      end
    end
  end

  def test_total_active_contributors
    require_relative('../../lib/qos_search')
    Jp.qoreset
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      {
        body: '{"rate":{"remaining":222},"resources":{"search":{"remaining":30,"limit":30}}}',
        headers: { 'X-RateLimit-Remaining' => '222' }
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo',
      body: {
        name: 'foo',
        full_name: 'foo/foo',
        private: false,
        created_at: Time.parse('2024-07-11 20:35:25 UTC'),
        updated_at: Time.parse('2024-09-23 07:23:36 UTC'),
        pushed_at: Time.parse('2024-09-23 20:22:51 UTC'),
        size: 19_366,
        stargazers_count: 1,
        forks: 1,
        default_branch: 'master'
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/git/trees/master?recursive=true',
      body: { sha: 'abc012345f', tree: [], truncated: false }
    )
    stub_github('https://api.github.com/repos/foo/foo/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/foo%20author-date:%3E2024-08-30T21:00:00Z',
      body: {
        total_count: 7,
        incomplete_results: false,
        items: [
          {
            commit: {
              author: { name: 'Yegor', email: 'yegor@gmail.com', date: Time.parse('2024-09-15 12:23:25 UTC') },
              committer: { name: 'Yegor', email: 'yegor@gmail.com', date: Time.parse('2024-09-15 12:23:25 UTC') },
              message: 'Some text',
              tree: { sha: '6e04579960bf67610d' },
              comment_count: 0
            },
            author: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
            committer: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
            parents: [{ sha: '60cff20bdb66' }],
            repository: {
              id: 799_177_290, name: 'judges-action', full_name: 'zerocracy/judges-action',
              owner: { login: 'zerocracy', id: 24_234_201, type: 'Organization', site_admin: false }
            }
          },
          {
            commit: {
              author: { name: 'Yegor', email: 'yegor2@gmail.com', date: Time.parse('2024-09-14 12:23:25 UTC') },
              committer: { name: 'Yegor', email: 'yegor2@gmail.com', date: Time.parse('2024-09-14 12:23:25 UTC') },
              message: 'Some text 2',
              tree: { sha: 'defa18e4e2250987' },
              comment_count: 0
            },
            author: { login: 'yegor257', id: 526_302, type: 'User', site_admin: false },
            committer: { login: 'yegor257', id: 526_302, type: 'User', site_admin: false },
            parents: [{ sha: 'a04c15bb34fddbba' }],
            repository: {
              id: 799_177_290, name: 'judges-action', full_name: 'zerocracy/judges-action',
              owner: { login: 'zerocracy', id: 24_234_201, type: 'Organization', site_admin: false }
            }
          },
          {
            commit: {
              author: { name: 'Yegor', email: 'yegor3@gmail.com', date: Time.parse('2024-09-13 12:23:25 UTC') },
              committer: { name: 'Yegor', email: 'yegor3@gmail.com', date: Time.parse('2024-09-13 12:23:25 UTC') },
              message: 'Some text 3',
              tree: { sha: 'bb7277441139739b902a' },
              comment_count: 0
            },
            author: { login: 'yegor258', id: 526_303, type: 'User', site_admin: false },
            committer: { login: 'yegor258', id: 526_303, type: 'User', site_admin: false },
            parents: [{ sha: '18db84d469bb727' }],
            repository: {
              id: 799_177_290, name: 'judges-action', full_name: 'zerocracy/judges-action',
              owner: { login: 'zerocracy', id: 24_234_201, type: 'Organization', site_admin: false }
            }
          },
          {
            commit: {
              author: { name: 'Yegor', email: 'yegor4@gmail.com', date: Time.parse('2024-09-12 12:23:25 UTC') },
              committer: { name: 'Yegor', email: 'yegor4@gmail.com', date: Time.parse('2024-09-12 12:23:25 UTC') },
              message: 'Some text 4',
              tree: { sha: '139739b902abb7277441' },
              comment_count: 0
            },
            author: { login: 'yegor259', id: 526_304, type: 'User', site_admin: false },
            committer: { login: 'yegor259', id: 526_304, type: 'User', site_admin: false },
            parents: [{ sha: '469bb72718db84d' }],
            repository: {
              id: 799_177_290, name: 'judges-action', full_name: 'zerocracy/judges-action',
              owner: { login: 'zerocracy', id: 24_234_201, type: 'Organization', site_admin: false }
            }
          },
          {
            commit: {
              author: { name: 'Yegor', email: 'yegor4@gmail.com', date: Time.parse('2024-09-11 12:23:25 UTC') },
              committer: { name: 'Yegor', email: 'yegor4@gmail.com', date: Time.parse('2024-09-11 12:23:25 UTC') },
              message: 'Some text 5',
              tree: { sha: '739b902abb7277441139' },
              comment_count: 0
            },
            author: { login: 'yegor259', id: 526_304, type: 'User', site_admin: false },
            committer: { login: 'yegor259', id: 526_304, type: 'User', site_admin: false },
            parents: [{ sha: 'bb72718db84d469' }],
            repository: {
              id: 799_177_290, name: 'judges-action', full_name: 'zerocracy/judges-action',
              owner: { login: 'zerocracy', id: 24_234_201, type: 'Organization', site_admin: false }
            }
          },
          {
            commit: {
              author: { name: 'Yegor', email: 'yegor4@gmail.com', date: Time.parse('2024-09-10 12:23:25 UTC') },
              committer: { name: 'Yegor', email: 'yegor4@gmail.com', date: Time.parse('2024-09-10 12:23:25 UTC') },
              message: 'Some text 6',
              tree: { sha: '02abb7277441139739b9' },
              comment_count: 0
            },
            committer: { login: 'yegor259', id: 526_304, type: 'User', site_admin: false },
            parents: [{ sha: '718db84d469bb72' }],
            repository: {
              id: 799_177_290, name: 'judges-action', full_name: 'zerocracy/judges-action',
              owner: { login: 'zerocracy', id: 24_234_201, type: 'Organization', site_admin: false }
            }
          },
          {
            commit: {
              author: { name: 'Yegor', email: 'yegor5@gmail.com', date: Time.parse('2024-09-09 12:23:25 UTC') },
              committer: { name: 'Yegor', email: 'yegor5@gmail.com', date: Time.parse('2024-09-09 12:23:25 UTC') },
              message: 'Some text 7',
              tree: { sha: '11384739b902abb727744' },
              comment_count: 0
            },
            author: { login: 'yegor260', id: 526_305, type: 'User', site_admin: false },
            committer: { login: 'yegor260', id: 526_305, type: 'User', site_admin: false },
            parents: [{ sha: '69bb72718db8' }],
            repository: {
              id: 799_177_290, name: 'judges-action', full_name: 'zerocracy/judges-action',
              owner: { login: 'zerocracy', id: 24_234_201, type: 'Organization', site_admin: false }
            }
          }
        ]
      }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb)
        f = fb.query("(eq what 'dimensions-of-terrain')").each.first
        assert_equal(
          5, f.total_active_contributors,
          'the active contributor total differs from the distinct authors in the window'
        )
      end
    end
  end

  def test_records_a_terrain_fact_when_releases_are_not_found
    f = terrain_with_missing_releases
    refute_nil(f, 'a missing releases endpoint prevents recording the terrain fact')
  end

  def test_skips_releases_from_a_missing_endpoint
    f = terrain_with_missing_releases
    assert_equal(0, f.total_releases, 'a missing releases endpoint contributes to the release count')
  end

  def terrain_with_missing_releases
    WebMock.disable_net_connect!
    rate_limit_up
    good = {
      name: 'good', full_name: 'foo/good', size: 1,
      stargazers_count: 3, forks: 1, default_branch: 'master', archived: false
    }
    bad = {
      name: 'bad', full_name: 'foo/bad', size: 1,
      stargazers_count: 0, forks: 0, default_branch: 'master', archived: false
    }
    stub_github('https://api.github.com/repos/foo/good', body: good)
    stub_github('https://api.github.com/repos/foo/bad', body: bad)
    stub_github('https://api.github.com/repos/foo/good/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/bad/releases?per_page=100',
      status: 404, body: { message: 'Not Found' }
    )
    stub_github(
      'https://api.github.com/repos/foo/good/git/trees/master?recursive=true',
      body: { sha: 'a', tree: [], truncated: false }
    )
    stub_github(
      'https://api.github.com/repos/foo/bad/git/trees/master?recursive=true',
      body: { sha: 'b', tree: [], truncated: false }
    )
    stub_github('https://api.github.com/repos/foo/good/contributors?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/bad/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/good%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/bad%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'repositories' => 'foo/good,foo/bad' }))
        fb.query("(eq what 'dimensions-of-terrain')").each.first
      end
    end
  end

  def test_records_a_terrain_fact_with_a_forbidden_tree
    f = terrain_with_forbidden_tree
    refute_nil(f, 'a forbidden tree prevents recording the terrain fact')
  end

  def test_counts_files_in_the_readable_repository_with_a_forbidden_tree
    f = terrain_with_forbidden_tree
    assert_equal(1, f.total_files, 'a forbidden tree changes the count from the readable repository')
  end

  def terrain_with_forbidden_tree
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github(
      'https://api.github.com/repos/foo/good', body: {
        name: 'good', full_name: 'foo/good', size: 1,
        stargazers_count: 3, forks: 1, default_branch: 'master', archived: false
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/bad', body: {
        name: 'bad', full_name: 'foo/bad', size: 1,
        stargazers_count: 0, forks: 0, default_branch: 'master', archived: false
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/bad/git/trees/master?recursive=true',
      status: 403, body: { message: 'Forbidden' }
    )
    stub_github('https://api.github.com/repos/foo/good/releases?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/bad/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/good/git/trees/master?recursive=true',
      body: {
        sha: 'a', tree: [
        { path: 'f.rb', mode: '100644', type: 'blob', sha: 'b', size: 1 }
      ], truncated: false
      }
    )
    stub_github('https://api.github.com/repos/foo/good/contributors?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/bad/contributors?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/good%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/bad%20author-date:%3E2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      Time.stub(:now, Time.parse('2024-09-29 21:00:00 UTC')) do
        load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'repositories' => 'foo/good,foo/bad' }))
        fb.query("(eq what 'dimensions-of-terrain')").each.first
      end
    end
  end

  def test_total_releases_stops_scanning_when_rate_limit_exhausted
    rackenv = ENV.fetch('RACK_ENV', nil)
    ENV['RACK_ENV'] = 'test'
    WebMock.disable_net_connect!
    rate_limit_up
    stubs =
      %w[alpha beta].map do |name|
        stub_github("https://api.github.com/repos/foo/#{name}", body: { full_name: "foo/#{name}", archived: false })
        stub_request(:get, %r{^https://api\.github\.com/repos/foo/#{name}/releases}).to_return(
          status: 403,
          body: { message: 'API rate limit exceeded for installation ID 1' }.to_json,
          headers: { 'Content-Type': 'application/json', 'X-RateLimit-Remaining' => '999' }
        )
      end
    $judge = 'dimensions-of-terrain'
    $global = {}
    $local = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/alpha,foo/beta' })
    load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_releases.rb'))
    total_releases(nil)
    assert_equal(
      1, stubs.count { |stub| WebMock::RequestRegistry.instance.times_executed(stub.request_pattern).positive? },
      'an exhausted rate limit must stop the scan, not send the judge on to the next repository'
    )
  ensure
    rackenv.nil? ? ENV.delete('RACK_ENV') : ENV['RACK_ENV'] = rackenv
  end

  def test_records_a_terrain_fact_after_quota_exhaustion
    f = terrain_after_quota_exhaustion
    refute_nil(f, 'exhausting the quota prevents recording the terrain fact')
  end

  def test_omits_total_commits_after_quota_exhaustion
    f = terrain_after_quota_exhaustion
    assert_nil(f['total_commits'], 'the fact records commits after the quota is exhausted')
  end

  def test_omits_total_releases_after_quota_exhaustion
    f = terrain_after_quota_exhaustion
    assert_nil(f['total_releases'], 'the fact records releases after the quota is exhausted')
  end

  def test_omits_total_contributors_after_quota_exhaustion
    f = terrain_after_quota_exhaustion
    assert_nil(f['total_contributors'], 'the fact records contributors after the quota is exhausted')
  end

  def test_omits_total_active_contributors_after_quota_exhaustion
    f = terrain_after_quota_exhaustion
    assert_nil(f['total_active_contributors'], 'the fact records active contributors after the quota is exhausted')
  end

  def test_omits_total_repositories_after_quota_exhaustion
    f = terrain_after_quota_exhaustion
    assert_nil(f['total_repositories'], 'the fact records repositories after the quota is exhausted')
  end

  def test_omits_total_files_after_quota_exhaustion
    f = terrain_after_quota_exhaustion
    assert_nil(f['total_files'], 'the fact records files after the quota is exhausted')
  end

  def test_omits_total_issues_after_quota_exhaustion
    f = terrain_after_quota_exhaustion
    assert_nil(f['total_issues'], 'the fact records issues after the quota is exhausted')
  end

  def test_omits_total_pulls_after_quota_exhaustion
    f = terrain_after_quota_exhaustion
    assert_nil(f['total_pulls'], 'the fact records pulls after the quota is exhausted')
  end

  def test_omits_total_forks_after_quota_exhaustion
    f = terrain_after_quota_exhaustion
    assert_nil(f['total_forks'], 'the fact records forks after the quota is exhausted')
  end

  def test_omits_total_stars_after_quota_exhaustion
    f = terrain_after_quota_exhaustion
    assert_nil(f['total_stars'], 'the fact records stars after the quota is exhausted')
  end

  def terrain_after_quota_exhaustion
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      {
        body: '{"rate":{"remaining":90},"resources":{"search":{"remaining":30,"limit":30}}}',
        headers: { 'X-RateLimit-Remaining' => '90' }
      }
    )
    fb = Factbase.new
    Fbe.stub(:github_graph, Fbe::Graph::Fake.new) do
      load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'repositories' => 'foo/foo' }))
      fb.query("(eq what 'dimensions-of-terrain')").each.first
    end
  end

  def test_dont_count_active_contributors_when_search_breaks
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000, limit: 1000 } }.to_json,
      headers: { 'Content-Type': 'application/json', 'X-RateLimit-Remaining' => '999' }
    )
    $global = {}
    $local = {}
    $judge = 'dimensions-of-terrain'
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    $loog = Loog::NULL
    $epoch = Time.now
    $kickoff = Time.now
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo', archived: false })
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/foo%20author-date:%3E2024-08-30T21:00:00Z',
      status: 500, body: { message: 'Internal server error' }
    )
    load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_active_contributors.rb'))
    Jp.qoreset
    Factbase.new.insert.then do |f|
      f.what = 'dimensions-of-terrain'
      f.when = Time.parse('2024-09-29 21:00:00 UTC')
      assert_equal({}, total_active_contributors(f), 'active contributors are counted while the search is broken')
    end
  end

  def test_dont_count_active_contributors_when_one_repo_search_fails
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000, limit: 1000 } }.to_json,
      headers: { 'Content-Type': 'application/json', 'X-RateLimit-Remaining' => '999' }
    )
    $global = {}
    $local = {}
    $judge = 'dimensions-of-terrain'
    $options = Judges::Options.new({ 'repositories' => 'foo/first,foo/second' })
    $loog = Loog::NULL
    $epoch = Time.now
    $kickoff = Time.now
    stub_github('https://api.github.com/repos/foo/first', body: { id: 42, full_name: 'foo/first', archived: false })
    stub_github('https://api.github.com/repos/foo/second', body: { id: 43, full_name: 'foo/second', archived: false })
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/first%20author-date:%3E2024-08-30T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [{ author: { login: 'yegor256', id: 526_301, type: 'User' } }]
      }
    )
    stub_github(
      'https://api.github.com/search/commits?per_page=100&q=repo:foo/second%20author-date:%3E2024-08-30T21:00:00Z',
      status: 500, body: { message: 'Internal server error' }
    )
    load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_active_contributors.rb'))
    Jp.qoreset
    Factbase.new.insert.then do |f|
      f.what = 'dimensions-of-terrain'
      f.when = Time.parse('2024-09-29 21:00:00 UTC')
      assert_equal({}, total_active_contributors(f), 'a partial count is saved when one repository search fails')
    end
  end

  def test_counts_active_contributor_from_first_day_of_window
    seed = Random.new_seed
    author = Random.new(seed).rand(1..999_999)
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000, limit: 1000 } }.to_json,
      headers: { 'Content-Type': 'application/json', 'X-RateLimit-Remaining' => '999' }
    )
    $global = {}
    $local = {}
    $judge = 'dimensions-of-terrain'
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    $loog = Loog::NULL
    $epoch = Time.now
    $kickoff = Time.now
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo', archived: false })
    stub_request(:get, %r{https://api\.github\.com/search/commits}).to_return do |req|
      bound = URI.decode_www_form(req.uri.query).to_h['q'][/author-date:>(\S+)/, 1]
      after = bound.include?('T') ? Time.parse(bound) : Time.parse("#{bound}T23:59:59Z")
      items = Time.parse('2026-09-08T12:00:00Z') > after ? [{ author: { login: 'żółw', id: author } }] : []
      {
        body: { total_count: items.size, incomplete_results: false, items: }.to_json,
        headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '999' }
      }
    end
    load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_active_contributors.rb'))
    Jp.qoreset
    Factbase.new.insert.then do |f|
      f.what = 'dimensions-of-terrain'
      f.when = Time.parse('2026-10-08T00:00:00Z')
      assert_equal(
        { total_active_contributors: 1 }, total_active_contributors(f),
        "the contributor ##{author} active on the first day of the window is not counted, seed #{seed}"
      )
    end
  end
end
