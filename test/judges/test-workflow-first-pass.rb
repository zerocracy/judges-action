# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../fake_github'
require_relative '../test__helper'

class TestWorkflowFirstPass < Jp::Test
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
