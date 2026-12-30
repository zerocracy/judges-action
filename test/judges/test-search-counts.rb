# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../../judges/quality-of-service/some_backlog_size'
require_relative '../../judges/quality-of-service/some_merged_pulls'
require_relative '../test__helper'

class TestSearchCounts < Jp::Test
  def test_missing_daily_count_discards_the_window
    sample do |fact|
      assert_equal({}, some_backlog_size(fact))
    end
  end

  def test_missing_half_of_the_pair_defers_both_counts
    sample do |fact|
      assert_equal({}, some_merged_pulls(fact))
    end
  end

  def test_unusable_counts_are_not_measurements
    [-1, '3', 1.5, nil].each do |count|
      sample(second: { total_count: count }) { |fact| assert_equal({}, some_backlog_size(fact)) }
      sample(second: { total_count: count }) { |fact| assert_equal({}, some_merged_pulls(fact)) }
    end
  end

  def test_reports_zero_counts
    sample(second: { total_count: 0 }) do |fact|
      assert_equal({ some_backlog_size: [2, 0] }, some_backlog_size(fact))
    end
    sample(second: { total_count: 0 }) do |fact|
      assert_equal({ some_merged_pulls: [2], some_unmerged_pulls: [0] }, some_merged_pulls(fact))
    end
  end

  private

  def sample(second: { items: [] }, &)
    original = [$global, $local, $judge, $options, $loog, $fb]
    $global = {}
    $local = {}
    $judge = 'quality-of-service'
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    $loog = Loog::NULL
    $fb = Factbase.new
    fact = $fb.insert
    fact.since = Time.utc(2025, 1, 1)
    fact.when = Time.utc(2025, 1, 2)
    answers = [{ total_count: 2 }, second]
    octo = Object.new
    octo.define_singleton_method(:off_quota?) { |**| false }
    Fbe.stub(:octo, octo) do
      Fbe.stub(:unmask_repos, ->(&block) { block.call('foo/foo') }) do
        Jp.stub(:qosearch, ->(*, **) { answers.shift }) do
          yield(fact)
          assert_empty(answers)
        end
      end
    end
  ensure
    $global, $local, $judge, $options, $loog, $fb = original
  end
end
