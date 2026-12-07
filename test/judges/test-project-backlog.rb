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
    fb = Factbase.new
    fb.with(what: 'pmp', area: 'quality', qos_backlog_days: 2)
    fact = fb.insert
    fact.since = Time.utc(2025, 1, 1)
    fact.when = Time.utc(2025, 1, 2, 23, 59, 59)
    counts = { 'example/one' => [3, 9], 'example/two' => [5, 1] }
    search =
      lambda do |query, **|
        repository = query.match(/repo:(\S+)/)[1]
        { total_count: counts.fetch(repository).shift }
      end
    $judge = 'quality-of-service'
    $global = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => counts.keys.join(',') })
    Fbe.stub(:fb, fb) do
      rates = { rate: { remaining: 100 }, resources: { search: { remaining: 30, limit: 30 } } }
      Jp::FakeGithub.new('GET /rate_limit' => rates).run do
        Fbe.stub(:unmask_repos, proc { |&block| counts.each_key(&block) }) do
          Jp.stub(:qosearch, search) do
            assert_equal([8, 10], some_backlog_size(fact)[:some_backlog_size])
          end
        end
      end
    end
  end
end
