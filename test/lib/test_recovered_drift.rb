# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'cgi'
require_relative '../../lib/recovered'
require_relative '../fake_github'
require_relative '../test__helper'

class TestRecoveredDrift < Jp::Test
  def test_an_extra_success_can_move_the_earliest_recovery_to_another_page
    assert_nil(recovered(100, 101))
  end

  def test_a_short_last_page_cannot_prove_which_success_was_first
    assert_nil(recovered(101, 101, last: []))
  end

  def test_a_repeated_run_cannot_stand_in_for_the_first_success
    assert_nil(recovered(101, 101, last: [{ id: 2, updated_at: '2026-01-01T00:02:00Z' }]))
  end

  def test_a_complete_scan_can_still_use_rows_without_identifiers
    assert_equal(Time.utc(2026, 1, 1, 0, 1), recovered(101, 101, identified: false))
  end

  def test_a_missing_workflow_on_the_last_page_leaves_recovery_unknown
    assert_nil(recovered(101, 101, error: 404))
  end

  def test_a_gone_workflow_on_the_last_page_leaves_recovery_unknown
    assert_nil(recovered(101, 101, error: 410))
  end

  def test_forbidden_access_on_the_last_page_leaves_recovery_unknown
    assert_nil(recovered(101, 101, error: 403))
  end

  def test_a_stable_retry_finds_the_first_success_on_the_last_page
    assert_equal(Time.utc(2026, 1, 1, 0, 1), recovered(101, 101))
  end

  private

  def recovered(probed, observed, last: nil, identified: true, error: nil)
    saved = [$options, $loog, $global]
    $options = Judges::Options.new({})
    $loog = Loog::NULL
    $global = {}
    cutoff = Time.utc(2026, 1, 1)
    runs = 101.downto(1).map { |id| { id:, updated_at: (cutoff + (60 * id)).iso8601 } }
    runs.each { |row| row.delete(:id) } unless identified
    prefix = "GET /repos/org/project/actions/workflows/5/runs?created=#{CGI.escape(">#{cutoff.iso8601}")}"
    endpoint = "#{prefix}&page=2&per_page=100&status=success"
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      "#{prefix}&per_page=1&status=success" => { total_count: probed, workflow_runs: [runs.fetch(101 - probed)] },
      "#{prefix}&page=1&per_page=100&status=success" => { total_count: observed, workflow_runs: runs.first(100) },
      endpoint => error || { total_count: observed, workflow_runs: last || [runs.last] }
    )
    result = server.run { Jp.recovered('org/project', 5, cutoff, failed_at: cutoff - 60) }
    assert_includes(server.requests, endpoint) if error
    result
  ensure
    $options, $loog, $global = saved
  end
end
