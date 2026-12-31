# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'cgi'
require 'factbase'
require_relative '../../judges/quality-of-service/some_backlog_size'
require_relative '../../judges/quality-of-service/some_build_success_rate'
require_relative '../../judges/quality-of-service/some_issue_lifetime'
require_relative '../../judges/quality-of-service/some_merged_pulls'
require_relative '../../judges/quality-of-service/some_pull_hoc_size'
require_relative '../../judges/quality-of-service/some_review_time'
require_relative '../../judges/quality-of-service/some_triage_time'
require_relative '../../judges/quantity-of-deliverables/total_builds_ran'
require_relative '../fake_github'
require_relative '../test__helper'

class TestMetricTimeZones < Jp::Test
  using SmartFactbase

  def test_queries_use_utc_days_and_instants_with_frozen_offset_times
    searches = []
    search =
      lambda do |query, **|
        searches << query
        { total_count: 0, items: [] }
      end
    sampled do |window|
      Jp.stub(:qosearch, search) do
        assert_equal([0, 0], some_backlog_size(window)[:some_backlog_size])
        some_issue_lifetime(window)
        some_merged_pulls(window)
        some_pull_hoc_size(window)
        some_review_time(window)
        some_triage_time(window)
      end
    end
    dates = searches.take(2)
    assert_equal(%w[2026-08-31 2026-09-01], dates.map { |query| query[/\d{4}-\d{2}-\d{2}/] })
    assert_equal(7, searches.count { |query| query.end_with?(period) })
  end

  def test_workflow_queries_keep_the_original_window
    sampled do |window|
      assert_equal([], some_build_success_rate(window)[:some_build_duration])
      assert_equal(0, total_builds_ran(window)[:total_builds_ran])
      assert_equal(Time.utc(2026, 9, 2), Jp.recovered('org/project', 5, window.when))
      assert_equal([19_800, 19_800], [window.since.utc_offset, window.when.utc_offset])
    end
  end

  private

  def period
    '2026-08-31T19:00:00Z..2026-09-01T19:00:00Z'
  end

  def sampled
    previous = [$judge, $global, $loog, $options, $epoch, $kickoff]
    $judge = 'quality-of-service'
    $global = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'org/project' })
    $epoch = $kickoff = Time.now
    fb = Factbase.new
    fb.with(what: 'pmp', area: 'quality', qos_backlog_days: 2)
    start = Time.new(2026, 9, 1, 0, 30, 0, '+05:30')
    window = Struct.new(:since, :when).new(start.freeze, (start + 86_400).freeze)
    runs = "GET /repos/org/project/actions/runs?created=#{CGI.escape(period)}"
    later = CGI.escape('>2026-09-01T19:00:00Z')
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 }, resources: { search: { remaining: 30, limit: 30 } } },
      'GET /repos/org/project' => { id: 10, full_name: 'org/project', default_branch: 'master' },
      "#{runs}&per_page=1" => { total_count: 0, workflow_runs: [] },
      "#{runs}&per_page=100" => { total_count: 0, workflow_runs: [] },
      "GET /repos/org/project/actions/workflows/5/runs?created=#{later}&per_page=1&status=success" => {
        total_count: 1, workflow_runs: [{ updated_at: '2026-09-02T00:00:00Z' }]
      }
    )
    server.run { Fbe.stub(:fb, fb) { yield(window) } }
  ensure
    $judge, $global, $loog, $options, $epoch, $kickoff = previous
  end
end
