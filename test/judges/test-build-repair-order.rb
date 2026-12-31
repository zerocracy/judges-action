# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'cgi'
require_relative '../../judges/quality-of-service/some_build_success_rate'
require_relative '../fake_github'
require_relative '../test__helper'

class TestBuildRepairOrder < Jp::Test
  def test_simultaneous_success_and_failure_recover_in_either_listing_order
    since = Time.utc(2025, 5, 2, 10)
    cutoff = since + 3600
    fact = Struct.new(:since, :when).new(since, cutoff)
    period = CGI.escape("#{since.iso8601}..#{cutoff.iso8601}")
    shared = { workflow_id: 5, head_branch: 'master', status: 'completed' }
    failed = shared.merge(id: 11, run_started_at: since.iso8601, conclusion: 'failure')
    passed = shared.merge(id: 12, run_started_at: (since + 30).iso8601, conclusion: 'success')
    [passed, failed].permutation.each do |runs|
      $global = {}
      $options = Judges::Options.new({ 'repositories' => 'org/project' })
      $loog = Loog::NULL
      $judge = 'quality-of-service'
      $epoch = $kickoff = Time.now
      server = Jp::FakeGithub.new(
        'GET /rate_limit' => { rate: { remaining: 1000 } },
        'GET /repos/org/project' => { id: 10, full_name: 'org/project', default_branch: 'master' },
        "GET /repos/org/project/actions/runs?created=#{period}&per_page=100" => {
          total_count: 2, workflow_runs: runs
        },
        'GET /repos/org/project/actions/runs/11/timing' => { run_duration_ms: 60_000 },
        'GET /repos/org/project/actions/runs/12/timing' => { run_duration_ms: 30_000 }
      )
      metrics = server.run { some_build_success_rate(fact) }
      assert_equal([0], metrics[:some_build_mttr])
      assert_equal([30, 60], metrics[:some_build_duration].sort)
      refute(server.requests.any? { |path| path.include?('/actions/workflows/') })
    end
  end

  def test_only_pairs_the_failed_build_with_a_success_that_finishes_after_it
    since = Time.utc(2025, 5, 2, 10)
    cutoff = Time.utc(2025, 5, 2, 12)
    fact = Struct.new(:since, :when).new(since, cutoff + 0.5)
    period = CGI.escape("#{since.iso8601}..#{cutoff.iso8601}")
    runs = "GET /repos/org/project/actions/runs?created=#{period}&per_page=100"
    query = CGI.escape(">#{cutoff.iso8601}")
    route = "GET /repos/org/project/actions/workflows/5/runs?created=#{query}"
    recovery = "#{route}&per_page=1&status=success"
    pages = (1..2).map { |page| "#{route}&page=#{page}&per_page=100&status=success" }
    cases = [
      [[[60, 180]], []],
      [[[60, 900]], [300]],
      [[[60, 180], [50, 1020], [40, 900]], [300]],
      [([[60, 180]] * 100) + [[1, 900]], [300]],
      [[[700, 800], [500, 550], [100, 650]], [50]],
      [[[690, 750], [675, 685], [660, 800]], [85]],
      [[[500, 600], [100, 650]], [0]],
      [([[690, 750]] * 1000) + [[675, 685]], []]
    ]
    cases.each do |successes, expected|
      $global = {}
      $options = Judges::Options.new({ 'repositories' => 'org/project' })
      $loog = Loog::NULL
      $judge = 'quality-of-service'
      $epoch = $kickoff = Time.now
      repaired =
        successes.map.with_index do |(start, finish), i|
          {
            id: 12 + i, workflow_id: 5, head_branch: 'master', created_at: (cutoff + start).iso8601,
            updated_at: (cutoff + finish).iso8601, status: 'completed', conclusion: 'success'
          }
        end
      server = Jp::FakeGithub.new(
        'GET /rate_limit' => { rate: { remaining: 1000 }, resources: { search: { remaining: 30, limit: 30 } } },
        'GET /repos/org/project' => { id: 10, full_name: 'org/project', default_branch: 'master' },
        runs => {
          total_count: 1, workflow_runs: [
            {
              id: 11, workflow_id: 5, head_branch: 'master', run_started_at: (cutoff - 60).iso8601,
              status: 'completed', conclusion: 'failure'
            }
          ]
        },
        'GET /repos/org/project/actions/runs/11/timing' => { run_duration_ms: 660_000 },
        recovery => { total_count: repaired.size, workflow_runs: repaired.first(1) },
        pages.first => { total_count: repaired.size, workflow_runs: repaired.first(100) },
        pages.last => { total_count: repaired.size, workflow_runs: repaired.drop(100) }
      )
      server.run do
        metrics = some_build_success_rate(fact)
        assert_equal([0], metrics[:some_build_success_rate])
        assert_equal([660], metrics[:some_build_duration])
        assert_equal(expected, metrics[:some_build_mttr])
      end
      assert_includes(server.requests, recovery)
      assert_equal(repaired.size.between?(2, 1000) && expected != [0], server.requests.include?(pages.first))
      assert_equal(repaired.size.between?(101, 1000), server.requests.include?(pages.last))
    end
  end
end
