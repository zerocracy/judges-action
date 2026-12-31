# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require 'octokit'
require_relative '../../judges/quality-of-service/some_build_success_rate'
require_relative '../../judges/quality-of-service/some_pull_hoc_size'
require_relative '../../judges/quality-of-service/some_release_hoc_size'
require_relative '../../judges/quality-of-service/some_release_interval'
require_relative '../../judges/quality-of-service/some_review_time'
require_relative '../../judges/quality-of-service/some_triage_time'
require_relative '../../lib/recovered'
require_relative '../fake_github'
require_relative '../test__helper'

class TestQosRateLimit < Jp::Test
  def setup
    super
    $judge = 'quality-of-service'
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
  end

  def test_pull_hoc_size_stops_after_the_first_refusal
    octo, asked = refusing(:pull_request)
    found = { total_count: 5, items: (1..5).map { |number| { number: } } }
    result = measure(octo, search: found) { some_pull_hoc_size(fact) }
    assert_equal([['foo/foo', 1]], asked)
    assert_empty(result)
  end

  def test_release_interval_stops_after_the_first_repository
    octo, asked = refusing(:releases)
    result = measure(octo, repos: %w[foo/a foo/b foo/c]) { some_release_interval(fact) }
    assert_equal([['foo/a']], asked)
    assert_empty(result)
  end

  def test_release_hoc_size_stops_while_listing_releases
    octo, asked = refusing(:releases)
    result = measure(octo, repos: %w[foo/a foo/b]) { some_release_hoc_size(fact) }
    assert_equal([['foo/a']], asked)
    assert_empty(result)
  end

  def test_release_hoc_size_stops_while_comparing_tags
    octo = client
    octo.define_singleton_method(:releases) do |_repo|
      [
        { tag_name: 'v2', published_at: Time.parse('2024-08-08 00:00:00 UTC') },
        { tag_name: 'v1', published_at: Time.parse('2024-08-03 00:00:00 UTC') }
      ]
    end
    _, asked = refusing(:compare, octo)
    result = measure(octo, repos: %w[foo/a foo/b]) { some_release_hoc_size(fact) }
    assert_equal([['foo/a', 'v1', 'v2']], asked)
    assert_empty(result)
  end

  def test_review_time_stops_after_the_first_pull
    octo, asked = refusing(:pull_request_reviews)
    found = { items: [{ number: 10 }, { number: 11 }] }
    result = measure(octo, search: found) { some_review_time(fact) }
    assert_equal([['foo/foo', 10]], asked)
    assert_empty(result)
  end

  def test_review_time_discards_reviews_when_the_discussion_is_rate_limited
    octo, asked = refusing(:issue_comments)
    octo.define_singleton_method(:pull_request_reviews) { |*| [] }
    octo.define_singleton_method(:review_comments) { |*| [] }
    pull = { comments: 1, pull_request: { merged_at: fact.when } }
    found = { items: [pull.merge(number: 10), pull.merge(number: 11)] }
    result = measure(octo, search: found) { some_review_time(fact) }
    assert_equal([['foo/foo', 10]], asked)
    assert_empty(result)
  end

  def test_triage_time_stops_after_the_first_repository
    octo, asked = refusing(:repo_id_by_name)
    seconds = Struct.new(:value).new(60)
    quality = Struct.new(:qos_min_triage_seconds).new(seconds)
    pmp = Struct.new(:quality).new(quality)
    found = { items: [{ number: 1, created_at: Time.parse('2024-08-03 00:00:00 UTC') }] }
    result =
      Fbe.stub(:pmp, pmp) do
        measure(octo, repos: %w[foo/a foo/b], search: found) { some_triage_time(fact) }
      end
    assert_equal([['foo/a']], asked)
    assert_empty(result)
  end

  def test_build_success_discards_prior_repository_on_rate_limit
    [[403, { message: 'You have exceeded a secondary rate limit.' }], 429].each do |limit|
      result, calls = builds(limit)
      assert_empty(result)
      expected = ['GET /repos/foo/a', listing('a'), 'GET /repos/foo/a/actions/runs/1/timing', 'GET /repos/foo/b']
      assert_equal(expected, calls)
    end
  end

  def test_build_success_propagates_other_client_errors
    assert_raises(Octokit::UnprocessableEntity) { builds(422) }
  end

  def test_build_success_skips_an_ordinary_forbidden_repository
    result, calls = builds(403)
    assert_equal({ some_build_duration: [1.5, 2], some_build_mttr: [], some_build_success_rate: [1, 1] }, result)
    assert_equal('GET /repos/foo/c/actions/runs/1/timing', calls.last)
  end

  def test_recovery_uses_the_first_success_after_the_failure_finished
    octo = failed_build
    finish = fact.when + 10
    octo.define_singleton_method(:workflow_runs) do |*, per_page:, **|
      successes = [finish + 12, finish + 4, finish - 1]
      { total_count: successes.size, workflow_runs: successes.first(per_page).map! { |time| { updated_at: time } } }
    end
    result = measure(octo) { some_build_success_rate(fact) }
    assert_equal({ some_build_duration: [12.5], some_build_mttr: [4], some_build_success_rate: [0] }, result)
  end

  def test_recovery_discards_build_metrics_when_usage_exhausts_the_quota
    spent = false
    octo = failed_build { spent }
    usage =
      lambda do |*|
        spent = true
        { run_duration_ms: 12_500 }
      end
    octo.stub(:workflow_run_usage, usage) do
      result = measure(octo) { some_build_success_rate(fact) }
      assert(spent)
      assert_empty(result)
    end
  end

  def test_recovery_discards_build_metrics_when_the_next_page_is_off_quota
    pages = []
    octo = failed_build { pages.any? }
    finish = fact.when + 12
    octo.define_singleton_method(:workflow_runs) do |*, per_page:, **|
      pages << per_page
      { total_count: 2, workflow_runs: [{ updated_at: finish }] }
    end
    result = measure(octo) { some_build_success_rate(fact) }
    assert_equal([1], pages)
    assert_empty(result)
  end

  def test_build_success_stops_while_listing_workflow_runs
    octo, asked = refusing(:repository_workflow_runs)
    result = measure(octo, repos: %w[foo/a foo/b]) { some_build_success_rate(fact) }
    assert_equal([['foo/a']], asked)
    assert_empty(result)
  end

  def test_build_success_stops_while_reading_run_usage
    octo = client
    started = Time.parse('2024-08-07 10:00:00 UTC')
    octo.define_singleton_method(:repository_workflow_runs) do |*|
      {
        workflow_runs: [1, 2].map do |id|
          {
            id:, status: 'completed', conclusion: 'success', workflow_id: 7,
            run_started_at: started
          }
        end
      }
    end
    _, asked = refusing(:workflow_run_usage, octo)
    result = measure(octo) { some_build_success_rate(fact) }
    assert_equal([['foo/foo', 1]], asked)
    assert_empty(result)
  end

  def test_build_success_stops_when_recovery_is_rate_limited
    octo = client
    started = Time.parse('2024-08-07 10:00:00 UTC')
    octo.define_singleton_method(:repository_workflow_runs) do |*|
      {
        workflow_runs: [10, 11].map do |workflow|
          {
            id: workflow, status: 'completed', conclusion: 'failure', workflow_id: workflow,
            run_started_at: started
          }
        end
      }
    end
    octo.define_singleton_method(:workflow_run_usage) { |*| { run_duration_ms: 1_000 } }
    octo.define_singleton_method(:with_disable_auto_paginate) { |&block| block.call(self) }
    _, asked = refusing(:workflow_runs, octo)
    result = measure(octo) { some_build_success_rate(fact) }
    assert_equal([['foo/foo', 10]], asked)
    assert_empty(result)
  end

  def test_recovered_names_the_rate_limit_instead_of_forbidden
    octo, = refusing(:workflow_runs)
    octo.define_singleton_method(:with_disable_auto_paginate) { |&block| block.call(self) }
    logs = []
    loog = Object.new
    loog.define_singleton_method(:warn) { |message| logs << message }
    Fbe.stub(:octo, octo) do
      assert_raises(Octokit::TooManyRequests) do
        Jp.recovered('foo/foo', 42, Time.parse('2024-08-09 21:00:00 UTC'), judge: 'quality-of-service', loog:)
      end
    end
    assert_match(/API rate limit exhausted/, logs.join)
    refute_match(/Access forbidden/, logs.join)
  end

  private

  def fact
    Struct.new(:since, :when).new(Time.parse('2024-08-02 21:00:00 UTC'), Time.parse('2024-08-09 21:00:00 UTC'))
  end

  def listing(name)
    "GET /repos/foo/#{name}/actions/runs?created=2024-08-02T21%3A00%3A00Z..2024-08-09T21%3A00%3A00Z&per_page=100"
  end

  def builds(response)
    run = { id: 1, status: 'completed', conclusion: 'success', head_branch: 'master', workflow_id: 7 }
    github = Jp::FakeGithub.new(
      'GET /repos/foo/a' => { id: 42, default_branch: 'master' },
      listing('a') => { workflow_runs: [run] },
      'GET /repos/foo/a/actions/runs/1/timing' => { run_duration_ms: 1500 },
      'GET /repos/foo/b' => response,
      'GET /repos/foo/c' => { id: 43, default_branch: 'master' },
      listing('c') => { workflow_runs: [run] },
      'GET /repos/foo/c/actions/runs/1/timing' => { run_duration_ms: 2000 }
    )
    github.run do
      octo = Octokit::Client.new(auto_paginate: true)
      octo.define_singleton_method(:off_quota?) { false }
      result = measure(octo, repos: %w[foo/a foo/b foo/c]) { some_build_success_rate(fact) }
      [result, github.requests]
    end
  end

  def failed_build(&)
    octo = client(&)
    run = {
      id: 1, status: 'completed', conclusion: 'failure', head_branch: 'master',
      workflow_id: 7, run_started_at: fact.when - 2.5
    }
    octo.define_singleton_method(:repository_workflow_runs) { |*| { workflow_runs: [run] } }
    octo.define_singleton_method(:workflow_run_usage) { |*| { run_duration_ms: 12_500 } }
    octo.define_singleton_method(:with_disable_auto_paginate) { |&block| block.call(self) }
    octo
  end

  def client
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { |**| block_given? && yield }
    octo.define_singleton_method(:repository) { |_| { id: 42, default_branch: 'master' } }
    octo
  end

  def rate_limit
    Octokit::TooManyRequests.new(
      method: :get, url: 'https://api.github.com/x', status: 403,
      body: '{"message":"API rate limit exceeded"}'
    )
  end

  def refusing(name, octo = client)
    limit = rate_limit
    asked = []
    octo.define_singleton_method(name) do |*args, **|
      asked << args
      raise(limit)
    end
    [octo, asked]
  end

  def measure(octo, repos: ['foo/foo'], search: nil, &)
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&yielded) { repos.each { |repo| yielded.call(repo) } }) do
        next yield if search.nil?
        Jp.stub(:qosearch, search, &)
      end
    end
  end
end
