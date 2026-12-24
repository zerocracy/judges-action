# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../judges/quantity-of-deliverables/total_builds_ran'
require_relative '../fake_github'
require_relative '../test__helper'

class TestBuildRunTotals < Jp::Test
  def test_a_redirected_repository_does_not_discard_other_run_totals
    assert_equal({ total_builds_ran: 7 }, measure('foo/moved,foo/readable'))
  end

  def test_absent_totals_are_different_from_a_successful_empty_listing
    assert_empty(measure('foo/incomplete,foo/empty'))
    assert_equal({ total_builds_ran: 0 }, measure('foo/zero,foo/incomplete'))
  end

  private

  def measure(repos)
    $judge = 'quantity-of-deliverables'
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => repos })
    fact = Struct.new(:since, :when).new(Time.utc(2025, 10, 1), Time.utc(2025, 10, 6))
    path = 'actions/runs?created=2025-10-01T00%3A00%3A00Z..2025-10-06T00%3A00%3A00Z&per_page=1'
    moved = [301, { message: 'Moved Permanently' }, { 'Location' => "/repos/foo/new/#{path}" }]
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      "GET /repos/foo/moved/#{path}" => moved,
      "GET /repos/foo/incomplete/#{path}" => { workflow_runs: [] },
      "GET /repos/foo/empty/#{path}" => 204,
      "GET /repos/foo/zero/#{path}" => { total_count: 0, workflow_runs: [] },
      "GET /repos/foo/readable/#{path}" => { total_count: 7, workflow_runs: [{ id: 923 }] }
    ).run { Fbe.stub(:unmask_repos, repos.split(',')) { total_builds_ran(fact) } }
  end
end
