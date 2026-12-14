# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../../lib/qos_search'
require_relative '../fake_github'
require_relative '../test__helper'

class TestSearchDeadline < Jp::Test
  def test_does_not_wait_for_a_search_window_past_the_timeout
    assert_equal([nil, [], []], delayed(14, 14, lifetime: 140))
  end

  def test_does_not_wait_for_a_search_window_past_the_lifetime
    assert_equal([nil, [], []], delayed(14, 10))
  end

  def test_a_late_wakeup_cannot_trigger_an_api_request
    assert_equal([nil, [50], []], delayed(13, 13, late: 1))
  end

  def test_search_still_runs_when_the_budget_reopens_in_time
    count, slept, requests = delayed(13, 13)
    assert_equal(7, count)
    assert_equal([50], slept)
    assert_includes(requests, 'GET /search/issues?per_page=100&q=repo%3Afoo%2Ffoo')
  end

  private

  def delayed(age, running, late: 0, lifetime: 70)
    saved = [$epoch, $kickoff, $options, $loog, $judge, $global]
    now = Time.utc(2026, 9, 1)
    $epoch = now - age
    $kickoff = now - running
    $options = Judges::Options.new({ 'timeout' => 70, 'lifetime' => lifetime })
    $loog = Loog::NULL
    $judge = 'find-all-issues'
    $global = {}
    Jp.qoreset
    Jp.instance_variable_set(:@scount, { $judge => Jp::SEARCH_WINDOW_BUDGET })
    Jp.instance_variable_set(:@swstart, { $judge => now - 10 })
    slept = []
    pause =
      lambda do |seconds|
        slept << seconds
        now += seconds + late
      end
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /search/issues?per_page=100&q=repo%3Afoo%2Ffoo' => { total_count: 7, items: [] }
    )
    found =
      server.run do
        Time.stub(:now, -> { now }) do
          Jp.stub(:sleep, pause) { Jp.qosearch('repo:foo/foo') }
        end
      end
    [found&.[](:total_count), slept, server.requests]
  ensure
    Jp.qoreset
    $epoch, $kickoff, $options, $loog, $judge, $global = saved
  end
end
