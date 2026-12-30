# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../test__helper'

class TestSomeBuildQuota < Jp::Test
  def test_reports_nothing_when_the_quota_is_gone
    $judge = 'quality-of-service'
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { |**| true }
    octo.define_singleton_method(:repository_workflow_runs) do |*|
      raise(RuntimeError, 'the quota check did not stop us')
    end
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    result =
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, proc { |&b| b.call('foo/foo') }) { some_build_success_rate(fact) }
      end
    assert_empty(result)
  end

  def test_reports_nothing_when_quota_runs_out_during_workflow_usage
    runs = [workflow_run(1, 'success'), workflow_run(2, 'failure')]
    [1, 2, 3].each do |limit|
      calls = 0
      octo =
        quota_octo(runs) do
          calls += 1
          calls > limit
        end
      result = run_with_repos(['foo/foo'], octo)
      assert_empty(result)
    end
  end

  def test_reports_nothing_when_quota_runs_out_on_second_repository
    runs = [workflow_run(1, 'success', '2024-08-04T10:00:00Z')]
    calls = 0
    octo =
      quota_octo(runs) do
        calls += 1
        calls > 3
      end
    result = run_with_repos(%w[foo/foo foo/bar], octo)
    assert_empty(result)
  end

  def test_keeps_unidentified_workflows_out_of_repair_pairs
    runs = [
      workflow_run(1, 'failure', '2024-08-04T10:00:00Z'),
      workflow_run(2, 'failure', '2024-08-04T10:01:00Z'),
      workflow_run(3, 'success', '2024-08-04T10:03:00Z'),
      workflow_run(4, 'success', '2024-08-04T10:05:00Z')
    ]
    runs.first.delete(:workflow_id)
    runs[2][:workflow_id] = nil
    result = run_with_repos(['foo/foo'], quota_octo(runs) { false })
    assert_equal([0, 0, 1, 1], result[:some_build_success_rate])
    assert_equal([5.0] * 4, result[:some_build_duration])
    assert_equal([240.0], result[:some_build_mttr])
  end

  def test_only_seeks_later_runs_of_identifiable_workflows
    runs = [
      workflow_run(31, 'failure').merge(workflow_id: nil),
      workflow_run(32, 'failure').merge(workflow_id: 0),
      workflow_run(33, 'failure')
    ]
    lookups = []
    octo = quota_octo(runs) { false }
    octo.define_singleton_method(:with_disable_auto_paginate) { |&block| block.call(octo) }
    octo.define_singleton_method(:workflow_runs) do |repo, workflow, **|
      lookups << [repo, workflow]
      { total_count: 0, workflow_runs: [] }
    end
    metrics = run_with_repos(['foo/foo'], octo)
    assert_equal([['foo/foo', 9]], lookups)
    assert_equal([0, 0, 0], metrics[:some_build_success_rate])
    assert_empty(metrics[:some_build_mttr])
  end

  def test_samples_each_repository_on_its_own_default_branch
    defaults = { 'foo/foo' => 'stable', 'foo/bar' => 'trunk' }
    trial = Array.new(60) { |i| workflow_run(i + 1, 'success').merge(head_branch: 'feature') }
    octo = quota_octo([]) { false }
    octo.define_singleton_method(:repository) { |repo| { default_branch: defaults.fetch(repo) } }
    stable = workflow_run(61, 'failure')
    octo.define_singleton_method(:repository_workflow_runs) do |repo, **|
      { workflow_runs: trial + [stable.merge(head_branch: defaults.fetch(repo))] }
    end
    metrics = run_with_repos(defaults.keys, octo)
    assert_equal([0, 0], metrics[:some_build_success_rate])
    assert_equal([5.0] * 120, metrics[:some_build_duration])
    assert_empty(metrics[:some_build_mttr])
  end

  def test_excludes_pull_requests_from_a_fork_with_the_same_default_branch_name
    same = workflow_run(1, 'success').merge(event: 'push', head_repository: { id: 42 })
    fork = workflow_run(2, 'success').merge(event: 'pull_request', head_repository: { id: 73 })
    deleted = workflow_run(3, 'success').merge(event: 'pull_request', head_repository: nil)
    octo = quota_octo([same, fork, deleted]) { false }
    metrics = run_with_repos(['foo/foo'], octo)
    assert_equal([1], metrics[:some_build_success_rate])
    assert_equal([5.0, 5.0, 5.0], metrics[:some_build_duration])
  end

  def test_records_metrics_when_quota_remains_available_throughout
    runs = [workflow_run(1, 'success', '2024-08-04T10:00:00Z')]
    octo = quota_octo(runs) { false }
    result = run_with_repos(['foo/foo'], octo)
    assert_equal([1], result[:some_build_success_rate])
    assert_equal([5.0], result[:some_build_duration])
    assert_empty(result[:some_build_mttr])
  end

  private

  def workflow_run(id, conclusion, started_at = '2024-08-04T10:00:00Z')
    {
      id: id,
      workflow_id: 9,
      head_branch: 'master',
      status: 'completed',
      conclusion: conclusion,
      run_started_at: Time.parse(started_at)
    }
  end

  def quota_octo(runs)
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { |**| yield }
    octo.define_singleton_method(:repository) { |*| { id: 42, default_branch: 'master' } }
    octo.define_singleton_method(:repository_workflow_runs) { |*| { workflow_runs: runs } }
    octo.define_singleton_method(:workflow_run_usage) { |*| { run_duration_ms: 5000 } }
    octo
  end

  def run_with_repos(repos, octo)
    $judge = 'quality-of-service'
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => repos.join(',') })
    fact = Struct.new(:since, :when).new(Time.parse('2024-08-02T21:00:00Z'), Time.parse('2024-08-09T21:00:00Z'))
    load(File.join(__dir__, '../../judges/quality-of-service/some_build_success_rate.rb'))
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, proc { |&b| repos.each(&b) }) { some_build_success_rate(fact) }
    end
  end
end
