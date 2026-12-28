# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'cgi'
require_relative '../../judges/quality-of-service/some_build_success_rate'
require_relative '../fake_github'
require_relative '../test__helper'

class TestCappedRecovery < Jp::Test
  def setup
    super
    $options = Judges::Options.new({ 'repositories' => 'org/project' })
    $loog = Loog::NULL
    $judge = 'quality-of-service'
    $epoch = $kickoff = Time.now
    @cutoff = Time.utc(2026, 11, 1, 1, 50)
    @fact = Struct.new(:since, :when).new(@cutoff - 1155, @cutoff + 0.5)
    @url = 'GET /repos/org/project/actions'
    period = CGI.escape("#{@fact.since.iso8601}..#{@cutoff.iso8601}")
    @routes = {
      'GET /rate_limit' => { rate: { remaining: 1000 }, resources: { search: { remaining: 30, limit: 30 } } },
      'GET /repos/org/project' => { id: 10, full_name: 'org/project', default_branch: 'master' },
      "#{@url}/runs?created=#{period}&per_page=100" => {
        total_count: 1, workflow_runs: [
          {
            id: 11, workflow_id: 5, head_branch: 'master', run_started_at: (@cutoff - 1154).iso8601,
            status: 'completed', conclusion: 'failure'
          }
        ]
      },
      "#{@url}/runs/11/timing" => { run_duration_ms: 984_000 },
      "#{@url}/workflows/5/runs?created=#{CGI.escape(">#{@cutoff.iso8601}")}&per_page=1&status=success" => {
        total_count: 1687, workflow_runs: [success(1700, 99_999, 109_999)]
      }
    }
  end

  def test_finds_a_repair_before_the_rest_of_the_successes_were_created
    @routes[query(1, 3600)] = { total_count: 1, workflow_runs: [success(12, 655, 2217)] }
    assert_equal([2387], repairs)
  end

  def test_a_build_created_in_the_next_slice_can_finish_first
    @routes[query(1, 3600)] = { total_count: 1, workflow_runs: [success(12, 3600, 5100)] }
    @routes[query(3601, 10_800)] = { total_count: 2, workflow_runs: [success(14, 4200, 4700), success(13, 3601, 3650)] }
    assert_equal([3820], repairs)
  end

  def test_rejects_the_same_run_in_two_complete_creation_ranges
    @routes[query(1, 3600)] = { total_count: 1, workflow_runs: [success(12, 1, 4100)] }
    @routes[query(3601, 10_800)] = { total_count: 1, workflow_runs: [success(12, 3750, 3800)] }
    assert_empty(repairs)
    assert_empty(@routes.keys - @server.requests)
  end

  def test_an_empty_interval_can_precede_a_crowded_one
    @routes[query(1, 3600)] = { total_count: 0, workflow_runs: [] }
    @routes[query(3601, 10_800)] = { total_count: 101, workflow_runs: [success(12, 3601, 7200)] }
    @routes[query(3601, 7200)] = { total_count: 1, workflow_runs: [success(12, 3601, 7200)] }
    assert_equal([7370], repairs)
  end

  def test_skips_earlier_completions_when_the_failure_overlaps_the_next_interval
    @routes["#{@url}/runs/11/timing"] = { run_duration_ms: 2_054_000 }
    @routes[query(1, 3600)] = { total_count: 2, workflow_runs: [success(13, 30, 900), success(12, 1, 300)] }
    assert_equal([0], repairs(2054))
  end

  def test_leaves_the_repair_unmeasured_after_ten_inconclusive_requests
    10.times do |index|
      @routes[query(1, 3600 / (2**index))] = { total_count: 101, workflow_runs: [success(120, 1, 5)] }
    end
    assert_empty(repairs)
    assert_empty(@routes.keys - @server.requests)
  end

  def test_keeps_the_failure_without_a_repair_if_a_range_is_incomplete
    long = success(12, 1, 4100)
    shorter = success(13, 3750, 3800)
    @routes[query(1, 3600)] = { total_count: 1, workflow_runs: [long] }
    [
      { total_count: 2, workflow_runs: [shorter] },
      { total_count: 2, workflow_runs: [shorter, shorter] },
      { total_count: 1, workflow_runs: [shorter.merge(updated_at: nil)] },
      { total_count: 1, workflow_runs: [long] },
      { total_count: 1, workflow_runs: [success(13, 3750, 3700)] },
      [403, { message: 'Forbidden' }]
    ].each do |page|
      @routes[query(3601, 10_800)] = page
      assert_empty(repairs)
      assert_empty(@routes.keys - @server.requests)
    end
  end

  private

  def query(first, last)
    range = CGI.escape("#{(@cutoff + first).iso8601}..#{(@cutoff + last).iso8601}")
    "#{@url}/workflows/5/runs?created=#{range}&per_page=100&status=success"
  end

  def success(id, start, finish)
    { id:, created_at: (@cutoff + start).iso8601, updated_at: (@cutoff + finish).iso8601 }
  end

  def repairs(duration = 984)
    $global = {}
    @server = Jp::FakeGithub.new(@routes)
    stats = @server.run { some_build_success_rate(@fact) }
    assert_empty(@server.requests - @routes.keys)
    assert_equal([0], stats[:some_build_success_rate])
    assert_equal([duration], stats[:some_build_duration])
    stats[:some_build_mttr]
  end
end
