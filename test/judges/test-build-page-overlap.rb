# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../../judges/quality-of-service/some_build_success_rate'
require_relative '../fake_github'
require_relative '../test__helper'

class TestBuildPageOverlap < Jp::Test
  def test_a_run_on_two_pages_contributes_one_result_and_duration
    $loog = Loog::NULL
    window = Struct.new(:since, :when).new(Time.utc(2025, 1, 1), Time.utc(2025, 1, 2))
    run = {
      id: 100, workflow_id: 9, status: 'completed', conclusion: 'success',
      head_branch: 'main', run_started_at: '2025-01-01T12:00:00Z', updated_at: '2025-01-01T12:00:05Z'
    }
    first = (1..99).map { |id| { id:, status: 'queued' } } + [run]
    last = [run.merge(updated_at: '2025-01-01T12:01:00Z'), run.merge(id: 101)]
    path = '/repos/foo/foo/actions/runs'
    query = 'created=2025-01-01T00%3A00%3A00Z..2025-01-02T00%3A00%3A00Z&per_page=100'
    server = Jp::FakeGithub.new(
      'GET /repos/foo/foo' => { id: 1, default_branch: 'main' },
      "GET #{path}?#{query}" => [200, { workflow_runs: first }, { 'Link' => %(<#{path}?page=2>; rel="next") }],
      "GET #{path}?page=2" => { workflow_runs: last },
      "GET #{path}/100/timing" => { run_duration_ms: 5000 },
      "GET #{path}/101/timing" => { run_duration_ms: 7000 }
    )
    server.run do
      octo = Octokit::Client.new(auto_paginate: true)
      octo.define_singleton_method(:off_quota?) { false }
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, proc { |&block| block.call('foo/foo') }) do
          metrics = some_build_success_rate(window)
          assert_equal([5, 7], metrics[:some_build_duration])
          assert_equal([1, 1], metrics[:some_build_success_rate])
        end
      end
    end
    assert_includes(server.requests, "GET #{path}?page=2")
    assert_equal(1, server.requests.count("GET #{path}/100/timing"))
  end
end
