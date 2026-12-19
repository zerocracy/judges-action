# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'json'
require 'judges/options'
require 'loog'
require_relative '../test__helper'

class TestQualityOfService < Jp::Test
  using SmartFactbase

  def test_runs_when_run_duration_ms_is_nil
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_request(:get, 'https://api.github.com/user/42').to_return(
      body: { id: 42, login: 'torvalds' }.to_json, headers: {
        'Content-Type': 'application/json',
        'X-RateLimit-Remaining' => '999'
      }
    )
    stub_request(:get, 'https://api.github.com/repos/foo/foo').to_return(
      body: { id: 42, full_name: 'foo/foo', default_branch: 'master', open_issues: 0 }.to_json, headers: {
        'Content-Type': 'application/json',
        'X-RateLimit-Remaining' => '999'
      }
    )
    stub_request(:get, 'https://api.github.com/repos/foo/foo/actions/runs?created=2024-07-11T21:00:00Z..2024-08-12T21:00:00Z&per_page=100').to_return(
      status: 200,
      body: { workflow_runs: [{ id: 1, run_started_at: Time.now - rand(10_000) }] }.to_json,
      headers: {
        'Content-Type': 'application/json',
        'X-RateLimit-Remaining' => '999'
      }
    )
    stub_request(:get, 'https://api.github.com/repos/foo/foo/actions/runs/1/timing').to_return(
      status: 200,
      body: {}.to_json,
      headers: {
        'Content-Type': 'application/json',
        'X-RateLimit-Remaining' => '999'
      }
    )
    stub_request(:get, 'https://api.github.com/repos/foo/foo/releases?per_page=100').to_return(
      status: 200,
      body: [{ id: 1, published_at: Time.now.to_s }].to_json,
      headers: {
        'Content-Type': 'application/json',
        'X-RateLimit-Remaining' => '999'
      }
    )
    stub_request(
      :get,
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-07-11T21:00:00Z..2024-08-12T21:00:00Z'
    ).to_return(
      status: 200,
      body: { total_count: 1, items: [] }.to_json,
      headers: {
        'Content-Type': 'application/json',
        'X-RateLimit-Remaining' => '999'
      }
    )
    (Date.parse('2024-07-15')..Date.parse('2024-08-12')).each do |date|
      stub_github(
        'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
        "q=repo:foo/foo%20type:issue%20created:*..#{date}%20(closed:%3E=#{date}%20OR%20state:open)",
        body: { total_count: 0, items: [] }
      )
    end
    stub_request(
      :get,
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-07-11T21:00:00Z..2024-08-12T21:00:00Z'
    ).to_return(
      status: 200,
      body: { total_count: 1, items: [] }.to_json,
      headers: {
        'Content-Type': 'application/json'
      }
    )
    stub_request(
      :get,
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-07-11'
    ).to_return(
      status: 200,
      body: { total_count: 1, items: [] }.to_json,
      headers: {
        'Content-Type': 'application/json'
      }
    )
    stub_request(
      :get,
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:2024-07-11T21:00:00Z..2024-08-12T21:00:00Z'
    ).to_return(
      status: 200,
      body: { total_count: 1, items: [] }.to_json,
      headers: {
        'Content-Type': 'application/json',
        'X-RateLimit-Remaining' => '999'
      }
    )
    stub_request(
      :get,
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:%3E2024-07-11'
    ).to_return(
      status: 200,
      body: { total_count: 1, items: [] }.to_json,
      headers: {
        'Content-Type': 'application/json',
        'X-RateLimit-Remaining' => '999'
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-07-11T21:00:00Z..2024-08-12T20:59:59Z',
      body: {
        total_count: 1, incomplete_results: false, items: [
          {
            id: 50, number: 12, title: 'Awesome 12',
            pull_request: { merged_at: Time.parse('2024-08-23 18:30:00 UTC') }
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-07-11T21:00:00Z..2024-08-12T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false, items: [
          {
            id: 50, number: 12, title: 'Awesome 12',
            pull_request: { merged_at: Time.parse('2024-08-23 18:30:00 UTC') }
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12',
      body: { id: 50, number: 12, additions: 12, deletions: 5, changed_files: 3 }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20created:%3E2024-08-02',
      body: {
        total_count: 1, incomplete_results: false,
        items: [{ id: 50, number: 12, title: 'Awesome 12', created_at: Time.parse('2024-08-20 22:00:00 UTC') }]
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12/reviews?per_page=100',
      body: [{ id: 22_449_326, submitted_at: Time.parse('2024-08-21 22:00:00 UTC') }]
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12/reviews?per_page=100',
      body: [{ id: 22_449_326, submitted_at: Time.parse('2024-07-21 22:00:00 UTC') }]
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/12/comments?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:issue%20created:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-07-11T21:00:00Z..2024-08-12T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    Time.stub(:now, Time.parse('2024-08-12 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
    end
  end

  def test_some_release_hocs_size_and_commits_size
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_build_repository
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-08-02T21:00:00Z..2024-08-09T21:00:00Z&per_page=100',
      body: { total_count: 0, workflow_runs: [] }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/releases?per_page=100',
      body: [
        {
          id: 173_480,
          author: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
          tag_name: '0.0.6', target_commitish: 'master',
          name: 'Release 6', draft: false, prerelease: false,
          created_at: Time.parse('2024-08-15 07:30:14 UTC'),
          published_at: Time.parse('2024-08-15 07:30:40 UTC'),
          assets: [], body: 'Some description', mentions_count: 4
        },
        {
          id: 173_470,
          author: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
          tag_name: '0.0.5', target_commitish: 'master',
          name: 'Release 5', draft: false, prerelease: false,
          created_at: Time.parse('2024-08-06 07:30:14 UTC'),
          published_at: Time.parse('2024-08-06 07:30:40 UTC'),
          assets: [], body: 'Some description', mentions_count: 4
        },
        {
          id: 173_465,
          author: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
          tag_name: '0.0.nil', target_commitish: 'master',
          name: 'Draft Release', draft: true, prerelease: false,
          created_at: Time.parse('2024-08-06 00:30:14 UTC'),
          published_at: nil,
          assets: [], body: 'Some description', mentions_count: 4
        },
        {
          id: 173_460,
          author: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
          tag_name: '0.0.4', target_commitish: 'master',
          name: 'Release 4', draft: false, prerelease: false,
          created_at: Time.parse('2024-08-05 21:30:14 UTC'),
          published_at: Time.parse('2024-08-05 21:30:40 UTC'),
          assets: [], body: 'Some description', mentions_count: 4
        },
        {
          id: 173_457,
          author: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
          tag_name: '0.0.3', target_commitish: 'master',
          name: 'Release 3', draft: false, prerelease: false,
          created_at: Time.parse('2024-08-05 15:30:14 UTC'),
          published_at: Time.parse('2024-08-05 15:30:40 UTC'),
          assets: [], body: 'Some description', mentions_count: 4
        },
        {
          id: 173_450,
          author: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
          tag_name: '0.0.2', target_commitish: 'master',
          name: 'Release 2', draft: false, prerelease: false,
          created_at: Time.parse('2024-08-04 21:30:14 UTC'),
          published_at: Time.parse('2024-08-04 21:30:40 UTC'),
          assets: [], body: 'Some description', mentions_count: 4
        },
        {
          id: 173_440,
          author: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
          tag_name: '0.0.1', target_commitish: 'master',
          name: 'Release 1', draft: false, prerelease: false,
          created_at: Time.parse('2024-08-01 16:30:14 UTC'),
          published_at: Time.parse('2024-08-01 16:30:40 UTC'),
          assets: [], body: 'Some description', mentions_count: 4
        }
      ]
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/compare/0.0.1...0.0.2?per_page=100',
      body: {
        total_commits: 3, commits: [{ sha: 'ee04386901692ab0' }],
        files: [
          {
            sha: '9e100c7246c0cc9',
            filename: 'file.txt',
            status: 'modified',
            additions: 10,
            deletions: 10,
            changes: 5,
            patch: '@@ -24,7 +24,7 @@ text ...'
          },
          {
            sha: 'f97818271059e5455',
            filename: 'file2.txt',
            status: 'modified',
            additions: 15,
            deletions: 17,
            changes: 6,
            patch: '@@ -25,7 +25,7 @@ text ...'
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/compare/0.0.2...0.0.3?per_page=100',
      body: {
        total_commits: 1, commits: [{ sha: 'ee04386901692ab0' }],
        files: [
          {
            sha: '9e100c7246c0cc9',
            filename: 'file.txt',
            status: 'modified',
            additions: 10,
            deletions: 10,
            changes: 20,
            patch: '@@ -24,7 +24,7 @@ text ...'
          },
          {
            sha: 'f97818271059e5455',
            filename: 'file2.txt',
            status: 'modified',
            additions: 15,
            deletions: 17,
            changes: 32,
            patch: '@@ -25,7 +25,7 @@ text ...'
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/compare/0.0.3...0.0.4?per_page=100',
      body: {
        total_commits: 2, commits: [{ sha: 'ee04386901692ab1' }, { sha: 'ee04386901692ab2' }],
        files: [
          {
            sha: '9e100c7246c0cc9',
            filename: 'file.txt',
            status: 'modified',
            additions: 7,
            deletions: 1,
            changes: 8,
            patch: '@@ -24,7 +24,7 @@ text ...'
          },
          {
            sha: 'f97818271059e5455',
            filename: 'file2.txt',
            status: 'modified',
            additions: 6,
            deletions: 10,
            changes: 16,
            patch: '@@ -25,7 +25,7 @@ text ...'
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/compare/0.0.4...0.0.5?per_page=100',
      body: {
        total_commits: 4,
        commits: [
          { sha: 'ea04386901692ab1' },
          { sha: 'eb04386901692ab2' },
          { sha: 'ec04386901692ab1' },
          { sha: 'ed04386901692ab2' }
        ],
        files: [
          {
            sha: '9e100c7246c0cc9',
            filename: 'file.txt',
            status: 'modified',
            additions: 50,
            deletions: 49,
            changes: 99,
            patch: '@@ -24,7 +24,7 @@ text ...'
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    (Date.parse('2024-08-02')..Date.parse('2024-08-09')).each do |date|
      stub_github(
        'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
        "q=repo:foo/foo%20type:issue%20created:*..#{date}%20(closed:%3E=#{date}%20OR%20state:open)",
        body: { total_count: 0, items: [] }
      )
    end
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T20:59:59Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'quality'
    f.qos_days = 7
    f.qos_interval = 3
    Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      f = fb.query('(eq what "quality-of-service")').each.first
      assert_equal(Time.parse('2024-08-02 21:00:00 UTC'), f.since)
      assert_equal(Time.parse('2024-08-09 21:00:00 UTC'), f.when)
      assert_equal([64_800, 21_600, 36_000], f['some_release_interval'])
      assert_equal([11, 52, 24, 99], f['some_release_hoc_size'])
      assert_equal([3, 1, 2, 4], f['some_release_commits_size'])
    end
  end

  def test_release_window_quota_after_one_comparison_leaves_both_metrics_for_retry
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_release_hoc_size.rb'))
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { false }
    octo.define_singleton_method(:releases) do |_repo|
      [3, 2, 1].map { |v| { tag_name: "v#{v}", published_at: Time.utc(2025, 1, v) } }
    end
    available = 1
    octo.define_singleton_method(:compare) do |_repo, _first, _last|
      raise(Fbe::OffQuota, 'core quota exhausted') if available.zero?
      available -= 1
      { files: [{ changes: 7 }], total_commits: 2 }
    end
    fact = Struct.new(:since, :when).new(Time.utc(2025, 1, 2), Time.utc(2025, 1, 4))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        assert_empty(some_release_hoc_size(fact))
        available = 2
        assert_equal({ some_release_hoc_size: [7, 7], some_release_commits_size: [2, 2] }, some_release_hoc_size(fact))
      end
    end
  end

  def test_some_release_hoc_size_stops_at_first_release_older_than_window
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_release_hoc_size.rb'))
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { |**| false }
    octo.define_singleton_method(:releases) do |_repo|
      [
        { tag_name: 'v7', published_at: nil },
        { tag_name: 'v6', published_at: Time.parse('2024-09-05 00:00:00 UTC') },
        { tag_name: 'v5', published_at: Time.parse('2024-08-28 00:00:00 UTC') },
        { tag_name: 'v4', published_at: Time.parse('2024-08-18 00:00:00 UTC') },
        { tag_name: 'v3', published_at: Time.parse('2024-08-08 00:00:00 UTC') },
        { tag_name: 'v2', published_at: Time.parse('2024-07-29 00:00:00 UTC') },
        { tag_name: 'v1', published_at: Time.parse('2024-07-19 00:00:00 UTC') }
      ]
    end
    compared = []
    octo.define_singleton_method(:compare) do |_repo, first, last|
      compared << "#{first}..#{last}"
      {
        total_commits: 1,
        files: [{ changes: 10 }]
      }
    end
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-25 00:00:00 UTC'), Time.parse('2024-09-01 00:00:00 UTC'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_release_hoc_size(fact)
        assert_equal(['v4..v5'], compared, 'only window release paired with first older base release is compared')
        assert_equal([10], metrics[:some_release_hoc_size], 'releases older than first base release are excluded')
        assert_equal([1], metrics[:some_release_commits_size], 'commits older than first base release are excluded')
      end
    end
  end

  def test_some_release_hoc_size_with_multiple_releases_in_window_stops_at_first_older_release
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_release_hoc_size.rb'))
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { |**| false }
    octo.define_singleton_method(:releases) do |_repo|
      [
        { tag_name: 'v6', published_at: Time.parse('2024-08-30 00:00:00 UTC') },
        { tag_name: 'v5', published_at: Time.parse('2024-08-28 00:00:00 UTC') },
        { tag_name: 'v4', published_at: Time.parse('2024-08-18 00:00:00 UTC') },
        { tag_name: 'v3', published_at: Time.parse('2024-08-08 00:00:00 UTC') },
        { tag_name: 'v2', published_at: Time.parse('2024-07-29 00:00:00 UTC') },
        { tag_name: 'v1', published_at: Time.parse('2024-07-19 00:00:00 UTC') }
      ]
    end
    compared = []
    octo.define_singleton_method(:compare) do |_repo, first, last|
      compared << "#{first}..#{last}"
      stats = { 'v4..v5' => { total_commits: 1, changes: 10 }, 'v5..v6' => { total_commits: 2, changes: 20 } }
      info = stats.fetch("#{first}..#{last}", { total_commits: 99, changes: 999 })
      {
        total_commits: info[:total_commits],
        files: [{ changes: info[:changes] }]
      }
    end
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-25 00:00:00 UTC'), Time.parse('2024-09-01 00:00:00 UTC'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_release_hoc_size(fact)
        assert_equal(['v4..v5', 'v5..v6'], compared)
        assert_equal([10, 20], metrics[:some_release_hoc_size])
        assert_equal([1, 2], metrics[:some_release_commits_size])
      end
    end
  end

  def test_some_release_hoc_size_with_only_older_releases_measures_nothing
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_release_hoc_size.rb'))
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { |**| false }
    octo.define_singleton_method(:releases) do |_repo|
      [
        { tag_name: 'v4', published_at: Time.parse('2024-08-18 00:00:00 UTC') },
        { tag_name: 'v3', published_at: Time.parse('2024-08-08 00:00:00 UTC') },
        { tag_name: 'v2', published_at: Time.parse('2024-07-29 00:00:00 UTC') },
        { tag_name: 'v1', published_at: Time.parse('2024-07-19 00:00:00 UTC') }
      ]
    end
    compared = []
    octo.define_singleton_method(:compare) do |_repo, first, last|
      compared << "#{first}..#{last}"
      {
        total_commits: 1,
        files: [{ changes: 10 }]
      }
    end
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-25 00:00:00 UTC'), Time.parse('2024-09-01 00:00:00 UTC'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_release_hoc_size(fact)
        assert_empty(compared)
        assert_empty(metrics[:some_release_hoc_size])
        assert_empty(metrics[:some_release_commits_size])
      end
    end
  end

  def test_quality_of_service_some_build_mttr
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_build_repository
    stub_workflow_runs(
      [
        {
          id: 42,
          name: 'build',
          head_branch: 'master',
          head_sha: 'abc123',
          event: 'push',
          status: 'completed',
          conclusion: 'failure',
          workflow_id: 101,
          created_at: '2024-08-07T10:00:00Z',
          updated_at: '2024-08-07T10:10:00Z',
          run_started_at: '2024-08-07T10:00:00Z',
          repository: { full_name: 'foo/foo' }
        },
        {
          id: 43,
          name: 'build',
          head_branch: 'master',
          head_sha: 'abc124',
          event: 'push',
          status: 'completed',
          conclusion: 'success',
          workflow_id: 101,
          created_at: '2024-08-07T11:00:00Z',
          updated_at: '2024-08-07T11:15:00Z',
          run_started_at: '2024-08-07T11:00:00Z',
          repository: { full_name: 'foo/foo' }
        },
        {
          id: 44,
          name: 'test',
          head_branch: 'master',
          head_sha: 'abc125',
          event: 'push',
          status: 'completed',
          conclusion: 'failure',
          workflow_id: 102,
          created_at: '2024-08-08T12:00:00Z',
          updated_at: '2024-08-08T12:10:00Z',
          run_started_at: '2024-08-08T12:00:00Z',
          repository: { full_name: 'foo/foo' }
        },
        {
          id: 45,
          name: 'test',
          head_branch: 'master',
          head_sha: 'abc126',
          event: 'push',
          status: 'completed',
          conclusion: 'success',
          workflow_id: 102,
          created_at: '2024-08-08T13:00:00Z',
          updated_at: '2024-08-08T13:20:00Z',
          run_started_at: '2024-08-08T13:00:00Z',
          repository: { full_name: 'foo/foo' }
        }
      ]
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [{ id: 50, number: 12, title: 'Awesome 12', created_at: Time.parse('2024-08-20 22:00:00 UTC') }]
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12/reviews?per_page=100',
      body: [{ id: 22_449_326, submitted_at: Time.parse('2024-08-21 22:00:00 UTC') }]
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/12/comments?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'quality'
    f.qos_days = 7
    f.qos_interval = 3
    Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      f = fb.query('(eq what "quality-of-service")').each.first
      assert_equal([3600, 3600], f['some_build_mttr'])
    end
  end

  def test_skips_unfinished_workflow_runs
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    timed = []
    octo = build_client
    octo.define_singleton_method(:repository_workflow_runs) do |*|
      {
        workflow_runs: [
          {
            id: 42, status: 'in_progress', conclusion: nil, workflow_id: 101,
            run_started_at: Time.parse('2024-08-07T10:00:00Z')
          },
          {
            id: 43, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 101,
            run_started_at: Time.parse('2024-08-07T11:00:00Z')
          }
        ]
      }
    end
    octo.define_singleton_method(:workflow_run_usage) do |_, id|
      timed << id
      { run_duration_ms: 900_000 }
    end
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_build_success_rate(fact)
        assert_equal([43], timed)
        assert_equal([1], metrics[:some_build_success_rate])
        assert_equal([900], metrics[:some_build_duration])
      end
    end
  end

  def test_skips_non_build_workflow_runs_before_sampling
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    started = Time.parse('2024-08-07T10:00:00Z')
    conclusions = %w[skipped cancelled neutral timed_out stale action_required]
    runs =
      Array.new(60) do |index|
        {
          id: index + 1,
          head_branch: 'master', status: 'completed',
          conclusion: conclusions[index % conclusions.length],
          workflow_id: 101,
          run_started_at: started - 3_600
        }
      end
    runs.push(
      {
        id: 61, head_branch: 'master', status: 'completed', conclusion: 'failure',
        workflow_id: 101, run_started_at: started
      },
      {
        id: 62, head_branch: 'master', status: 'completed', conclusion: 'success',
        workflow_id: 101, run_started_at: started + 3_600
      }
    )
    timed = []
    octo = build_client
    octo.define_singleton_method(:repository_workflow_runs) { |*| { workflow_runs: runs } }
    octo.define_singleton_method(:workflow_run_usage) do |_, id|
      timed << id
      { run_duration_ms: 900_000 }
    end
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_build_success_rate(fact)
        assert_equal(
          {
            timed: [61, 62],
            rate: [0, 1],
            duration: [900, 900],
            mttr: [3_600]
          },
          {
            timed:,
            rate: metrics[:some_build_success_rate],
            duration: metrics[:some_build_duration],
            mttr: metrics[:some_build_mttr]
          }
        )
      end
    end
  end

  def test_skips_repo_on_not_found_workflow_runs
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    octo = build_client
    octo.define_singleton_method(:repository_workflow_runs) { |*| raise(Octokit::NotFound) }
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_build_success_rate(fact)
        assert_equal([], metrics[:some_build_success_rate])
      end
    end
  end

  def test_skips_repo_on_forbidden_workflow_runs
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    octo = build_client
    octo.define_singleton_method(:repository_workflow_runs) { |*| raise(Octokit::Forbidden) }
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_build_success_rate(fact)
        assert_equal([], metrics[:some_build_success_rate])
      end
    end
  end

  def test_skips_run_on_not_found_workflow_run_usage
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    octo = build_client
    octo.define_singleton_method(:repository_workflow_runs) do |*|
      {
        workflow_runs: [
          {
            id: 1, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 101,
            run_started_at: Time.parse('2024-08-07T10:00:00Z')
          },
          {
            id: 2, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 101,
            run_started_at: Time.parse('2024-08-07T11:00:00Z')
          }
        ]
      }
    end
    octo.define_singleton_method(:workflow_run_usage) do |_, id|
      raise(Octokit::NotFound) if id == 1
      { run_duration_ms: 900_000 }
    end
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_build_success_rate(fact)
        assert_equal([900], metrics[:some_build_duration], 'run with missing usage is not left out of durations')
      end
    end
  end

  def test_skips_run_on_forbidden_workflow_run_usage
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    octo = build_client
    octo.define_singleton_method(:repository_workflow_runs) do |*|
      {
        workflow_runs: [
          {
            id: 1, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 101,
            run_started_at: Time.parse('2024-08-07T10:00:00Z')
          },
          {
            id: 2, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 101,
            run_started_at: Time.parse('2024-08-07T11:00:00Z')
          }
        ]
      }
    end
    octo.define_singleton_method(:workflow_run_usage) do |_, id|
      raise(Octokit::Forbidden) if id == 1
      { run_duration_ms: 600_000 }
    end
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_build_success_rate(fact)
        assert_equal([600], metrics[:some_build_duration], 'run with forbidden usage is not left out of durations')
      end
    end
  end

  def test_dont_count_run_with_unreadable_usage_as_success
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    seed = Random.new_seed
    secs = Random.new(seed).rand(1..3_600)
    started = Time.parse('2024-08-07T10:00:00Z')
    octo = build_client
    octo.define_singleton_method(:repository_workflow_runs) do |*|
      {
        workflow_runs: [
          {
            id: 1, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 101,
            run_started_at: started
          },
          {
            id: 2, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 101,
            run_started_at: started + 3_600
          }
        ]
      }
    end
    octo.define_singleton_method(:workflow_run_usage) do |_, id|
      raise(Octokit::NotFound) if id == 1
      { run_duration_ms: secs * 1_000 }
    end
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_build_success_rate(fact)
        assert_equal([1], metrics[:some_build_success_rate], "success rate counts unreadable run, seed: #{seed}")
      end
    end
  end

  def test_dont_pair_failure_with_unreadable_usage
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    started = Time.parse('2024-08-07T10:00:00Z')
    octo = build_client
    octo.define_singleton_method(:repository_workflow_runs) do |*|
      {
        workflow_runs: [
          {
            id: 1, head_branch: 'master', status: 'completed', conclusion: 'failure', workflow_id: 101,
            run_started_at: started
          },
          {
            id: 2, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 101,
            run_started_at: started + 3_600
          }
        ]
      }
    end
    octo.define_singleton_method(:workflow_run_usage) do |_, id|
      raise(Octokit::Forbidden) if id == 1
      { run_duration_ms: 600_000 }
    end
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_build_success_rate(fact)
        assert_equal([], metrics[:some_build_mttr], 'repair times pair a failure with unreadable usage')
      end
    end
  end

  def test_skips_run_without_duration
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    seed = Random.new_seed
    secs = Random.new(seed).rand(1..3_600)
    started = Time.parse('2024-08-07T10:00:00Z')
    octo = build_client
    octo.define_singleton_method(:repository_workflow_runs) do |*|
      {
        workflow_runs: [
          {
            id: 1, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 101,
            run_started_at: started
          },
          {
            id: 2, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 101,
            run_started_at: started + 3_600
          }
        ]
      }
    end
    octo.define_singleton_method(:workflow_run_usage) do |_, id|
      id == 1 ? {} : { run_duration_ms: secs * 1_000 }
    end
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_build_success_rate(fact)
        assert_equal([secs], metrics[:some_build_duration], "durations count a run without usage, seed: #{seed}")
      end
    end
  end

  def test_dont_round_subsecond_duration_to_zero
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    seed = Random.new_seed
    ms = Random.new(seed).rand(1..999)
    octo = build_client
    octo.define_singleton_method(:repository_workflow_runs) do |*|
      {
        workflow_runs: [
          {
            id: 1, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 101,
            run_started_at: Time.parse('2024-08-07T10:00:00Z')
          }
        ]
      }
    end
    octo.define_singleton_method(:workflow_run_usage) { |*| { run_duration_ms: ms } }
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_build_success_rate(fact)
        assert_equal([ms / 1000.0], metrics[:some_build_duration], "subsecond duration is truncated, seed: #{seed}")
      end
    end
  end

  def test_dont_pair_failure_with_success_finished_earlier_within_second
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    seed = Random.new_seed
    random = Random.new(seed)
    durations = { 1 => random.rand(500..999), 2 => random.rand(1..499) }
    started = Time.parse('2024-08-07T10:00:00Z')
    octo = build_client
    octo.define_singleton_method(:repository_workflow_runs) do |*|
      {
        workflow_runs: [
          {
            id: 1, head_branch: 'master', status: 'completed', conclusion: 'failure', workflow_id: 101,
            run_started_at: started
          },
          {
            id: 2, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 101,
            run_started_at: started
          }
        ]
      }
    end
    octo.define_singleton_method(:workflow_run_usage) { |_, id| { run_duration_ms: durations[id] } }
    octo.define_singleton_method(:with_disable_auto_paginate) { |&block| block.call(octo) }
    octo.define_singleton_method(:workflow_runs) { |*| { workflow_runs: [] } }
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_build_success_rate(fact)
        assert_equal([], metrics[:some_build_mttr], "repair pairs a failure with an earlier success, seed: #{seed}")
      end
    end
  end

  def test_some_build_mttr_two_cycles_in_window
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    started = Time.parse('2024-08-07T10:00:00Z')
    runs = [
      {
        id: 1, head_branch: 'master', status: 'completed', conclusion: 'failure', workflow_id: 101,
        run_started_at: started
      },
      {
        id: 2, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 101,
        run_started_at: started + 100
      },
      {
        id: 3, head_branch: 'master', status: 'completed', conclusion: 'failure', workflow_id: 101,
        run_started_at: started + 3_000
      },
      {
        id: 4, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 101,
        run_started_at: started + 5_000
      }
    ]
    durations = { 1 => 200_000, 2 => 100_750, 3 => 300_000, 4 => 100_000 }
    octo = build_client
    octo.define_singleton_method(:repository_workflow_runs) { |*| { workflow_runs: runs } }
    octo.define_singleton_method(:workflow_run_usage) { |_, id| { run_duration_ms: durations[id] } }
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_build_success_rate(fact)
        assert_equal([0.75, 1800], metrics[:some_build_mttr])
      end
    end
  end

  def test_some_build_mttr_cross_window_recovery
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    started = Time.parse('2024-08-07T10:00:00Z')
    stop = Time.parse('2024-08-09T21:00:00Z')
    recovery = Time.parse('2024-08-10T12:00:00Z')
    runs = [
      {
        id: 1, head_branch: 'master', status: 'completed', conclusion: 'failure', workflow_id: 101,
        run_started_at: started
      }
    ]
    calls = []
    octo = build_client
    octo.define_singleton_method(:repository_workflow_runs) { |*| { workflow_runs: runs } }
    octo.define_singleton_method(:workflow_run_usage) { |*| { run_duration_ms: 300_250 } }
    octo.define_singleton_method(:with_disable_auto_paginate) { |&block| block.call(self) }
    octo.define_singleton_method(:workflow_runs) do |repo, wid, **kwargs|
      calls << { repo: repo, wid: wid, created: kwargs[:created], status: kwargs[:status] }
      { workflow_runs: [{ id: 42, updated_at: recovery }] }
    end
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), stop)
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_build_success_rate(fact)
        assert_equal([{ repo: 'foo/foo', wid: 101, created: ">#{stop.utc.iso8601}", status: 'success' }], calls)
        assert_equal([266_099.75], metrics[:some_build_mttr])
      end
    end
  end

  def test_some_build_mttr_on_repeated_failures
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_build_repository
    stub_workflow_runs(
      [
        {
          id: 42,
          name: 'build',
          head_branch: 'master',
          head_sha: 'abc123',
          event: 'push',
          status: 'completed',
          conclusion: 'success',
          workflow_id: 101,
          created_at: '2024-08-07T10:00:00Z',
          updated_at: '2024-08-07T10:10:00Z',
          run_started_at: '2024-08-07T10:00:00Z',
          repository: { full_name: 'foo/foo' }
        },
        {
          id: 43,
          name: 'build',
          head_branch: 'master',
          head_sha: 'abc124',
          event: 'push',
          status: 'completed',
          conclusion: 'failure',
          workflow_id: 101,
          created_at: '2024-08-07T11:00:00Z',
          updated_at: '2024-08-07T11:15:00Z',
          run_started_at: '2024-08-07T11:00:00Z',
          repository: { full_name: 'foo/foo' }
        },
        {
          id: 44,
          name: 'test',
          head_branch: 'master',
          head_sha: 'abc125',
          event: 'push',
          status: 'completed',
          conclusion: 'failure',
          workflow_id: 101,
          created_at: '2024-08-08T12:00:00Z',
          updated_at: '2024-08-08T12:10:00Z',
          run_started_at: '2024-08-08T12:00:00Z',
          repository: { full_name: 'foo/foo' }
        },
        {
          id: 45,
          name: 'test',
          head_branch: 'master',
          head_sha: 'abc126',
          event: 'push',
          status: 'completed',
          conclusion: 'failure',
          workflow_id: 101,
          created_at: '2024-08-08T13:00:00Z',
          updated_at: '2024-08-08T13:20:00Z',
          run_started_at: '2024-08-08T13:00:00Z',
          repository: { full_name: 'foo/foo' }
        },
        {
          id: 46,
          name: 'test',
          head_branch: 'master',
          head_sha: 'abc127',
          event: 'push',
          status: 'completed',
          conclusion: 'success',
          workflow_id: 101,
          created_at: '2024-08-08T14:00:00Z',
          updated_at: '2024-08-08T14:20:00Z',
          run_started_at: '2024-08-08T14:00:00Z',
          repository: { full_name: 'foo/foo' }
        }
      ]
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [{ id: 50, number: 12, title: 'Awesome 12', created_at: Time.parse('2024-08-20 22:00:00 UTC') }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12/reviews?per_page=100',
      body: [{ id: 22_449_326, submitted_at: Time.parse('2024-08-21 22:00:00 UTC') }]
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/12/comments?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'quality'
    f.qos_days = 7
    f.qos_interval = 3
    Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      f = fb.query('(eq what "quality-of-service")').each.first
      assert_equal([97_200], f['some_build_mttr'])
    end
  end

  def test_some_build_mttr_rejects_negative_values
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_build_repository
    stub_workflow_runs(
      [
        {
          id: 45,
          name: 'test',
          head_branch: 'master',
          head_sha: 'abc125',
          event: 'push',
          status: 'completed',
          conclusion: 'failure',
          workflow_id: 102,
          created_at: '2024-08-08T12:00:00Z',
          updated_at: '2024-08-08T12:10:00Z',
          run_started_at: '2024-08-08T12:00:00Z',
          repository: { full_name: 'foo/foo' }
        },
        {
          id: 44,
          name: 'test',
          head_branch: 'master',
          head_sha: 'abc125',
          event: 'push',
          status: 'completed',
          conclusion: 'success',
          workflow_id: 102,
          created_at: '2024-08-08T11:00:00Z',
          updated_at: '2024-08-08T11:10:00Z',
          run_started_at: '2024-08-08T11:00:00Z',
          repository: { full_name: 'foo/foo' }
        },
        {
          id: 43,
          name: 'test',
          head_branch: 'master',
          head_sha: 'abc125',
          event: 'push',
          status: 'completed',
          conclusion: 'failure',
          workflow_id: 102,
          created_at: '2024-08-08T10:00:00Z',
          updated_at: '2024-08-08T10:10:00Z',
          run_started_at: '2024-08-08T10:00:00Z',
          repository: { full_name: 'foo/foo' }
        }
      ]
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [{ id: 50, number: 12, title: 'Awesome 12', created_at: Time.parse('2024-08-20 22:00:00 UTC') }]
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12/reviews?per_page=100',
      body: [{ id: 22_449_326, submitted_at: Time.parse('2024-08-21 22:00:00 UTC') }]
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/12/comments?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'quality'
    f.qos_days = 7
    f.qos_interval = 3
    Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      f = fb.query('(eq what "quality-of-service")').each.first
      assert_equal([3600], f['some_build_mttr'])
    end
  end

  def test_quality_of_service_some_hocs_and_files
    WebMock.disable_net_connect!
    rate_limit_up
    stub_build_repository
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-08-02T21:00:00Z..2024-08-09T21:00:00Z&per_page=100',
      body: { total_count: 0, workflow_runs: [] }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false, items: [{ number: 42, labels: [{ name: 'bug' }] }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 2, incomplete_results: false,
        items: [{ id: 42, number: 10, title: 'Awesome 10' }, { id: 43, number: 11, title: 'Awesome 11' }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-08-02',
      body: {
        total_count: 2, incomplete_results: false,
        items: [{ id: 42, number: 10, title: 'Awesome 10' }, { id: 43, number: 11, title: 'Awesome 11' }]
      }
    )
    (Date.parse('2024-08-02')..Date.parse('2024-08-09')).each do |date|
      stub_github(
        'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
        "q=repo:foo/foo%20type:issue%20created:*..#{date}%20(closed:%3E=#{date}%20OR%20state:open)",
        body: { total_count: 0, items: [] }
      )
    end
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false, items: [{ id: 42, number: 10, title: 'Awesome 10' }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T20:59:59Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [
          {
            id: 50, number: 12, title: 'Awesome 12',
            pull_request: { merged_at: Time.parse('2024-08-23 18:30:00 UTC') }
          },
          {
            id: 52, number: 14, title: 'Awesome 14',
            pull_request: { merged_at: Time.parse('2024-08-23 18:30:00 UTC') }
          },
          {
            id: 54, number: 16, title: 'Awesome 16',
            pull_request: { merged_at: Time.parse('2024-08-23 18:30:00 UTC') }
          },
          {
            id: 56, number: 18, title: 'Awesome 18',
            pull_request: { merged_at: Time.parse('2024-08-23 18:30:00 UTC') }
          },
          {
            id: 58, number: 20, title: 'Awesome 20',
            pull_request: { merged_at: Time.parse('2024-08-23 18:30:00 UTC') }
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [
          {
            id: 50, number: 12, title: 'Awesome 12',
            pull_request: { merged_at: Time.parse('2024-08-23 18:30:00 UTC') }
          },
          {
            id: 52, number: 14, title: 'Awesome 14',
            pull_request: { merged_at: Time.parse('2024-08-23 18:30:00 UTC') }
          },
          {
            id: 54, number: 16, title: 'Awesome 16',
            pull_request: { merged_at: Time.parse('2024-08-23 18:30:00 UTC') }
          },
          {
            id: 56, number: 18, title: 'Awesome 18',
            pull_request: { merged_at: Time.parse('2024-08-23 18:30:00 UTC') }
          },
          {
            id: 58, number: 20, title: 'Awesome 20',
            pull_request: { merged_at: Time.parse('2024-08-23 18:30:00 UTC') }
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12',
      body: {
        id: 50,
        number: 12,
        additions: 10,
        deletions: 5,
        changed_files: 1
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/14',
      body: {
        id: 52,
        number: 14,
        additions: 0,
        deletions: 3,
        changed_files: 2
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/16',
      body: {
        id: 54,
        number: 16,
        additions: 8,
        deletions: 9,
        changed_files: 3
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/18',
      body: {
        id: 56,
        number: 18,
        additions: 30,
        deletions: 7,
        changed_files: 4
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/20',
      body: {
        id: 58,
        number: 20,
        additions: 20,
        deletions: 0,
        changed_files: 4
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20created:%3E2024-08-02',
      body: {
        total_count: 1, incomplete_results: false,
        items: [{ id: 50, number: 12, title: 'Awesome 12', created_at: Time.parse('2024-08-20 22:00:00 UTC') }]
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12/reviews?per_page=100',
      body: [{ id: 22_449_326, submitted_at: Time.parse('2024-08-21 22:00:00 UTC') }]
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/12/reviews?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/14/reviews?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/16/reviews?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/18/reviews?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/20/reviews?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/12/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/14/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/16/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/18/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/20/comments?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'quality'
    f.qos_days = 7
    f.qos_interval = 3
    Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      f = fb.query('(eq what "quality-of-service")').each.first
      assert_equal(Time.parse('2024-08-02 21:00:00 UTC'), f.since)
      assert_equal(Time.parse('2024-08-09 21:00:00 UTC'), f.when)
      assert_equal([15, 3, 17, 37, 20], f['some_pull_hoc_size'])
      assert_equal([1, 2, 3, 4, 4], f['some_pull_files_size'])
    end
  end

  def test_some_review_time_with_comments_reviews
    WebMock.disable_net_connect!
    rate_limit_up
    stub_build_repository
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-08-02T21:00:00Z..2024-08-09T21:00:00Z&per_page=100',
      body: { total_count: 0, workflow_runs: [] }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false, items: [{ number: 42, labels: [{ name: 'bug' }] }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-08-02',
      body: {
        total_count: 2, incomplete_results: false,
        items: [{ id: 42, number: 10, title: 'Awesome 10' }, { id: 43, number: 11, title: 'Awesome 11' }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 2, incomplete_results: false,
        items: [{ id: 42, number: 10, title: 'Awesome 10' }, { id: 43, number: 11, title: 'Awesome 11' }]
      }
    )
    (Date.parse('2024-08-02')..Date.parse('2024-08-09')).each do |date|
      stub_github(
        'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
        "q=repo:foo/foo%20type:issue%20created:*..#{date}%20(closed:%3E=#{date}%20OR%20state:open)",
        body: { total_count: 0, items: [] }
      )
    end
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false, items: [{ id: 42, number: 10, title: 'Awesome 10' }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T20:59:59Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [
          {
            id: 50, number: 12, title: 'Awesome 12',
            created_at: Time.parse('2024-08-01 22:00:00 UTC'),
            pull_request: { merged_at: Time.parse('2024-08-08 18:30:00 UTC') }
          },
          {
            id: 51, number: 14, title: 'Awesome 14',
            created_at: Time.parse('2024-08-04 12:00:00 UTC'),
            pull_request: { merged_at: Time.parse('2024-08-08 18:30:00 UTC') }
          },
          {
            id: 52, number: 16, title: 'Awesome 16',
            created_at: Time.parse('2024-08-06 12:00:00 UTC'),
            pull_request: { merged_at: Time.parse('2024-08-08 18:30:00 UTC') }
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [
          {
            id: 50, number: 12, title: 'Awesome 12',
            created_at: Time.parse('2024-08-01 22:00:00 UTC'),
            pull_request: { merged_at: Time.parse('2024-08-08 18:30:00 UTC') }
          },
          {
            id: 51, number: 14, title: 'Awesome 14',
            created_at: Time.parse('2024-08-04 12:00:00 UTC'),
            pull_request: { merged_at: Time.parse('2024-08-08 18:30:00 UTC') }
          },
          {
            id: 52, number: 16, title: 'Awesome 16',
            created_at: Time.parse('2024-08-06 12:00:00 UTC'),
            pull_request: { merged_at: Time.parse('2024-08-08 18:30:00 UTC') }
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12',
      body: { id: 50, number: 12, additions: 10, deletions: 5, changed_files: 1 }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/14',
      body: { id: 51, number: 14, additions: 10, deletions: 5, changed_files: 1 }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/16',
      body: { id: 52, number: 16, additions: 10, deletions: 5, changed_files: 1 }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12/reviews?per_page=100',
      body: [
        {
          id: 22_449_328,
          body: 'Some text 3',
          user: { login: 'yegor256', id: 526_301, type: 'User' },
          state: 'CHANGES_REQUESTED',
          author_association: 'CONTRIBUTOR',
          submitted_at: nil
        },
        {
          id: 22_449_327,
          body: 'Some text 2',
          user: { login: 'yegor257', id: 526_302, type: 'User' },
          state: 'CHANGES_REQUESTED',
          author_association: 'CONTRIBUTOR',
          submitted_at: Time.parse('2024-08-03 10:00:00 UTC')
        },
        {
          id: 22_449_326,
          body: 'Some text 1',
          user: { login: 'yegor257', id: 526_302, type: 'User' },
          state: 'CHANGES_REQUESTED',
          author_association: 'CONTRIBUTOR',
          submitted_at: Time.parse('2024-08-02 22:00:00 UTC')
        }
      ]
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/14/reviews?per_page=100',
      body: [
        {
          id: 22_449_329,
          body: 'Some text 1',
          user: { login: 'yegor257', id: 526_302, type: 'User' },
          state: 'CHANGES_REQUESTED',
          author_association: 'CONTRIBUTOR',
          submitted_at: Time.parse('2024-08-04 15:30:00 UTC')
        },
        {
          id: 22_449_330,
          body: 'Some text 2',
          user: { login: 'rultor', id: 526_303, type: 'Bot' },
          state: 'CHANGES_REQUESTED',
          author_association: 'CONTRIBUTOR'
        },
        {
          id: 22_449_331,
          body: 'Some text 3',
          user: { login: 'yegor256', id: 526_301, type: 'User' },
          state: 'CHANGES_REQUESTED',
          author_association: 'CONTRIBUTOR',
          submitted_at: Time.parse('2024-08-04 17:30:00 UTC')
        },
        {
          id: 22_449_335,
          body: 'Some text 4',
          user: { login: 'yegor256', id: 526_301, type: 'User' },
          state: 'CHANGES_REQUESTED',
          author_association: 'CONTRIBUTOR',
          submitted_at: Time.parse('2024-08-04 18:30:00 UTC')
        },
        {
          id: 22_449_336,
          body: 'Some text 5',
          user: { login: 'rultor', id: 526_303, type: 'Bot' },
          state: 'CHANGES_REQUESTED',
          author_association: 'CONTRIBUTOR',
          submitted_at: Time.parse('2024-08-04 19:30:00 UTC')
        },
        {
          id: 22_449_337,
          body: 'Some text 6',
          user: { login: 'yegor257', id: 526_302, type: 'User' },
          state: 'CHANGES_REQUESTED',
          author_association: 'CONTRIBUTOR',
          submitted_at: Time.parse('2024-08-04 20:30:00 UTC')
        },
        {
          id: 22_449_338,
          body: 'Some text 7',
          user: { login: 'yegor256', id: 526_301, type: 'User' },
          state: 'CHANGES_REQUESTED',
          author_association: 'CONTRIBUTOR',
          submitted_at: Time.parse('2024-08-04 21:30:00 UTC')
        },
        {
          id: 22_449_339,
          body: 'Some text 8',
          user: { login: 'yegor256', id: 526_301, type: 'User' },
          state: 'CHANGES_REQUESTED',
          author_association: 'CONTRIBUTOR',
          submitted_at: Time.parse('2024-08-04 22:30:00 UTC')
        }
      ]
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/16/reviews?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12/comments?per_page=100',
      body: [
        {
          pull_request_review_id: 22_687_249,
          id: 17_361_949,
          diff_hunk: "@@ -427,4 +481,107 @@ def example\n",
          path: 'test/example.rb',
          commit_id: '11e3a0dd2d1',
          user: { login: 'yegor256', id: 526_301, type: 'User' },
          body: 'Some comment 1',
          created_at: Time.parse('2024-08-08 10:31:06 UTC'),
          updated_at: Time.parse('2024-08-08 10:33:04 UTC'),
          author_association: 'MEMBER'
        },
        {
          pull_request_review_id: 22_687_503,
          id: 17_361_950,
          diff_hunk: "@@ -427,4 +481,107 @@ def example\n",
          path: 'test/example.rb',
          commit_id: '11e3a0dd2d1',
          user: { login: 'Yegorov', id: 123_234_123, type: 'User' },
          body: 'Some comment 2',
          created_at: Time.parse('2024-08-08 11:40:00 UTC'),
          updated_at: Time.parse('2024-08-08 11:41:05 UTC'),
          author_association: 'CONTRIBUTOR'
        },
        {
          pull_request_review_id: 22_687_543,
          id: 17_361_955,
          diff_hunk: "@@ -427,4 +481,107 @@ def example\n",
          path: 'test/example.rb',
          commit_id: '11e3a0dd2d1',
          user: { login: 'Yegorov', id: 123_234_123, type: 'User' },
          body: 'Some comment 3',
          created_at: Time.parse('2024-08-08 15:55:07 UTC'),
          updated_at: Time.parse('2024-08-08 15:55:07 UTC'),
          author_association: 'CONTRIBUTOR'
        },
        {
          pull_request_review_id: 22_687_563,
          id: 17_361_960,
          diff_hunk: "@@ -427,4 +481,107 @@ def example\n",
          path: 'test/example.rb',
          commit_id: '11e3a0dd2d1',
          user: { login: 'Yegorov', id: 123_234_123, type: 'User' },
          body: 'Some comment 4',
          created_at: Time.parse('2024-08-08 16:40:00 UTC'),
          updated_at: Time.parse('2024-08-08 16:41:05 UTC'),
          author_association: 'CONTRIBUTOR'
        },
        {
          pull_request_review_id: 22_687_573,
          id: 17_361_970,
          diff_hunk: "@@ -427,4 +481,107 @@ def example\n",
          path: 'test/example.rb',
          commit_id: '11e3a0dd2d1',
          user: { login: 'Yegorov', id: 123_234_123, type: 'User' },
          body: 'Some comment 5',
          created_at: Time.parse('2024-08-08 17:55:07 UTC'),
          updated_at: Time.parse('2024-08-08 17:55:07 UTC'),
          author_association: 'CONTRIBUTOR'
        }
      ]
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/14/comments?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/16/comments?per_page=100',
      body: [
        {
          pull_request_review_id: 22_687_505,
          id: 17_371_800,
          diff_hunk: "@@ -427,4 +481,107 @@ def example\n",
          path: 'test/example.rb',
          commit_id: '11e3a0dd2d1',
          user: { login: 'yegor256', id: 526_301, type: 'User' },
          body: 'Some comment 1',
          created_at: Time.parse('2024-08-08 10:31:06 UTC'),
          updated_at: Time.parse('2024-08-08 10:33:04 UTC'),
          author_association: 'MEMBER'
        },
        {
          pull_request_review_id: 22_687_607,
          id: 17_371_810,
          diff_hunk: "@@ -427,4 +481,107 @@ def example\n",
          path: 'test/example.rb',
          commit_id: '11e3a0dd2d1',
          user: { login: 'Yegorov', id: 123_234_123, type: 'User' },
          body: 'Some comment 2',
          created_at: Time.parse('2024-08-08 11:40:00 UTC'),
          updated_at: Time.parse('2024-08-08 11:41:05 UTC'),
          author_association: 'CONTRIBUTOR'
        },
        {
          pull_request_review_id: 22_687_617,
          id: 17_371_820,
          diff_hunk: "@@ -427,4 +481,107 @@ def example\n",
          path: 'test/example.rb',
          commit_id: '11e3a0dd2d1',
          user: { login: 'Yegorov', id: 123_234_123, type: 'User' },
          body: 'Some comment 3',
          created_at: Time.parse('2024-08-08 12:40:00 UTC'),
          updated_at: Time.parse('2024-08-08 12:41:05 UTC'),
          author_association: 'CONTRIBUTOR'
        },
        {
          pull_request_review_id: 22_687_627,
          id: 17_371_820,
          diff_hunk: "@@ -427,4 +481,107 @@ def example\n",
          path: 'test/example.rb',
          commit_id: '11e3a0dd2d1',
          user: { login: 'Yegorov', id: 123_234_123, type: 'User' },
          body: 'Some comment 4',
          created_at: Time.parse('2024-08-08 13:40:00 UTC'),
          updated_at: Time.parse('2024-08-08 13:41:05 UTC'),
          author_association: 'CONTRIBUTOR'
        },
        {
          pull_request_review_id: 22_687_637,
          id: 17_371_830,
          diff_hunk: "@@ -427,4 +481,107 @@ def example\n",
          path: 'test/example.rb',
          commit_id: '11e3a0dd2d1',
          user: { login: 'Yegorov', id: 123_234_123, type: 'User' },
          body: 'Some comment 5',
          created_at: Time.parse('2024-08-08 14:40:00 UTC'),
          updated_at: Time.parse('2024-08-08 14:41:05 UTC'),
          author_association: 'CONTRIBUTOR'
        }
      ]
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'quality'
    f.qos_days = 7
    f.qos_interval = 3
    Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      f = fb.query('(eq what "quality-of-service")').each.first
      assert_equal(Time.parse('2024-08-02 21:00:00 UTC'), f.since)
      assert_equal(Time.parse('2024-08-09 21:00:00 UTC'), f.when)
      assert_equal([505_800, 356_400], f['some_review_time'])
      assert_equal([86_400, 12_600], f['some_time_to_first_review'])
      assert_equal([5, 0, 5], f['some_review_size'])
      assert_equal([1, 3, 0], f['some_reviewers_per_pull'])
      assert_equal([2, 7, 0], f['some_reviews_per_pull'])
    end
  end

  def test_some_review_time_survives_not_found_pr
    WebMock.disable_net_connect!
    rate_limit_up
    stub_build_repository
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-08-02T21:00:00Z..2024-08-09T21:00:00Z&per_page=100',
      body: { total_count: 0, workflow_runs: [] }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false, items: [{ number: 42, labels: [{ name: 'bug' }] }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-08-02',
      body: {
        total_count: 2, incomplete_results: false,
        items: [{ id: 42, number: 10, title: 'Awesome 10' }, { id: 43, number: 11, title: 'Awesome 11' }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 2, incomplete_results: false,
        items: [{ id: 42, number: 10, title: 'Awesome 10' }, { id: 43, number: 11, title: 'Awesome 11' }]
      }
    )
    (Date.parse('2024-08-02')..Date.parse('2024-08-09')).each do |date|
      stub_github(
        'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
        "q=repo:foo/foo%20type:issue%20created:*..#{date}%20(closed:%3E=#{date}%20OR%20state:open)",
        body: { total_count: 0, items: [] }
      )
    end
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false, items: [{ id: 42, number: 10, title: 'Awesome 10' }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T20:59:59Z',
      body: {
        total_count: 3, incomplete_results: false,
        items: [
          {
            id: 50, number: 12, title: 'Awesome 12',
            created_at: Time.parse('2024-08-01 22:00:00 UTC'),
            pull_request: { merged_at: Time.parse('2024-08-08 18:30:00 UTC') }
          },
          {
            id: 51, number: 14, title: 'Awesome 14',
            created_at: Time.parse('2024-08-04 12:00:00 UTC'),
            pull_request: { merged_at: Time.parse('2024-08-08 18:30:00 UTC') }
          },
          {
            id: 52, number: 16, title: 'Awesome 16',
            created_at: Time.parse('2024-08-06 12:00:00 UTC'),
            pull_request: { merged_at: Time.parse('2024-08-08 18:30:00 UTC') }
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 3, incomplete_results: false,
        items: [
          {
            id: 50, number: 12, title: 'Awesome 12',
            created_at: Time.parse('2024-08-01 22:00:00 UTC'),
            pull_request: { merged_at: Time.parse('2024-08-08 18:30:00 UTC') }
          },
          {
            id: 51, number: 14, title: 'Awesome 14',
            created_at: Time.parse('2024-08-04 12:00:00 UTC'),
            pull_request: { merged_at: Time.parse('2024-08-08 18:30:00 UTC') }
          },
          {
            id: 52, number: 16, title: 'Awesome 16',
            created_at: Time.parse('2024-08-06 12:00:00 UTC'),
            pull_request: { merged_at: Time.parse('2024-08-08 18:30:00 UTC') }
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12',
      body: { id: 50, number: 12, additions: 10, deletions: 5, changed_files: 1 }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/14',
      body: { id: 51, number: 14, additions: 10, deletions: 5, changed_files: 1 }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/16',
      body: { id: 52, number: 16, additions: 10, deletions: 5, changed_files: 1 }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12/reviews?per_page=100',
      body: [
        {
          id: 22_449_326,
          body: 'Some text 1',
          user: { login: 'yegor257', id: 526_302, type: 'User' },
          state: 'CHANGES_REQUESTED',
          author_association: 'CONTRIBUTOR',
          submitted_at: Time.parse('2024-08-02 22:00:00 UTC')
        }
      ]
    )
    stub_request(:get, 'https://api.github.com/repos/foo/foo/pulls/14/reviews?per_page=100').to_return(
      status: 404,
      body: { message: 'Not Found' }.to_json,
      headers: { 'Content-Type': 'application/json', 'X-RateLimit-Remaining' => '999' }
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/16/reviews?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/12/comments?per_page=100', body: [])
    stub_github('https://api.github.com/repos/foo/foo/pulls/16/comments?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'quality'
    f.qos_days = 7
    f.qos_interval = 3
    Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      f = fb.query('(eq what "quality-of-service")').each.first
      assert_equal([505_800], f['some_review_time'])
      assert_equal([0, 0], f['some_review_size'])
      assert_equal([1, 0], f['some_reviewers_per_pull'])
      assert_equal([1, 0], f['some_reviews_per_pull'])
    end
  end

  def test_quality_of_service_some_triage_time
    WebMock.disable_net_connect!
    rate_limit_up
    stub_build_repository
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-08-02T21:00:00Z..2024-08-09T21:00:00Z&per_page=100',
      body: { total_count: 0, workflow_runs: [] }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:issue%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    (Date.parse('2024-08-02')..Date.parse('2024-08-09')).each do |date|
      stub_github(
        'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
        "q=repo:foo/foo%20type:issue%20created:*..#{date}%20(closed:%3E=#{date}%20OR%20state:open)",
        body: { total_count: 0, items: [] }
      )
    end
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T20:59:59Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 4, incomplete_results: false,
        items: [
          {
            id: 2_544_140_673,
            number: 40,
            title: 'Issue 40',
            user: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
            labels: [
              { id: 6_937_082_637, name: 'bug', description: "Something isn't working" },
              { id: 6_937_082_658, name: 'help wanted', description: 'Extra attention is needed' }
            ],
            created_at: Time.parse('2024-08-03 12:00:00 UTC')
          },
          {
            id: 2_544_140_680,
            number: 42,
            title: 'Issue 42',
            user: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
            labels: [
              { id: 6_937_082_651, name: 'enhancement', description: 'New feature or request' },
              { id: 6_937_082_658, name: 'help wanted', description: 'Extra attention is needed' }
            ],
            created_at: Time.parse('2024-08-04 17:00:00 UTC')
          },
          {
            id: 2_544_140_685,
            number: 45,
            title: 'Issue 45',
            user: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
            labels: [
              { id: 6_937_082_651, name: 'enhancement', description: 'New feature or request' },
              { id: 6_937_082_658, name: 'help wanted', description: 'Extra attention is needed' }
            ],
            created_at: Time.parse('2024-08-04 18:00:00 UTC')
          },
          {
            id: 2_544_140_688,
            number: 47,
            title: 'Issue 47',
            user: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
            labels: [
              { id: 6_937_082_637, name: 'bug', description: "Something isn't working" },
              { id: 6_937_082_658, name: 'help wanted', description: 'Extra attention is needed' }
            ],
            created_at: Time.parse('2024-08-04 19:00:00 UTC')
          }
        ]
      }
    )
    fb = Factbase.new
    fb.insert.then do |f|
      f.what = 'pmp'
      f.area = 'quality'
      f.qos_days = 7
      f.qos_interval = 3
      f.qos_min_triage_seconds = 60
    end
    insert_label_was_attached_fact(
      fb, where: 'gitlab', repository: 42, issue: 40, when: Time.parse('2024-08-04 11:10:00 UTC'), label: 'bug'
    )
    fb.with(
      what: 'label-was-attached', where: 'github', repository: 42, issue: 40, label: 'bug',
      when: Time.parse('2024-08-04 11:10:00 UTC'), tombstone: 'yes'
    )
    insert_label_was_attached_fact(
      fb, where: 'github', repository: 40, issue: 40, when: Time.parse('2024-08-04 11:10:00 UTC'), label: 'bug'
    )
    insert_label_was_attached_fact(
      fb, where: 'github', repository: 42, issue: 39, when: Time.parse('2024-08-04 11:10:00 UTC'), label: 'bug'
    )
    insert_label_was_attached_fact(
      fb, where: 'github', repository: 42, issue: 40, when: Time.parse('2024-08-04 11:10:00 UTC'), label: 'help wanted'
    )
    insert_label_was_attached_fact(
      fb, where: 'github', repository: 42, issue: 40, when: Time.parse('2024-08-04 13:10:00 UTC'), label: 'enhancement'
    )
    insert_label_was_attached_fact(
      fb, where: 'github', repository: 42, issue: 40, when: Time.parse('2024-08-04 12:30:00 UTC'), label: 'bug'
    )
    insert_label_was_attached_fact(fb, where: 'github', repository: 42, issue: 42, label: 'bug')
    insert_label_was_attached_fact(fb, where: 'github', repository: 42, issue: 42, label: 'enhancement')
    insert_label_was_attached_fact(
      fb, where: 'github', repository: 42, issue: 42, when: Time.parse('2024-08-04 19:00:00 UTC'), label: 'enhancement'
    )
    insert_label_was_attached_fact(
      fb, where: 'github', repository: 42, issue: 45, when: Time.parse('2024-08-06 11:00:00 UTC'), label: 'enhancement'
    )
    Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      f = fb.query('(eq what "quality-of-service")').each.first
      assert_equal(Time.parse('2024-08-02 21:00:00 UTC'), f.since)
      assert_equal(Time.parse('2024-08-09 21:00:00 UTC'), f.when)
      assert_equal([88_200, 7_200, 147_600], f['some_triage_time'])
    end
  end

  def test_some_triage_time_filters_auto_labels
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_build_repository
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-08-02T21:00:00Z..2024-08-09T21:00:00Z&per_page=100',
      body: { total_count: 0, workflow_runs: [] }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:issue%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    (Date.parse('2024-08-02')..Date.parse('2024-08-09')).each do |date|
      stub_github(
        'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
        "q=repo:foo/foo%20type:issue%20created:*..#{date}%20(closed:%3E=#{date}%20OR%20state:open)",
        body: { total_count: 0, items: [] }
      )
    end
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T20:59:59Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [
          {
            id: 2_544_140_700,
            number: 50,
            title: 'Issue 50',
            user: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
            labels: [
              { id: 6_937_082_637, name: 'bug', description: "Something isn't working" }
            ],
            created_at: Time.parse('2024-08-04 12:00:00 UTC')
          }
        ]
      }
    )
    fb = Factbase.new
    fb.insert.then do |f|
      f.what = 'pmp'
      f.area = 'quality'
      f.qos_days = 7
      f.qos_interval = 3
      f.qos_min_triage_seconds = 60
    end
    insert_label_was_attached_fact(
      fb, where: 'github', repository: 42, issue: 50, when: Time.parse('2024-08-04 12:00:01 UTC'), label: 'bug'
    )
    insert_label_was_attached_fact(
      fb, where: 'github', repository: 42, issue: 50, when: Time.parse('2024-08-04 14:00:00 UTC'), label: 'enhancement'
    )
    Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      f = fb.query('(eq what "quality-of-service")').each.first
      assert_nil(f['some_triage_time'])
    end
  end

  def test_some_triage_time_threshold_configurable
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_build_repository
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-08-02T21:00:00Z..2024-08-09T21:00:00Z&per_page=100',
      body: { total_count: 0, workflow_runs: [] }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:issue%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    (Date.parse('2024-08-02')..Date.parse('2024-08-09')).each do |date|
      stub_github(
        'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
        "q=repo:foo/foo%20type:issue%20created:*..#{date}%20(closed:%3E=#{date}%20OR%20state:open)",
        body: { total_count: 0, items: [] }
      )
    end
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T20:59:59Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [
          {
            id: 2_544_140_701,
            number: 51,
            title: 'Issue 51',
            user: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
            labels: [
              { id: 6_937_082_637, name: 'bug', description: "Something isn't working" }
            ],
            created_at: Time.parse('2024-08-04 12:00:00 UTC')
          }
        ]
      }
    )
    fb = Factbase.new
    fb.insert.then do |f|
      f.what = 'pmp'
      f.area = 'quality'
      f.qos_days = 7
      f.qos_interval = 3
      f.qos_min_triage_seconds = 7_200
    end
    insert_label_was_attached_fact(
      fb, where: 'github', repository: 42, issue: 51, when: Time.parse('2024-08-04 13:00:00 UTC'), label: 'bug'
    )
    Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      f = fb.query('(eq what "quality-of-service")').each.first
      assert_nil(f['some_triage_time'])
    end
  end

  def test_some_triage_time_uses_default_threshold
    WebMock.disable_net_connect!
    rate_limit_up
    stub_build_repository
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-08-02T21:00:00Z..2024-08-09T21:00:00Z&per_page=100',
      body: { total_count: 0, workflow_runs: [] }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:issue%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    (Date.parse('2024-08-02')..Date.parse('2024-08-09')).each do |date|
      stub_github(
        'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
        "q=repo:foo/foo%20type:issue%20created:*..#{date}%20(closed:%3E=#{date}%20OR%20state:open)",
        body: { total_count: 0, items: [] }
      )
    end
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T20:59:59Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 2, incomplete_results: false,
        items: [
          {
            id: 2_544_140_710,
            number: 60,
            title: 'Issue 60',
            user: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
            labels: [
              { id: 6_937_082_637, name: 'bug', description: "Something isn't working" }
            ],
            created_at: Time.parse('2024-08-04 12:00:00 UTC')
          },
          {
            id: 2_544_140_711,
            number: 61,
            title: 'Issue 61',
            user: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
            labels: [
              { id: 6_937_082_637, name: 'bug', description: "Something isn't working" }
            ],
            created_at: Time.parse('2024-08-04 12:00:00 UTC')
          }
        ]
      }
    )
    fb = Factbase.new
    fb.insert.then do |f|
      f.what = 'pmp'
      f.area = 'quality'
      f.qos_days = 7
      f.qos_interval = 3
    end
    insert_label_was_attached_fact(
      fb, where: 'github', repository: 42, issue: 60, when: Time.parse('2024-08-04 12:00:59 UTC'), label: 'bug'
    )
    insert_label_was_attached_fact(
      fb, where: 'github', repository: 42, issue: 61, when: Time.parse('2024-08-04 12:01:00 UTC'), label: 'bug'
    )
    Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      f = fb.query('(eq what "quality-of-service")').each.first
      assert_equal([60.0], f['some_triage_time'])
    end
  end

  def test_some_triage_time_mixes_kept_and_filtered
    WebMock.disable_net_connect!
    rate_limit_up
    stub_build_repository
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-08-02T21:00:00Z..2024-08-09T21:00:00Z&per_page=100',
      body: { total_count: 0, workflow_runs: [] }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:issue%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    (Date.parse('2024-08-02')..Date.parse('2024-08-09')).each do |date|
      stub_github(
        'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
        "q=repo:foo/foo%20type:issue%20created:*..#{date}%20(closed:%3E=#{date}%20OR%20state:open)",
        body: { total_count: 0, items: [] }
      )
    end
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T20:59:59Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 2, incomplete_results: false,
        items: [
          {
            id: 2_544_140_720,
            number: 70,
            title: 'Issue 70',
            user: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
            labels: [
              { id: 6_937_082_637, name: 'bug', description: "Something isn't working" }
            ],
            created_at: Time.parse('2024-08-04 12:00:00 UTC')
          },
          {
            id: 2_544_140_721,
            number: 71,
            title: 'Issue 71',
            user: { login: 'yegor256', id: 526_301, type: 'User', site_admin: false },
            labels: [
              { id: 6_937_082_651, name: 'enhancement', description: 'New feature or request' }
            ],
            created_at: Time.parse('2024-08-04 12:00:00 UTC')
          }
        ]
      }
    )
    fb = Factbase.new
    fb.insert.then do |f|
      f.what = 'pmp'
      f.area = 'quality'
      f.qos_days = 7
      f.qos_interval = 3
      f.qos_min_triage_seconds = 60
    end
    insert_label_was_attached_fact(
      fb, where: 'github', repository: 42, issue: 70, when: Time.parse('2024-08-04 12:00:01 UTC'), label: 'bug'
    )
    insert_label_was_attached_fact(
      fb, where: 'github', repository: 42, issue: 71, when: Time.parse('2024-08-04 14:00:00 UTC'), label: 'enhancement'
    )
    Time.stub(:now, Time.parse('2024-08-09 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      f = fb.query('(eq what "quality-of-service")').each.first
      assert_equal([7_200.0], f['some_triage_time'])
    end
  end

  def test_quality_of_service_fill_up_abandoned_facts
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_build_repository
    stub_workflow_runs(
      [
        {
          id: 42,
          name: 'copyrights',
          head_branch: 'master',
          head_sha: '7d34c53e6743944dbf6fc729b1066bcbb3b18443',
          event: 'push',
          status: 'completed',
          conclusion: 'success',
          workflow_id: 42,
          created_at: Time.now - rand(10_000),
          updated_at: Time.now - rand(10_000) + 100,
          run_started_at: Time.now - rand(10_000),
          repository: {
            id: 1, full_name: 'foo/foo', default_branch: 'master', private: false,
            owner: { login: 'foo', id: 526_301, site_admin: false },
            created_at: Time.now - rand(10_000),
            updated_at: Time.now - rand(10_000),
            pushed_at: Time.now - rand(10_000),
            size: 470, stargazers_count: 1, watchers_count: 1,
            language: 'Ruby', forks_count: 0, archived: false,
            open_issues_count: 6, license: { key: 'mit', name: 'MIT License' },
            visibility: 'public', forks: 0, open_issues: 6, watchers: 1
          }
        }
      ]
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/12/comments?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-07-02',
      body: {
        total_count: 2, incomplete_results: false,
        items: [{ id: 42, number: 10, title: 'Awesome 10' }, { id: 43, number: 11, title: 'Awesome 11' }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 2, incomplete_results: false,
        items: [{ id: 42, number: 10, title: 'Awesome 10' }, { id: 43, number: 11, title: 'Awesome 11' }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-07-02T22:00:00Z..2024-07-09T22:00:00Z',
      body: {
        total_count: 2, incomplete_results: false,
        items: [{ id: 42, number: 10, title: 'Awesome 10' }, { id: 43, number: 11, title: 'Awesome 11' }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-07-02T21:00:00Z..2024-07-09T20:59:59Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-07-02T21:00:00Z..2024-07-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-07-02T22:00:00Z..2024-07-09T21:59:59Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-07-02T22:00:00Z..2024-07-09T22:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:2024-07-02T22:00:00Z..2024-07-09T22:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    fb.insert.then do |f|
      f.what = 'pmp'
      f.area = 'quality'
      f.qos_days = 7
      f.qos_interval = 3
    end
    fb.insert.then do |f|
      f._id = 1
      f._time = Time.parse('2024-07-09 21:00:00 UTC')
      f._version = '0.10.0/0.41.0/'
      f.what = 'quality-of-service'
      f.when = Time.parse('2024-07-09 21:00:00 UTC')
      f.since = Time.parse('2024-07-02 21:00:00 UTC')
      [].each { f.some_release_hoc_size = _1 }
      [].each { f.some_release_commits_size = _1 } # rubocop:disable Style/CombinableLoops
      [0].each { f.some_triage_time = _1 }
      [].each { f.some_release_interval = _1 }
      [1, 2, 3].each { f.some_backlog_size = _1 }
      [43_200].each { f.some_issue_lifetime = _1 }
      [90_000].each { f.some_pull_lifetime = _1 }
      [1, 2].each { f.some_build_success_rate = _1 }
      [900.0].each { f.some_build_duration = _1 }
      [3, 2, 1].each { f.some_build_mttr = _1 }
      [10_800].each { f.some_review_time = _1 }
      [].each { f.some_review_size = _1 }
      [1].each { f.some_reviewers_per_pull = _1 }
      [1].each { f.some_reviews_per_pull = _1 } # rubocop:disable Style/CombinableLoops
      [100].each { f.some_merged_pulls = _1 }
      [1].each { f.some_unmerged_pulls = _1 }
    end
    fb.insert.then do |f|
      f._id = 2
      f._time = Time.parse('2024-07-09 22:00:00 UTC')
      f._version = '0.10.0/0.41.0/'
      f.what = 'quality-of-service'
      f.when = Time.parse('2024-07-09 22:00:00 UTC')
      f.since = Time.parse('2024-07-02 22:00:00 UTC')
      [].each { f.some_release_hoc_size = _1 }
      [].each { f.some_release_commits_size = _1 } # rubocop:disable Style/CombinableLoops
      [0].each { f.some_triage_time = _1 }
      [].each { f.some_release_interval = _1 }
      [1, 2, 3].each { f.some_backlog_size = _1 }
      [43_200].each { f.some_issue_lifetime = _1 }
      [90_000].each { f.some_pull_lifetime = _1 }
      [1, 2].each { f.some_build_success_rate = _1 }
      [900.0].each { f.some_build_duration = _1 }
      [3, 2, 2].each { f.some_build_mttr = _1 }
      [10_800].each { f.some_review_time = _1 }
      [].each { f.some_review_size = _1 }
      [1].each { f.some_reviewers_per_pull = _1 }
      [1].each { f.some_reviews_per_pull = _1 } # rubocop:disable Style/CombinableLoops
      [17].each { f.some_pull_hoc_size = _1 }
      [200].each { f.some_pull_files_size = _1 }
    end
    Time.stub(:now, Time.parse('2024-07-09 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      first, second, * = fb.query('(eq what "quality-of-service")').each.sort_by(&:when)
      assert_equal(Time.parse('2024-07-02 21:00:00 UTC'), first.since)
      assert_equal(Time.parse('2024-07-09 21:00:00 UTC'), first.when)
      assert_equal([3, 2, 1], first['some_build_mttr'])
      assert_nil(first['some_pull_hoc_size'])
      assert_nil(first['some_pull_files_size'])
      assert_equal([100], first['some_merged_pulls'])
      assert_equal([1], first['some_unmerged_pulls'])
      assert_equal(Time.parse('2024-07-02 22:00:00 UTC'), second.since)
      assert_equal(Time.parse('2024-07-09 22:00:00 UTC'), second.when)
      assert_equal([3, 2, 2], second['some_build_mttr'])
      assert_equal([17], second['some_pull_hoc_size'])
      assert_equal([200], second['some_pull_files_size'])
      assert_equal([100], first['some_merged_pulls'])
      assert_equal([1], first['some_unmerged_pulls'])
    end
  end

  def test_fill_up_abandoned_facts_with_absent_since
    WebMock.disable_net_connect!
    rate_limit_up
    stub_build_repository
    stub_workflow_runs(
      [
        {
          id: 42,
          name: 'copyrights',
          head_branch: 'master',
          head_sha: '7d34c53e6743944dbf6fc729b1066bcbb3b18443',
          event: 'push',
          status: 'completed',
          conclusion: 'success',
          workflow_id: 42,
          created_at: Time.now - rand(10_000),
          updated_at: Time.now - rand(10_000) + 100,
          run_started_at: Time.now - rand(10_000),
          repository: {
            id: 1, full_name: 'foo/foo', default_branch: 'master', private: false,
            owner: { login: 'foo', id: 526_301, site_admin: false },
            created_at: Time.now - rand(10_000),
            updated_at: Time.now - rand(10_000),
            pushed_at: Time.now - rand(10_000),
            size: 470, stargazers_count: 1, watchers_count: 1,
            language: 'Ruby', forks_count: 0, archived: false,
            open_issues_count: 6, license: { key: 'mit', name: 'MIT License' },
            visibility: 'public', forks: 0, open_issues: 6, watchers: 1
          }
        }
      ]
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/12/comments?per_page=100', body: [])
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 2, incomplete_results: false,
        items: [{ id: 42, number: 10, title: 'Awesome 10' }, { id: 43, number: 11, title: 'Awesome 11' }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T20:59:59Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [
          {
            id: 50, number: 12, title: 'Awesome 12',
            pull_request: { merged_at: Time.parse('2024-08-04 18:30:00 UTC') }
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [
          {
            id: 50, number: 12, title: 'Awesome 12',
            pull_request: { merged_at: Time.parse('2024-08-04 18:30:00 UTC') }
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-08-02',
      body: {
        total_count: 2, incomplete_results: false,
        items: [{ id: 42, number: 10, title: 'Awesome 10' }, { id: 43, number: 11, title: 'Awesome 11' }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:%3E2024-07-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2024-08-10%20(closed:%3E=2024-08-10%20OR%20state:open)',
      body: { total_count: 0, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-07-12..2024-07-12',
      body: { total_count: 0, items: [] }
    )
    fb = Factbase.new
    fb.insert.then do |f|
      f.what = 'pmp'
      f.area = 'quality'
      f.qos_days = 7
      f.qos_interval = 3
    end
    fb.insert.then do |f|
      f._id = 1
      f._time = Time.parse('2024-08-09 21:00:00 UTC')
      f._version = '0.10.0/0.41.0/'
      f.what = 'quality-of-service'
    end
    fb.insert.then do |f|
      f._id = 2
      f._time = Time.parse('2024-08-09 21:00:00 UTC')
      f._version = '0.10.0/0.41.0/'
      f.what = 'quality-of-service'
      f.since = Time.parse('2024-08-02 21:00:00 UTC')
      f.when = Time.parse('2024-08-09 21:00:00 UTC')
    end
    Time.stub(:now, Time.parse('2024-08-10 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      fs = fb.query('(eq what "quality-of-service")').each.sort_by(&:_time)
      assert_equal(2, fs.size)
      first, second = fs
      assert_nil(first['since'])
      assert_nil(first['when'])
      assert_equal(Time.parse('2024-08-02 21:00:00 UTC'), second.since)
      assert_equal(Time.parse('2024-08-09 21:00:00 UTC'), second.when)
      assert_equal([1], second['some_build_success_rate'])
      assert_equal([900], second['some_build_duration'])
      assert_nil(second['some_build_mttr'])
      assert_equal([17], second['some_pull_hoc_size'])
      assert_equal([3], second['some_pull_files_size'])
      assert_nil(second['some_triage_time'])
      refute_nil(second['some_backlog_size'])
      assert_nil(second['some_release_interval'])
      assert_equal([1], second['some_merged_pulls'])
      assert_equal([1], second['some_unmerged_pulls'])
      assert_nil(second['some_issue_lifetime'])
      assert_nil(second['some_pull_lifetime'])
      assert_equal([10_800], second['some_review_time'])
      assert_equal([0], second['some_review_size'])
      assert_equal([1], second['some_reviewers_per_pull'])
      assert_equal([1], second['some_reviews_per_pull'])
      assert_nil(second['some_release_hoc_size'])
      assert_nil(second['some_release_commits_size'])
    end
  end

  def test_fill_up_abandoned_facts_absent_qos_days
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_build_repository
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02T21:00:00Z..2024-08-30T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2024-08-02',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_workflow_runs(
      [
        {
          id: 42,
          name: 'copyrights',
          head_branch: 'master',
          head_sha: '7d34c53e6743944dbf6fc729b1066bcbb3b18443',
          event: 'push',
          status: 'completed',
          conclusion: 'success',
          workflow_id: 42,
          created_at: Time.now - rand(10_000),
          updated_at: Time.now - rand(10_000) + 100,
          run_started_at: Time.now - rand(10_000),
          repository: {
            id: 1, full_name: 'foo/foo', default_branch: 'master', private: false,
            owner: { login: 'foo', id: 526_301, site_admin: false },
            created_at: Time.now - rand(10_000),
            updated_at: Time.now - rand(10_000),
            pushed_at: Time.now - rand(10_000),
            size: 470, stargazers_count: 1, watchers_count: 1,
            language: 'Ruby', forks_count: 0, archived: false,
            open_issues_count: 6, license: { key: 'mit', name: 'MIT License' },
            visibility: 'public', forks: 0, open_issues: 6, watchers: 1
          }
        }
      ]
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-08-02T21:00:00Z..2024-08-30T21:00:00Z&per_page=100',
      body: { total_count: 1, workflow_runs: [] }
    )
    stub_github('https://api.github.com/repos/foo/foo/pulls/12/comments?per_page=100', body: [])
    (Date.parse('2024-08-10')..Date.parse('2024-09-01')).each do |date|
      stub_github(
        'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
        "q=repo:foo/foo%20type:issue%20created:*..#{date}%20(closed:%3E=#{date}%20OR%20state:open)",
        body: { total_count: 0, items: [] }
      )
    end
    fb = Factbase.new
    fb.insert.then do |f|
      f.what = 'pmp'
      f.area = 'quality'
      f.qos_interval = 3
    end
    fb.insert.then do |f|
      f._id = 1
      f._time = Time.parse('2024-08-30 21:00:00 UTC')
      f._version = '0.10.0/0.41.0/'
      f.what = 'quality-of-service'
      f.since = Time.parse('2024-08-02 21:00:00 UTC')
      f.when = Time.parse('2024-08-30 21:00:00 UTC')
    end
    Time.stub(:now, Time.parse('2024-09-01 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      f = fb.query('(eq what "quality-of-service")').each.first
      assert_equal(Time.parse('2024-08-02 21:00:00 UTC'), f.since)
      assert_equal(Time.parse('2024-08-30 21:00:00 UTC'), f.when)
      assert_nil(f['some_release_commits_size'])
    end
  end

  def test_quality_of_service_some_backlog_size
    WebMock.disable_net_connect!
    rate_limit_up
    stub_build_repository
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2025-08-22%20(closed:%3E=2025-08-22%20OR%20state:open)',
      body: {
        total_count: 1,
        items: [
          { number: 5, created_at: Time.parse('2025-08-10 10:10 UTC'), closed_at: nil }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2025-08-23%20(closed:%3E=2025-08-23%20OR%20state:open)',
      body: {
        total_count: 2,
        items: [
          { number: 5, created_at: Time.parse('2025-08-10 10:10 UTC'), closed_at: nil },
          { number: 7, created_at: Time.parse('2025-08-23 10:10 UTC'), closed_at: Time.parse('2025-08-25 12:10 UTC') }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2025-08-24%20(closed:%3E=2025-08-24%20OR%20state:open)',
      body: {
        total_count: 2,
        items: [
          { number: 5, created_at: Time.parse('2025-08-10 10:10 UTC'), closed_at: nil },
          { number: 7, created_at: Time.parse('2025-08-23 10:10 UTC'), closed_at: Time.parse('2025-08-25 12:10 UTC') }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2025-08-25%20(closed:%3E=2025-08-25%20OR%20state:open)',
      body: {
        total_count: 2,
        items: [
          { number: 5, created_at: Time.parse('2025-08-10 10:10 UTC'), closed_at: nil },
          { number: 7, created_at: Time.parse('2025-08-23 10:10 UTC'), closed_at: Time.parse('2025-08-25 12:10 UTC') }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2025-08-26%20(closed:%3E=2025-08-26%20OR%20state:open)',
      body: {
        total_count: 2,
        items: [
          { number: 5, created_at: Time.parse('2025-08-10 10:10 UTC'), closed_at: nil },
          { number: 8, created_at: Time.parse('2025-08-26 10:10 UTC'), closed_at: Time.parse('2025-08-26 12:10 UTC') }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2025-08-27%20(closed:%3E=2025-08-27%20OR%20state:open)',
      body: {
        total_count: 1,
        items: [
          { number: 5, created_at: Time.parse('2025-08-10 10:10 UTC'), closed_at: nil }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2025-08-28%20(closed:%3E=2025-08-28%20OR%20state:open)',
      body: {
        total_count: 1,
        items: [
          { number: 5, created_at: Time.parse('2025-08-10 10:10 UTC'), closed_at: nil }
        ]
      }
    )
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2025-08-21T21:00:00Z..2025-08-28T21:00:00Z&per_page=100',
      body: { total_count: 0, workflow_runs: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2025-08-21T21:00:00Z..2025-08-28T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2025-08-21T21:00:00Z..2025-08-28T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:pr%20closed:%3E2025-08-21',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2025-08-21T21:00:00Z..2025-08-28T20:59:59Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2025-08-21T21:00:00Z..2025-08-28T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:2025-08-21T21:00:00Z..2025-08-28T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2025-08-21T21:00:00Z..2025-08-28T21:00:00Z',
      body: { total_count: 0, incomplete_results: false, items: [] }
    )
    fb = Factbase.new
    fb.insert.then do |f|
      f.what = 'pmp'
      f.area = 'quality'
      f.qos_days = 7
      f.qos_interval = 3
    end
    Time.stub(:now, Time.parse('2025-08-28 21:00:00 UTC')) do
      load_it('quality-of-service', fb)
      f = fb.query('(eq what "quality-of-service")').each.first
      assert_equal([1, 2, 2, 2, 2, 1, 1], f['some_backlog_size'])
    end
  end

  def test_stops_backlog_searches_on_quota_consumed
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { resources: { search: { remaining: 0, limit: 30 } }, rate: { remaining: 1000, limit: 1000 } }.to_json,
      headers: { 'Content-Type': 'application/json', 'X-RateLimit-Remaining' => '999' }
    )
    $global = {}
    $local = {}
    $judge = 'quality-of-service'
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    $loog = Loog::NULL
    $epoch = Time.now
    $kickoff = Time.now
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo', archived: false })
    url =
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2025-08-22%20(closed:%3E=2025-08-22%20OR%20state:open)'
    load(File.join(__dir__, '../../judges/quality-of-service/some_backlog_size.rb'))
    Jp.qoreset
    fb = Factbase.new
    fb.insert.then do |f|
      f.what = 'quality-of-service'
      f.since = Time.parse('2025-08-21 21:00:00 UTC')
      f.when = Time.parse('2025-08-28 21:00:00 UTC')
      assert_equal({}, some_backlog_size(f))
    end
    assert_not_requested(:get, url)
  end

  def test_quality_of_service_fix_gap
    WebMock.disable_net_connect!
    rate_limit_up
    stub_build_repository
    stub_github('https://api.github.com/repos/foo/foo/releases?per_page=100', body: [])
    %w[
      2025-09-01T15:00:00Z..2025-09-05T15:00:00Z
      2025-09-15T15:00:00Z..2025-09-25T15:00:00Z
      2025-09-05T15:00:00Z..2025-09-15T15:00:00Z
    ].each do |period|
      stub_github(
        'https://api.github.com/search/issues?per_page=100&' \
        "q=repo:foo/foo%20type:issue%20closed:#{period}",
        body: { total_count: 0, incomplete_results: false, items: [] }
      )
      stub_github(
        'https://api.github.com/search/issues?per_page=100&' \
        "q=repo:foo/foo%20type:issue%20created:#{period}",
        body: { total_count: 0, incomplete_results: false, items: [] }
      )
      stub_github(
        'https://api.github.com/search/issues?per_page=100&' \
        "q=repo:foo/foo%20type:pr%20closed:#{period}",
        body: { total_count: 0, incomplete_results: false, items: [] }
      )
      stub_github(
        'https://api.github.com/search/issues?per_page=100&' \
        "q=repo:foo/foo%20type:pr%20is:merged%20closed:#{period}",
        body: { total_count: 0, incomplete_results: false, items: [] }
      )
      stub_github(
        'https://api.github.com/search/issues?per_page=100&' \
        "q=repo:foo/foo%20type:pr%20is:unmerged%20closed:#{period}",
        body: { total_count: 0, incomplete_results: false, items: [] }
      )
      stub_github(
        "https://api.github.com/repos/foo/foo/actions/runs?created=#{period}&per_page=100",
        body: { total_count: 0, workflow_runs: [] }
      )
    end
    %w[
      2025-09-01T15:00:00Z..2025-09-05T14:59:59Z
      2025-09-15T15:00:00Z..2025-09-25T14:59:59Z
      2025-09-05T15:00:00Z..2025-09-15T14:59:59Z
    ].each do |period|
      stub_github(
        'https://api.github.com/search/issues?per_page=100&' \
        "q=repo:foo/foo%20type:pr%20is:merged%20closed:#{period}",
        body: { total_count: 0, incomplete_results: false, items: [] }
      )
    end
    %w[
      2025-09-01 2025-09-02 2025-09-03 2025-09-04 2025-09-05
      2025-09-19 2025-09-20 2025-09-21 2025-09-22 2025-09-23 2025-09-24 2025-09-25
      2025-09-06 2025-09-07 2025-09-08 2025-09-09 2025-09-10 2025-09-11 2025-09-12 2025-09-13 2025-09-14 2025-09-15
    ].each do |date|
      stub_github(
        'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
        "q=repo:foo/foo%20type:issue%20created:*..#{date}%20(closed:%3E=#{date}%20OR%20state:open)",
        body: { total_count: 0, items: [] }
      )
    end
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'quality'
    f.qos_days = 7
    fb.with(
      _id: 1, what: 'quality-of-service',
      since: Time.parse('2025-09-01 15:00:00 UTC'), when: Time.parse('2025-09-05 15:00:00 UTC')
    ).with(
      _id: 2, what: 'quality-of-service',
      since: Time.parse('2025-09-15 15:00:00 UTC'), when: Time.parse('2025-09-25 15:00:00 UTC')
    )
    Time.stub(:now, Time.parse('2025-09-22 15:00:00 UTC')) do
      load_it('quality-of-service', fb)
      assert(
        fb.one?(
          what: 'quality-of-service',
          since: Time.parse('2025-09-05 15:00:00 UTC'),
          when: Time.parse('2025-09-15 15:00:00 UTC')
        )
      )
    end
  end

  def test_some_pull_hoc_size_handles_nil_additions_or_deletions
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_pull_hoc_size.rb'))
    Jp.qoreset
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { |**| false }
    octo.define_singleton_method(:search_issues) do |*|
      {
        total_count: 2, incomplete_results: false,
        items: [
          { id: 42, number: 10, title: 'PR 10', pull_request: { merged_at: Time.parse('2024-08-23 18:30:00 UTC') } },
          { id: 43, number: 11, title: 'PR 11', pull_request: { merged_at: Time.parse('2024-08-23 18:30:00 UTC') } }
        ]
      }
    end
    octo.define_singleton_method(:pull_request) do |_repo, number|
      case number
      when 10 then { id: 42, number: 10, additions: nil, deletions: 5, changed_files: 1 }
      when 11 then { id: 43, number: 11, additions: 10, deletions: nil, changed_files: 2 }
      end
    end
    octo.define_singleton_method(:pull_request_reviews) { |*| [] }
    octo.define_singleton_method(:pull_request_review_comments) { |*| [] }
    octo.define_singleton_method(:off_quota?) { false }
    octo.define_singleton_method(:with_disable_auto_paginate) { |&block| block.call(octo) }
    rl = Object.new
    rl.define_singleton_method(:remaining) { 30 }
    octo.define_singleton_method(:rate_limit) { rl }
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        metrics = some_pull_hoc_size(fact)
        assert_equal([5, 10], metrics[:some_pull_hoc_size])
        assert_equal([1, 2], metrics[:some_pull_files_size])
      end
    end
  end

  def test_some_merged_pulls_distinguishes_merged_and_unmerged
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_merged_pulls.rb'))
    Jp.qoreset
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { |**| false }
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'quality-of-service'
    fact.since = Time.parse('2025-01-01 00:00:00 UTC')
    fact.when = Time.parse('2025-01-08 00:00:00 UTC')
    queries = []
    search =
      proc do |query|
        queries << query
        if query.include?('is:merged')
          { total_count: 42 }
        elsif query.include?('is:unmerged')
          { total_count: 7 }
        end
      end
    result =
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
          Jp.stub(:qosearch, search) do
            some_merged_pulls(fact)
          end
        end
      end
    assert_equal({ some_merged_pulls: [42], some_unmerged_pulls: [7] }, result)
    result[:some_merged_pulls].each { |count| fact.some_merged_pulls = count }
    result[:some_unmerged_pulls].each { |count| fact.some_unmerged_pulls = count }
    assert_equal([42], fact['some_merged_pulls'])
    assert_equal([7], fact['some_unmerged_pulls'])
    assert_equal(2, queries.size)
    assert(queries.any? { |query| query.include?('is:merged') })
    assert(queries.any? { |query| query.include?('is:unmerged') })
  end

  def test_some_merged_pulls_with_multiple_repositories_and_distinct_counts
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_merged_pulls.rb'))
    Jp.qoreset
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { |**| false }
    fact = Factbase.new.insert
    fact.since = Time.parse('2025-01-01 00:00:00 UTC')
    fact.when = Time.parse('2025-01-08 00:00:00 UTC')
    search =
      proc do |query|
        if query.include?('repo:foo/first')
          query.include?('is:merged') ? { total_count: 10 } : { total_count: 3 }
        elsif query.include?('repo:foo/second')
          query.include?('is:merged') ? { total_count: 20 } : { total_count: 5 }
        end
      end
    result =
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, ->(&block) { %w[foo/first foo/second].each(&block) }) do
          Jp.stub(:qosearch, search) do
            some_merged_pulls(fact)
          end
        end
      end
    assert_equal({ some_merged_pulls: [10, 20], some_unmerged_pulls: [3, 5] }, result)
  end

  def test_some_merged_pulls_drops_repository_when_unmerged_search_fails
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_merged_pulls.rb'))
    Jp.qoreset
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { |**| false }
    fact = Factbase.new.insert
    fact.since = Time.parse('2025-01-01 00:00:00 UTC')
    fact.when = Time.parse('2025-01-08 00:00:00 UTC')
    search =
      proc do |query|
        if query.include?('repo:foo/good')
          query.include?('is:merged') ? { total_count: 8 } : { total_count: 2 }
        elsif query.include?('repo:foo/bad')
          query.include?('is:merged') ? { total_count: 14 } : nil
        end
      end
    result =
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, ->(&block) { %w[foo/good foo/bad].each(&block) }) do
          Jp.stub(:qosearch, search) do
            some_merged_pulls(fact)
          end
        end
      end
    assert_equal({ some_merged_pulls: [8], some_unmerged_pulls: [2] }, result)
  end

  def test_some_merged_pulls_drops_repository_when_merged_search_fails
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/quality-of-service/some_merged_pulls.rb'))
    Jp.qoreset
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { |**| false }
    fact = Factbase.new.insert
    fact.since = Time.parse('2025-01-01 00:00:00 UTC')
    fact.when = Time.parse('2025-01-08 00:00:00 UTC')
    search =
      proc do |query|
        if query.include?('repo:foo/bad')
          query.include?('is:merged') ? nil : { total_count: 2 }
        elsif query.include?('repo:foo/good')
          query.include?('is:merged') ? { total_count: 12 } : { total_count: 4 }
        end
      end
    result =
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, ->(&block) { %w[foo/bad foo/good].each(&block) }) do
          Jp.stub(:qosearch, search) do
            some_merged_pulls(fact)
          end
        end
      end
    assert_equal({ some_merged_pulls: [12], some_unmerged_pulls: [4] }, result)
  end

  private

  def stub_build_repository
    stub_github(
      'https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo', default_branch: 'master' }
    )
  end

  def build_client
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { |**| false }
    octo.define_singleton_method(:repository) { |*| { default_branch: 'master' } }
    octo
  end

  def stub_workflow_runs(workflow_runs)
    stub_github(
      'https://api.github.com/repos/foo/foo/actions/runs?created=2024-08-02T21:00:00Z..2024-08-09T21:00:00Z&per_page=100',
      body: {
        total_count: 1,
        workflow_runs:
      }
    )
    workflow_runs.each do |run|
      stub_github(
        "https://api.github.com/repos/foo/foo/actions/runs/#{run[:id]}/timing",
        body: { run_duration_ms: 900_000 }
      )
      stub_github(
        "https://api.github.com/repos/foo/foo/actions/workflows/#{run[:workflow_id]}/runs" \
        '?created=%3E2024-08-09T21:00:00Z&per_page=1&status=success',
        body: { total_count: 0, workflow_runs: [] }
      )
    end
    stub_github(
      'https://api.github.com/repos/foo/foo/releases?per_page=100',
      body: [
        {
          node_id: 'RE_kwDOL6GCO84J7Cen', tag_name: '0.19.0', target_commitish: 'master',
          name: 'just a fake name', draft: false, prerelease: false,
          created_at: Time.now - rand(10_000), published_at: Time.now - rand(10_000), assets: []
        }
      ]
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20closed:2024-08-02T21:00:00Z..2024-08-30T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [{ number: 42, labels: [{ name: 'bug' }] }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20closed:2024-08-02T21:00:00Z..2024-08-30T21:00:00Z',
      body: {
        total_count: 2, incomplete_results: false,
        items: [{ id: 42, number: 10, title: 'Awesome 10' }, { id: 43, number: 11, title: 'Awesome 11' }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:2024-08-02..2024-08-02',
      body: { total_count: 0, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2024-08-03%20(closed:%3E=2024-08-03%20OR%20state:open)',
      body: { total_count: 0, items: [] }
    )
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2024-08-04%20(closed:%3E=2024-08-04%20OR%20state:open)',
      body: {
        total_count: 1,
        items: [
          { number: 5, created_at: '2024-08-04 10:10 UTC', closed_at: nil }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2024-08-05%20(closed:%3E=2024-08-05%20OR%20state:open)',
      body: {
        total_count: 2,
        items: [
          { number: 5, created_at: '2024-08-04 10:10 UTC', closed_at: nil },
          { number: 6, created_at: '2024-08-05 10:10 UTC', closed_at: '2024-08-05 12:10 UTC' }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2024-08-06%20(closed:%3E=2024-08-06%20OR%20state:open)',
      body: {
        total_count: 3,
        items: [
          { number: 5, created_at: '2024-08-04 10:10 UTC', closed_at: nil },
          { number: 6, created_at: '2024-08-05 10:10 UTC', closed_at: '2024-08-05 12:10 UTC' },
          { number: 7, created_at: '2024-08-06 10:10 UTC', closed_at: '2024-08-08 12:10 UTC' },
          { number: 8, created_at: '2024-08-06 10:10 UTC', closed_at: '2024-08-09 12:10 UTC' }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2024-08-07%20(closed:%3E=2024-08-07%20OR%20state:open)',
      body: {
        total_count: 4,
        items: [
          { number: 5, created_at: '2024-08-04 10:10 UTC', closed_at: nil },
          { number: 6, created_at: '2024-08-05 10:10 UTC', closed_at: '2024-08-05 12:10 UTC' },
          { number: 7, created_at: '2024-08-06 10:10 UTC', closed_at: '2024-08-08 12:10 UTC' },
          { number: 8, created_at: '2024-08-06 10:10 UTC', closed_at: '2024-08-09 12:10 UTC' },
          { number: 9, created_at: '2024-08-07 10:10 UTC', closed_at: '2024-08-09 12:10 UTC' }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2024-08-08%20(closed:%3E=2024-08-08%20OR%20state:open)',
      body: {
        total_count: 4,
        items: [
          { number: 5, created_at: '2024-08-04 10:10 UTC', closed_at: nil },
          { number: 6, created_at: '2024-08-05 10:10 UTC', closed_at: '2024-08-05 12:10 UTC' },
          { number: 7, created_at: '2024-08-06 10:10 UTC', closed_at: '2024-08-08 12:10 UTC' },
          { number: 8, created_at: '2024-08-06 10:10 UTC', closed_at: '2024-08-09 12:10 UTC' },
          { number: 9, created_at: '2024-08-07 10:10 UTC', closed_at: '2024-08-09 12:10 UTC' }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?advanced_search=true&per_page=100&' \
      'q=repo:foo/foo%20type:issue%20created:*..2024-08-09%20(closed:%3E=2024-08-09%20OR%20state:open)',
      body: {
        total_count: 3,
        items: [
          { number: 5, created_at: '2024-08-04 10:10 UTC', closed_at: nil },
          { number: 6, created_at: '2024-08-05 10:10 UTC', closed_at: '2024-08-05 12:10 UTC' },
          { number: 7, created_at: '2024-08-06 10:10 UTC', closed_at: '2024-08-08 12:10 UTC' },
          { number: 8, created_at: '2024-08-06 10:10 UTC', closed_at: '2024-08-09 12:10 UTC' },
          { number: 9, created_at: '2024-08-07 10:10 UTC', closed_at: '2024-08-09 12:10 UTC' }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false, items: [{ id: 42, number: 10, title: 'Awesome 10' }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:unmerged%20closed:2024-08-02T21:00:00Z..2024-08-30T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false, items: [{ id: 42, number: 10, title: 'Awesome 10' }]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T20:59:59Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [
          {
            id: 50, number: 12, title: 'Awesome 12',
            pull_request: { merged_at: Time.parse('2024-08-04 18:30:00 UTC') }
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-09T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [
          {
            id: 50, number: 12, title: 'Awesome 12',
            pull_request: { merged_at: Time.parse('2024-08-04 18:30:00 UTC') }
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-30T20:59:59Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [
          {
            id: 50, number: 12, title: 'Awesome 12',
            pull_request: { merged_at: Time.parse('2024-08-04 18:30:00 UTC') }
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/search/issues?per_page=100&' \
      'q=repo:foo/foo%20type:pr%20is:merged%20closed:2024-08-02T21:00:00Z..2024-08-30T21:00:00Z',
      body: {
        total_count: 1, incomplete_results: false,
        items: [
          {
            id: 50, number: 12, title: 'Awesome 12',
            pull_request: { merged_at: Time.parse('2024-08-04 18:30:00 UTC') }
          }
        ]
      }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12',
      body: { id: 50, number: 12, additions: 12, deletions: 5, changed_files: 3 }
    )
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/12/reviews?per_page=100',
      body: [
        {
          id: 22_449_329, body: 'Some text 1', state: 'CHANGES_REQUESTED',
          author_association: 'CONTRIBUTOR', submitted_at: Time.parse('2024-08-04 15:30:00 UTC')
        }
      ]
    )
  end

  def insert_label_was_attached_fact(fb, **kwargs)
    fb.insert.then do |f|
      f.what = 'label-was-attached'
      %i[where repository issue when label].each do |prop|
        f.__send__(:"#{prop}=", kwargs[prop]) unless kwargs[prop].nil?
      end
    end
  end
end
