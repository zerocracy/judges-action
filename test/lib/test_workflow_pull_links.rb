# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/pull_request'
require_relative '../fake_github'
require_relative '../test__helper'

class TestWorkflowPullLinks < Jp::Test
  def test_counts_only_compatible_forks_when_pull_links_are_empty
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    pr = { number: 55, head: { sha: 'aa111', repo: { id: 12 } } }
    runs = [
      { conclusion: 'success', head_repository: { id: 12 }, pull_requests: [] },
      { conclusion: 'failure', head_repository: { id: 17 }, pull_requests: [] },
      { conclusion: 'success', head_repository: nil, pull_requests: [] }
    ]
    routes = {
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repos/foo/foo/commits/aa111/check-runs?per_page=100' => {
        check_runs: runs.each_index.map { |i| { id: i + 1, app: { slug: 'github-actions' } } }
      }
    }
    runs.each_with_index do |run, i|
      routes["GET /repos/foo/foo/actions/jobs/#{i + 1}"] = { run_id: i + 10 }
      routes["GET /repos/foo/foo/actions/runs/#{i + 10}"] = run.merge(event: 'pull_request')
    end
    Jp::FakeGithub.new(routes).run do
      assert_equal({ succeeded_builds: 2, failed_builds: 0 }, Jp.fetch_workflows(pr, repo: 'foo/foo'))
      pr[:head][:repo] = nil
      assert_equal({ succeeded_builds: 2, failed_builds: 1 }, Jp.fetch_workflows(pr, repo: 'foo/foo'))
    end
  end

  def test_discards_runs_linked_only_to_another_pull_on_the_same_commit
    assert_equal({ succeeded_builds: 2, failed_builds: 0 }, counted(55))
  end

  def test_keeps_linked_runs_when_only_the_head_commit_is_known
    assert_equal({ succeeded_builds: 2, failed_builds: 1 }, counted(nil))
  end

  private

  def counted(number)
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    pr = { head: { sha: 'bb456' }, base: { repo: { full_name: 'foo/foo' } } }
    pr[:number] = number if number
    links = [[66], [66, 55], []]
    routes = {
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /repos/foo/foo/commits/bb456/check-runs?per_page=100' => {
        check_runs: links.each_index.map { |i| { id: i + 1, app: { slug: 'github-actions' } } }
      }
    }
    links.each_with_index do |numbers, i|
      routes["GET /repos/foo/foo/actions/jobs/#{i + 1}"] = { run_id: i + 10 }
      routes["GET /repos/foo/foo/actions/runs/#{i + 10}"] = {
        event: 'pull_request', conclusion: i.zero? ? 'failure' : 'success',
        pull_requests: numbers.map { |number| { number: } }
      }
    end
    Jp::FakeGithub.new(routes).run { Jp.fetch_workflows(pr) }
  end
end
