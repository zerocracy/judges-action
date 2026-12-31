# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require_relative '../../judges/quality-of-service/some_build_success_rate'
require_relative '../fake_github'
require_relative '../test__helper'

class TestBuildDefaultBranch < Jp::Test
  def test_recovers_an_older_default_branch_failure_hidden_by_the_repository_result_limit
    routes = listings
    metrics, calls = measure(routes)
    assert_equal([0, 1], metrics[:some_build_success_rate])
    assert_equal([1, 2], metrics[:some_build_duration])
    assert_empty(metrics[:some_build_mttr])
    assert_equal(routes.keys.sort, calls.sort)
  end

  def test_leaves_the_sample_pending_if_the_branch_listing_fails
    [403, 429, 500].each do |status|
      routes = listings
      routes[branch] = status
      metrics, calls = measure(routes)
      assert_empty(metrics)
      assert_equal(routes.keys.first(3), calls.uniq)
    end
  end

  def test_a_redirected_listing_leaves_the_sample_pending
    routes = listings
    path = routes.keys[1]
    routes[path] = [301, { message: 'Moved Permanently' }, { 'Location' => '/repositories/42/actions/runs' }]
    routes['GET /repositories/42/actions/runs'] = 204
    routes['GET /rate_limit'] = { rate: { remaining: 1000, limit: 1000 } }
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'org/project' })
    fact = Struct.new(:since, :when).new(Time.utc(2026, 12, 5), Time.utc(2026, 12, 11, 23, 59, 59))
    github = Jp::FakeGithub.new(routes)
    github.run do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('org/project') }) do
        assert_empty(some_build_success_rate(fact), 'an unreadable listing should leave the window pending')
      end
    end
    assert_includes(github.requests, path, 'the repository lookup should succeed before the listing fails')
  end

  def test_an_incomplete_branch_listing_keeps_the_sample_pending
    routes = listings
    routes[branch] = { total_count: 3 }
    metrics, calls = measure(routes)
    assert_includes(calls, branch, 'a large repository requires a separate default branch sample')
    assert_empty(metrics, 'the branch sample cannot be completed')
  end

  def test_a_successful_empty_listing_records_empty_metrics
    routes = listings
    routes[routes.keys[1]] = { total_count: 0, workflow_runs: [] }
    metrics, = measure(routes)
    expected = { some_build_duration: [], some_build_mttr: [], some_build_success_rate: [] }
    assert_equal(expected, metrics, 'the empty list is a complete sample')
  end

  def test_rejects_a_missing_list_on_a_later_repository_page
    routes = listings
    path = routes.keys[1]
    routes['GET /rate_limit'] = { rate: { remaining: 1000, limit: 1000 } }
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'org/project' })
    github = Jp::FakeGithub.new(routes)
    github.run do |uri|
      paginate(routes, uri, path, { total_count: 1002 })
      fact = Struct.new(:since, :when).new(Time.utc(2026, 12, 5), Time.utc(2026, 12, 11, 23, 59, 59))
      Fbe.stub(:unmask_repos, ->(&block) { block.call('org/project') }) do
        assert_empty(some_build_success_rate(fact))
      end
    end
    assert_includes(github.requests, second_page(path))
    refute_includes(github.requests, branch)
  end

  def test_rejects_a_missing_list_on_a_later_branch_page
    routes = listings
    metrics, calls = measure(routes) { |uri| paginate(routes, uri, branch, { total_count: 3 }) }
    assert_equal([*routes.keys.first(3), second_page(branch)], calls)
    assert_empty(metrics)
  end

  def test_includes_a_default_branch_failure_found_only_on_the_next_page
    routes = listings
    older = routes[branch][:workflow_runs].pop
    metrics, calls = measure(routes) { |uri| paginate(routes, uri, branch, { workflow_runs: [older] }) }
    assert_equal([0, 1], metrics[:some_build_success_rate])
    assert_equal([1, 2], metrics[:some_build_duration])
    assert_equal(routes.keys.sort, calls.sort)
  end

  def test_propagates_an_unexpected_client_error
    routes = listings
    routes[branch] = 422
    assert_raises(Octokit::UnprocessableEntity) { measure(routes) }
  end

  def test_leaves_the_sample_pending_when_the_client_exhausts_its_quota_during_the_call
    $loog = Loog::NULL
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { false }
    octo.define_singleton_method(:repository_workflow_runs) { |*| raise(Fbe::OffQuota) }
    Fbe.stub(:octo, octo) do
      assert_nil(Jp.supplement('org/project', 'stable', Time.utc(2026, 1), Time.utc(2026, 2), []))
    end
  end

  def test_uses_a_run_id_once_across_different_representations_of_the_same_pull
    routes = listings
    runs = routes.values[1][:workflow_runs]
    runs[0] = runs.first.merge(head_repository: nil, event: 'pull_request')
    runs[2] = runs.first.merge(name: 'duplicate')
    metrics, calls = measure(routes)
    assert_equal([0, 1], metrics[:some_build_success_rate])
    assert_equal([1, 2], metrics[:some_build_duration])
    assert_equal(routes.keys.sort, calls.sort)
  end

  def test_overlaps_the_oldest_second_of_a_capped_branch_listing_without_repeating_a_run
    routes = listings
    newest, fork, older = routes[branch][:workflow_runs]
    extra = Array.new(999) { |i| fork.merge(id: i + 1003, created_at: newest[:created_at]) }
    routes[branch] = { total_count: 1001, workflow_runs: [newest] + extra }
    routes[branch.sub('11T23%3A59%3A59', '10T12%3A00%3A00')] = {
      total_count: 2, workflow_runs: [newest.merge(name: 'duplicate'), older]
    }
    metrics, calls = measure(routes)
    assert_equal([0, 1], metrics[:some_build_success_rate])
    assert_equal(routes.keys.sort, calls.sort)
  end

  def test_an_unsplittable_branch_listing_does_not_discard_the_other_repository
    routes = listings
    newest = routes[branch][:workflow_runs].first
    same = Array.new(1000) { |i| newest.merge(id: i + 5, status: 'waiting', created_at: '2026-12-11T23:59:59Z') }
    routes[branch] = { total_count: 1001, workflow_runs: same }
    routes.delete('GET /repos/org/project/actions/runs/3/timing')
    routes['GET /repos/org/next'] = { id: 42, default_branch: 'stable' }
    routes["GET /repos/org/next/actions/runs?created=#{range}&per_page=100"] = {
      total_count: 1, workflow_runs: [newest]
    }
    routes['GET /repos/org/next/actions/runs/1/timing'] = { run_duration_ms: 7000 }
    metrics, calls = measure(routes, repos: %w[org/project org/next])
    refute(metrics.key?(:some_build_success_rate))
    assert_equal([1, 2, 7], metrics[:some_build_duration])
    assert_equal(routes.keys.sort, calls.sort)
  end

  def test_avoids_a_second_listing_if_the_repository_query_already_filled_the_default_sample
    routes = listings
    runs = routes.values[1][:workflow_runs]
    (1..59).each do |index|
      id = index + 1
      runs[index] = runs.first.merge(id:)
      routes["GET /repos/org/project/actions/runs/#{id}/timing"] = { run_duration_ms: 1000 }
    end
    metrics, calls = measure(routes)
    assert_equal([1] * 60, metrics[:some_build_success_rate])
    refute_includes(calls, branch)
  end

  def test_checks_the_quota_before_requesting_the_default_branch
    metrics, calls = measure(listings, quota: 2)
    assert_empty(metrics)
    assert_equal(listings.keys.first(2), calls)
  end

  private

  def branch
    "GET /repos/org/project/actions/runs?branch=stable&created=#{range}&per_page=100"
  end

  def second_page(path)
    path.sub('&per_page=', '&page=2&per_page=')
  end

  def paginate(routes, uri, path, second)
    page = second_page(path)
    routes[path] = [200, routes.fetch(path), { 'Link' => %(<#{uri}#{page.delete_prefix('GET ')}>; rel="next") }]
    routes[page] = second
  end

  def range
    '2026-12-05T00%3A00%3A00Z..2026-12-11T23%3A59%3A59Z'
  end

  def listings
    path = 'GET /repos/org/project/actions/runs'
    newest = {
      id: 1, head_branch: 'stable', head_repository: { id: 42 }, workflow_id: 11,
      status: 'completed', conclusion: 'success', run_started_at: '2026-12-10T12:00:00Z',
      created_at: '2026-12-10T12:00:00Z'
    }
    other = newest.merge(id: 2, head_branch: 'feature')
    older = newest.merge(
      id: 3, conclusion: 'failure', run_started_at: '2026-12-06T12:00:00Z', created_at: '2026-12-06T12:00:00Z'
    )
    fork = older.merge(id: 4, head_repository: { id: 99 }, event: 'pull_request')
    cancelled = Array.new(998) { |i| other.merge(id: i + 5, conclusion: 'cancelled') }
    {
      'GET /repos/org/project' => { id: 42, default_branch: 'stable' },
      "#{path}?created=#{range}&per_page=100" => { total_count: 1002, workflow_runs: [newest, other] + cancelled },
      branch => { total_count: 3, workflow_runs: [newest.merge(name: 'duplicate'), fork, older] },
      "#{path}/1/timing" => { run_duration_ms: 1000 },
      "#{path}/2/timing" => { run_duration_ms: 2000 },
      "#{path}/3/timing" => { run_duration_ms: 3000 }
    }
  end

  def measure(routes, quota: 100, repos: ['org/project'])
    $loog = Loog::NULL
    github = Jp::FakeGithub.new(routes)
    fact = Struct.new(:since, :when).new(Time.utc(2026, 12, 5), Time.utc(2026, 12, 11, 23, 59, 59.5))
    github.run do |uri|
      yield(uri) if block_given?
      octo = Octokit::Client.new(auto_paginate: true)
      octo.define_singleton_method(:off_quota?) { (quota -= 1).negative? }
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, ->(&block) { repos.each(&block) }) do
          return [some_build_success_rate(fact), github.requests]
        end
      end
    end
  end
end
