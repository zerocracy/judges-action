# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../../judges/quality-of-service/some_build_success_rate'
require_relative '../fake_github'
require_relative '../test__helper'

class TestBuildDurationFromJobs < Jp::Test
  def test_uses_the_last_job_of_the_listed_attempt_when_usage_is_retired
    $loog = Loog::NULL
    start = Time.utc(2025, 5, 2, 12)
    routes = {
      'GET /repos/org/project' => { default_branch: 'master' },
      'GET /repos/org/project/actions/runs/11/timing' => 410,
      'GET /repos/org/project/actions/runs/11/attempts/2/jobs?per_page=100' => {
        total_count: 2, jobs: [{ completed_at: (start + 21.5).iso8601(3) }, { completed_at: (start + 4).iso8601 }]
      },
      'GET /repos/org/project/actions/runs/12/timing' => 404,
      'GET /repos/org/project/actions/runs/12/attempts/1/jobs?per_page=100' => {
        total_count: 2, jobs: [{ completed_at: (start + 30).iso8601 }]
      },
      'GET /repos/org/project/actions/runs/13/timing' => 410,
      'GET /repos/org/project/actions/runs/13/attempts/1/jobs?per_page=100' => {
        total_count: 2, jobs: [{ completed_at: (start + 40).iso8601 }, { completed_at: nil }]
      },
      'GET /repos/org/project/actions/runs/14/timing' => { run_duration_ms: 8000 },
      'GET /repos/org/project/actions/runs/15/timing' => {},
      'GET /repos/org/project/actions/runs/15/attempts/1/jobs?per_page=100' => {
        total_count: 1, jobs: [{ completed_at: (start + 12).iso8601 }]
      },
      'GET /repos/org/project/actions/runs/16/timing' => { run_duration_ms: 0 }
    }
    Jp::FakeGithub.new(routes).run do
      octo = Octokit::Client.new(auto_paginate: true)
      octo.define_singleton_method(:off_quota?) { false }
      octo.define_singleton_method(:repository_workflow_runs) do |*|
        {
          workflow_runs: (11..16).map do |id|
            {
              id:, head_branch: 'master', status: 'completed', conclusion: 'success', workflow_id: 1,
              run_started_at: start, run_attempt: id == 11 ? 2 : 1
            }
          end
        }
      end
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, ->(&block) { block.call('org/project') }) do
          metrics = some_build_success_rate(Struct.new(:since, :when).new(start - 86_400, start + 60))
          assert_equal([0, 8, 12, 21.5], metrics[:some_build_duration])
          assert_equal([1, 1, 1, 1], metrics[:some_build_success_rate])
        end
      end
    end
  end

  def test_missing_usage_without_an_identifiable_attempt_and_errors_from_the_timing_service
    start = Time.utc(2025, 5, 2, 12)
    routes = {
      'GET /repos/org/project/actions/runs/17/timing' => {},
      'GET /repos/org/project/actions/runs/18/timing' => 404,
      'GET /repos/org/project/actions/runs/19/timing' => 403,
      'GET /repos/org/project/actions/runs/20/timing' => 500
    }
    Jp::FakeGithub.new(routes).run do
      Fbe.stub(:octo, Octokit::Client.new(auto_paginate: true)) do
        assert_nil(Jp.duration('org/project', { id: 17, run_started_at: start }))
        assert_nil(Jp.duration('org/project', { id: 17, run_attempt: 1 }))
        assert_raises(Octokit::NotFound) { Jp.duration('org/project', { id: 18, run_started_at: start }) }
        run = { run_attempt: 1, run_started_at: start }
        assert_raises(Octokit::Forbidden) { Jp.duration('org/project', run.merge(id: 19)) }
        assert_raises(Octokit::InternalServerError) { Jp.duration('org/project', run.merge(id: 20)) }
      end
    end
  end

  def test_keeps_usage_without_a_start_time_out_of_recovery_pairs
    start = Time.utc(2025, 5, 2, 12)
    run = { status: 'completed', head_branch: 'master', workflow_id: 11 }
    routes = {
      'GET /repos/org/project' => { default_branch: 'master' },
      'GET /repos/org/project/actions/runs/1/timing' => { run_duration_ms: 1000 },
      'GET /repos/org/project/actions/runs/2/timing' => { run_duration_ms: 2000 },
      'GET /repos/org/project/actions/runs/3/timing' => { run_duration_ms: 3000 }
    }
    Jp::FakeGithub.new(routes).run do
      octo = Octokit::Client.new(auto_paginate: true)
      octo.define_singleton_method(:off_quota?) { false }
      octo.define_singleton_method(:repository_workflow_runs) do |*|
        {
          workflow_runs: [
            run.merge(id: 1, conclusion: 'failure', run_started_at: start),
            run.merge(id: 2, conclusion: 'success'),
            run.merge(id: 3, conclusion: 'success', run_started_at: start + 10)
          ]
        }
      end
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, ->(&block) { block.call('org/project') }) do
          metrics = some_build_success_rate(Struct.new(:since, :when).new(start - 60, start + 60))
          assert_equal([1, 2, 3], metrics[:some_build_duration].sort)
          assert_equal([0, 1, 1], metrics[:some_build_success_rate].sort)
          assert_equal([12], metrics[:some_build_mttr])
        end
      end
    end
  end

  def test_an_overlap_cannot_fill_a_missing_job
    assert_nil(duration_from_pages([100]))
  end

  def test_measures_a_complete_attempt_despite_a_repeated_job
    assert_equal(120, duration_from_pages([100, 101]))
  end

  def test_measures_a_complete_attempt_with_disjoint_pages
    assert_equal(120, duration_from_pages([101]))
  end

  def test_no_content_timing_uses_the_attempt_jobs
    assert_equal(17, duration_from_response(204))
  end

  def test_empty_http_200_timing_uses_the_attempt_jobs
    assert_equal(17, duration_from_response(200))
  end

  def test_empty_string_timing_uses_the_attempt_jobs
    assert_equal(17, duration_from_response(200, ''))
  end

  def test_unknown_completion_when_both_timing_and_attempt_jobs_have_no_content
    assert_nil(duration_from_response(204, nil, 204))
  end

  private

  def duration_from_pages(second)
    start = Time.utc(2026, 2, 5, 12)
    run = { id: 8, run_started_at: start, run_attempt: 2 }
    path = '/repos/org/project/actions/runs/8/attempts/2/jobs'
    first = (1..100).map { |id| { id:, completed_at: (start + id).iso8601 } }
    jobs = first + [{ id: 101, completed_at: (start + 120).iso8601 }]
    server = Jp::FakeGithub.new(
      'GET /repos/org/project/actions/runs/8/timing' => 410,
      "GET #{path}?per_page=100" => [
        200, { total_count: 101, jobs: first }, { 'Link' => %(<#{path}?page=2&per_page=100>; rel="next") }
      ],
      "GET #{path}?page=2&per_page=100" => { total_count: 101, jobs: second.map { |id| jobs.fetch(id - 1) } }
    )
    elapsed =
      server.run do
        Fbe.stub(:octo, Octokit::Client.new(auto_paginate: true)) { Jp.duration('org/project', run) }
      end
    assert_includes(server.requests, "GET #{path}?page=2&per_page=100")
    elapsed
  end

  def duration_from_response(status, value = nil, jobs_status = 200)
    empty = Object.new
    empty.define_singleton_method(:to_json) { '' }
    start = Time.utc(2025, 5, 2, 12)
    jobs = { total_count: 1, jobs: [{ completed_at: (start + 17).iso8601 }] }
    listing = jobs_status == 200 ? jobs : empty
    routes = {
      'GET /repos/org/project/actions/runs/7/timing' => [status, value || empty],
      'GET /repos/org/project/actions/runs/7/attempts/3/jobs?per_page=100' => [jobs_status, listing]
    }
    Jp::FakeGithub.new(routes).run do
      Fbe.stub(:octo, Octokit::Client.new(auto_paginate: true)) do
        Jp.duration('org/project', { id: 7, run_attempt: 3, run_started_at: start })
      end
    end
  end
end
