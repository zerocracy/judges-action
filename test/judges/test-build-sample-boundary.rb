# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../../judges/quality-of-service/some_build_success_rate'
require_relative '../fake_github'
require_relative '../test__helper'

class TestBuildSampleBoundary < Jp::Test
  def test_counts_a_shared_second_once_and_keeps_the_last_second_before_a_fractional_end
    $loog = Loog::NULL
    boundary = Time.utc(2026, 3, 2, 12)
    run = {
      id: 1, status: 'completed', conclusion: 'success', workflow_id: 2,
      head_branch: 'main', run_started_at: boundary.iso8601
    }
    first = URI.encode_www_form_component((boundary - 1).iso8601)
    current = URI.encode_www_form_component(boundary.iso8601)
    path = 'GET /repos/org/project/actions/runs?created='
    routes = {
      "#{path}#{first}..#{first}&per_page=100" => { total_count: 0, workflow_runs: [] },
      "#{path}#{current}..#{current}&per_page=100" => { total_count: 1, workflow_runs: [run] },
      'GET /repos/org/project/actions/runs/1/timing' => { run_duration_ms: 2000 }
    }
    github = Jp::FakeGithub.new(routes)
    github.run do
      octo = Octokit::Client.new(auto_paginate: true)
      octo.define_singleton_method(:off_quota?) { false }
      octo.define_singleton_method(:repository) { |*| { id: 1, default_branch: 'main' } }
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, ->(&block) { block.call('org/project') }) do
          window = Struct.new(:since, :when)
          before = some_build_success_rate(window.new(boundary - 1.25, boundary))
          after = some_build_success_rate(window.new(boundary, boundary + 0.5))
          empty = some_build_success_rate(window.new(boundary + 0.1, boundary + 0.9))
          assert_equal(routes.keys, github.requests)
          assert_empty(before[:some_build_success_rate])
          assert_equal([1], after[:some_build_success_rate])
          assert_equal([2], after[:some_build_duration])
          assert_empty(empty[:some_build_success_rate])
        end
      end
    end
  end
end
