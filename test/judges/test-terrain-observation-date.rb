# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../lib/incremate'
require_relative '../../lib/today'
require_relative '../test__helper'

class TestTerrainObservationDate < Jp::Test
  def test_preserves_a_future_measurement_when_running_for_an_earlier_date
    date = Time.utc(2025, 5, 6, 12, 0, 0, 123_456)
    fb = Factbase.new
    later = fb.insert
    later.what = 'dimensions-of-terrain'
    later.when = date + 1
    later.total_stars = 9
    measured = []
    Jp.stub(:today, date) do
      Jp.stub(:incremate, ->(fact, *) { measured << fact.when }) do
        2.times { load_it('dimensions-of-terrain', fb, Judges::Options.new({ 'testing' => true })) }
      end
    end
    assert_equal([date, date], measured)
    assert_equal(2, fb.size)
    assert_equal(9, later.total_stars)
  end
end
