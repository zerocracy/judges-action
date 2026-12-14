# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../judges/quality-of-service/some_backlog_size'
require_relative '../fake_github'
require_relative '../test__helper'

class TestProjectBacklog < Jp::Test
  using SmartFactbase

  def test_one_daily_sample_includes_the_open_issues_of_both_repositories
    assert_equal([8, 10], sampled[:some_backlog_size])
  end

  def test_a_scan_stopped_before_its_second_repository_emits_no_project_total
    assert_empty(sampled(stop_after_first: true))
  end

  def test_a_negative_sample_leaves_the_backlog_pending
    assert_empty(sampled(days: -1))
  end

  private

  def sampled(stop_after_first: false, days: 2)
    fb = Factbase.new
    fb.with(what: 'pmp', area: 'quality', qos_backlog_days: days)
    fact = fb.insert
    fact.since = Time.utc(2025, 1, 1)
    fact.when = Time.utc(2025, 1, 2, 23, 59, 59)
    counts = { 'example/one' => [3, 9], 'example/two' => [5, 1] }
    visited = []
    search =
      lambda do |query, **|
        repository = query.match(/repo:(\S+)/)[1]
        visited << repository
        { total_count: counts.fetch(repository).shift }
      end
    $judge = 'quality-of-service'
    $global = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => counts.keys.join(',') })
    Fbe.stub(:fb, fb) do
      rates = { rate: { remaining: 100 }, resources: { search: { remaining: 30, limit: 30 } } }
      routes = counts.keys.to_h { |name| ["GET /repos/#{name}", { full_name: name, archived: false }] }
      Jp::FakeGithub.new(routes.merge('GET /rate_limit' => rates)).run do
        Fbe.stub(:over?, proc { |**| stop_after_first && !visited.empty? }) do
          Jp.stub(:qosearch, search) { some_backlog_size(fact) }
        end
      end
    end
  end
end
