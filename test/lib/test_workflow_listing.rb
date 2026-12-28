# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/pull_request'
require_relative '../fake_github'
require_relative '../test__helper'

class TestWorkflowListing < Jp::Test
  RUNS = 'GET /repos/foo/foo/actions/runs?event=pull_request&head_sha=abc123&per_page=100'
  CHECKS = 'GET /repos/foo/foo/commits/abc123/check-runs?per_page=100'

  def setup
    super
    $options = Judges::Options.new({})
    $loog = Loog::NULL
    @opened = Time.utc(2026, 8, 18, 17, 30, 59)
    @pr = {
      number: 44, head: { sha: 'abc123', ref: 'main', repo: { id: 11 } },
      created_at: @opened, closed_at: @opened + 600
    }
    @run = {
      head_sha: 'abc123', head_branch: 'main', head_repository: { id: 11 }, pull_requests: [],
      event: 'pull_request', conclusion: 'failure', created_at: (@opened + 6).iso8601
    }
    @routes = {
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      CHECKS => { total_count: 0, check_runs: [] }
    }
  end

  def test_counts_failures_without_jobs_on_the_requested_fork_and_branch
    rows = [
      @run.merge(id: 1), @run.merge(id: 2), @run.merge(id: 3, head_branch: 'second'),
      @run.merge(id: 4, head_repository: { id: 17 }), @run.merge(id: 5, created_at: (@opened - 1).iso8601),
      @run.merge(id: 6, created_at: (@opened + 601).iso8601)
    ]
    @routes[RUNS] = { total_count: rows.size, workflow_runs: rows }
    assert_equal({ succeeded_builds: 0, failed_builds: 2 }, collected)
    refute_includes(@server.requests, CHECKS)
  end

  def test_prefers_explicit_pull_links_and_counts_each_workflow_once
    rows = [
      @run.merge(id: 1, pull_requests: [{ number: 47 }]),
      @run.merge(id: 2, conclusion: 'success', pull_requests: [{ number: 44 }], head_repository: nil),
      @run.merge(id: 3), @run.merge(id: 3, name: 'edited'), @run.merge(id: 4, conclusion: 'skipped'),
      @run.merge(id: 5, conclusion: nil), @run.merge(id: 6, event: 'push')
    ]
    @routes[RUNS] = { total_count: 6, workflow_runs: rows }
    assert_equal({ succeeded_builds: 1, failed_builds: 1 }, collected)
    refute_includes(@server.requests, CHECKS)
  end

  def test_does_not_record_zero_builds_when_workflows_are_forbidden
    @routes[RUNS] = [403, { message: 'Forbidden' }]
    assert_raises(Octokit::Forbidden) { collected }
    refute_includes(@server.requests, CHECKS)
  end

  def test_keeps_the_check_lookup_when_the_listing_is_not_available
    @routes[CHECKS] = { check_runs: [{ id: 77, app: { slug: 'github-actions' } }] }
    @routes['GET /repos/foo/foo/actions/jobs/77'] = { run_id: 82 }
    @routes['GET /repos/foo/foo/actions/runs/82'] = @run.merge(id: 82)
    [
      [404, { message: 'Not Found' }],
      { total_count: 2, workflow_runs: [@run.merge(id: 1)] },
      { total_count: 1, workflow_runs: [@run.merge(id: 1, head_repository: nil)] },
      { total_count: 1, workflow_runs: [@run.merge(id: 1, head_sha: 'another')] }
    ].each do |listing|
      @routes[RUNS] = listing
      assert_equal({ succeeded_builds: 0, failed_builds: 1 }, collected)
      assert_includes(@server.requests, RUNS)
      assert_includes(@server.requests, CHECKS)
    end
  end

  private

  def collected
    $global = {}
    @server = Jp::FakeGithub.new(@routes)
    result = @server.run { Jp.fetch_workflows(@pr, repo: 'foo/foo') }
    assert_empty(@server.requests - @routes.keys)
    result
  end
end
