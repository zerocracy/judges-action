# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../../judges/quality-of-service/some_build_success_rate'
require_relative '../fake_github'
require_relative '../test__helper'

class TestBuildReruns < Jp::Test
  def test_a_later_rerun_cannot_turn_an_earlier_failure_into_a_success
    results = measure(2, 1, 'failure')
    assert_equal([[0], [274]], results.values_at(:some_build_success_rate, :some_build_duration))
  end

  def test_the_last_attempt_inside_the_window_may_itself_be_a_rerun
    results = measure(4, 2, 'success')
    assert_equal([[1], [274]], results.values_at(:some_build_success_rate, :some_build_duration))
  end

  def test_an_unavailable_attempt_leaves_the_window_for_retry
    assert_empty(measure(2, 1, nil))
    assert_empty(measure(2, 1, 'failure', complete: false))
  end

  def test_a_run_still_queued_at_the_cutoff_does_not_hide_a_completed_failure
    results = measure(1, 1, 'failure', queued: true)
    assert_equal([[0], [16]], results.values_at(:some_build_success_rate, :some_build_duration))
  end

  def test_skips_a_rerun_when_even_its_first_attempt_started_after_the_cutoff
    results = measure(2, 1, 'failure', queued: true)
    assert_equal([[0], [16]], results.values_at(:some_build_success_rate, :some_build_duration))
  end

  def test_uses_the_attempt_at_the_cutoff_for_a_supplemental_default_branch_run
    results = measure(2, 1, 'failure', supplement: true)
    assert_equal([[0], []], results.values_at(:some_build_success_rate, :some_build_duration))
  end

  def test_defers_a_supplemental_run_with_an_unavailable_previous_attempt
    assert_empty(measure(2, 1, nil, supplement: true))
  end

  private

  def measure(latest, prior, result, complete: true, queued: false, supplement: false)
    $loog = Loog::NULL
    finish = Time.utc(2026, 12, 16, 15, 17)
    since = Time.utc(2026, 12, 16, 14, 57, 29)
    created = queued ? finish - 3 : since + 1
    start = queued ? finish + 5 : created
    listed = finish + (queued ? 90 : 66)
    listed = start if latest == 1
    run = {
      id: 71, workflow_id: 5, head_branch: 'main', run_attempt: latest, created_at: created.iso8601,
      status: 'completed', conclusion: 'success', run_started_at: listed.iso8601
    }
    previous = run.merge(run_attempt: prior, conclusion: result, run_started_at: start.iso8601)
    routes = {
      'GET /repos/foo/foo' => { default_branch: 'main' },
      'GET /repos/foo/foo/actions/runs/71/timing' => { run_duration_ms: 184_000 },
      'GET /repos/foo/foo/actions/runs/72/timing' => { run_duration_ms: 16_000 },
      "GET /repos/foo/foo/actions/runs/71/attempts/#{prior}" => result ? previous : 404,
      "GET /repos/foo/foo/actions/runs/71/attempts/#{prior}/jobs?per_page=100" => {
        total_count: complete ? 2 : 3,
        jobs: [{ completed_at: (start + 70).iso8601 }, { completed_at: (start + 274).iso8601 }]
      }
    }
    routes['GET /repos/foo/foo/actions/runs/71/attempts/3'] = run.merge(run_attempt: 3) if latest == 4
    Jp::FakeGithub.new(routes).run do
      octo = Octokit::Client.new(auto_paginate: true)
      octo.define_singleton_method(:off_quota?) { false }
      runs = [run.merge(run_started_at: listed)]
      if queued
        runs << run.merge(
          id: 72, run_attempt: 1, conclusion: 'failure', created_at: since + 1, run_started_at: since + 1
        )
      end
      octo.define_singleton_method(:repository_workflow_runs) do |_repo, **params|
        if supplement && !params[:branch]
          { total_count: 1001, workflow_runs: [] }
        else
          { total_count: runs.size, workflow_runs: runs }
        end
      end
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
          Jp.stub(:recovered, nil) { some_build_success_rate(Struct.new(:since, :when).new(since, finish)) }
        end
      end
    end
  end
end
