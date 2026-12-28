# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../lib/incremate'
require_relative '../../lib/today'
require_relative '../test__helper'

class TestInvalidQoWindow < Jp::Test
  using SmartFactbase

  def test_retired_windows_do_not_cover_quality
    active('quality-of-service')
  end

  def test_retired_windows_do_not_cover_quantity
    active('quantity-of-deliverables')
  end

  def test_retired_windows_do_not_cover_terrain
    active('dimensions-of-terrain')
  end

  def test_replays_measure_coverage_through_the_observation_time
    today = Time.utc(2025, 5, 10, 12)
    %w[quality-of-service quantity-of-deliverables].each do |judge|
      fb = Factbase.new
      future = fb.insert
      future.what = judge
      future.since = today + 86_400
      future.when = today + (8 * 86_400)
      [[today, [today]], [future.when - 0.25, [today]], [future.when, [today, future.when]]].each do |at, expected|
        measured = []
        Jp.stub(:today, at) do
          Jp.stub(:incremate, ->(fact, *, **) { measured << fact.when }) do
            load_it(judge, fb, Judges::Options.new({ 'testing' => true }))
          end
        end
        assert_equal(expected, measured.sort, "#{judge} at #{at}")
      end
    end
  end

  def test_measures_only_positive_windows_in_quality_and_quantity
    today = Time.utc(2025, 5, 10)
    %w[quality-of-service quantity-of-deliverables].each do |judge|
      fb = Factbase.new
      [today, today + 86_400].each do |start|
        fact = fb.insert
        fact.what = judge
        fact.since = start
        fact.when = today
      end
      measured = []
      Jp.stub(:today, today) do
        Jp.stub(:incremate, ->(fact, *, **) { measured << [fact.since, fact.when] }) do
          load_it(judge, fb, Judges::Options.new({ 'testing' => true }))
        end
      end
      assert_equal(1, measured.size, judge)
      assert_operator(measured.first[0], :<, measured.first[1], judge)
    end
  end

  private

  def active(judge)
    today = Time.utc(2025, 5, 10)
    fb = Factbase.new
    window = { what: judge, when: today }
    window[:since] = today - 86_400 unless judge == 'dimensions-of-terrain'
    fb.with(**window, stale: 'yes')
    fb.with(**window, tombstone: 'yes')
    measured = []
    Jp.stub(:today, today) do
      Jp.stub(:incremate, ->(fact, *, **) { measured << [fact.when, fact['stale'], fact['tombstone']] }) do
        2.times { load_it(judge, fb, Judges::Options.new({ 'testing' => true })) }
      end
    end
    assert_equal([[today, nil, nil]] * 2, measured, judge)
    assert_equal(3, fb.query("(eq what '#{judge}')").each.count, judge)
  end
end
