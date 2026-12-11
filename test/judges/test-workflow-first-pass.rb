# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'cgi'
require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../fake_github'
require_relative '../test__helper'

class TestWorkflowFirstPass < Jp::Test
  def test_collects_every_first_attempt_across_a_capped_window
    fb = Factbase.new
    f = fb.insert
    f.what = 'quality-of-service'
    f.since = Time.utc(2025, 1, 1)
    f.when = f.since + 3
    Dir.glob(File.join(__dir__, '../../judges/quality-of-service/some_*.rb')).each do |path|
      name = File.basename(path, '.rb')
      f._incremate = name unless name == 'some_workflow_first_pass_rate'
    end
    left =
      Array.new(500) do |i|
        { id: i + 1, run_attempt: 1, status: 'completed', conclusion: 'success', created_at: (f.since + 1).iso8601 }
      end
    right =
      Array.new(501) do |i|
        {
          id: i + 501, run_attempt: 1, status: 'completed', conclusion: 'failure',
          created_at: (f.since + 2).iso8601
        }
      end
    ranges =
      lambda do |lo, hi|
        created = "#{(f.since + lo).iso8601}..#{(f.since + hi).iso8601}"
        "GET /repos/foo/foo/actions/runs?created=#{CGI.escape(created)}&per_page=100"
      end
    routes = {
      'GET /rate_limit' => { rate: { remaining: 999 } },
      'GET /repos/foo/foo' => { id: 1, full_name: 'foo/foo', archived: false },
      ranges.call(0, 3) => { total_count: 1001, workflow_runs: (left + right).first(1000) },
      ranges.call(0, 1) => { total_count: left.size, workflow_runs: left },
      ranges.call(2, 3) => { total_count: right.size, workflow_runs: right }
    }
    Time.stub(:now, f.when) do
      Jp::FakeGithub.new(routes).run { load_it('quality-of-service', fb) }
    end
    assert_equal({ 1 => 500, 0 => 501 }, f['some_workflow_first_pass_rate'].tally)
  end

  def test_workflow_first_pass_rate_keeps_initial_failure_after_successful_rerun
    fb = Factbase.new
    f = fb.insert
    f.what = 'quality-of-service'
    f.since = Time.utc(2025, 1, 1)
    f.when = Time.utc(2025, 1, 8)
    Dir.glob(File.join(__dir__, '../../judges/quality-of-service/some_*.rb')).each do |path|
      name = File.basename(path, '.rb')
      f._incremate = name unless name == 'some_workflow_first_pass_rate'
    end
    routes = {
      'GET /rate_limit' => { rate: { remaining: 999 } },
      'GET /repos/foo/foo' => { id: 1, full_name: 'foo/foo', archived: false },
      'GET /repos/foo/foo/actions/runs?created=2025-01-01T00%3A00%3A00Z..2025-01-08T00%3A00%3A00Z&per_page=100' =>
        {
          total_count: 5,
          workflow_runs: [
            { id: 1, run_attempt: 1, status: 'completed', conclusion: 'success', created_at: f.since.iso8601 },
            { id: 2, run_attempt: 2, status: 'completed', conclusion: 'success', created_at: f.since.iso8601 },
            { id: 3, run_attempt: 1, status: 'completed', conclusion: 'cancelled', created_at: f.since.iso8601 },
            { id: 4, run_attempt: 2, status: 'in_progress', created_at: f.since.iso8601 },
            { id: 5, run_attempt: 1, status: 'completed', conclusion: 'success', created_at: f.when.iso8601 }
          ]
        },
      'GET /repos/foo/foo/actions/runs/2/attempts/1' => { status: 'completed', conclusion: 'failure' },
      'GET /repos/foo/foo/actions/runs/4/attempts/1' => { status: 'completed', conclusion: 'failure' }
    }
    Time.stub(:now, f.when) do
      unavailable = routes.merge('GET /repos/foo/foo/actions/runs/4/attempts/1' => 404)
      Jp::FakeGithub.new(unavailable).run { load_it('quality-of-service', fb) }
      assert_nil(f['some_workflow_first_pass_rate'])
      refute_includes(f['_incremate'], 'some_workflow_first_pass_rate')
      Jp::FakeGithub.new(routes).run { load_it('quality-of-service', fb) }
      assert_equal([1, 0, 0], f['some_workflow_first_pass_rate'])
    end
  end
end
