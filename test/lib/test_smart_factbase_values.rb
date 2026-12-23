# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../test__helper'

class TestSmartFactbaseValues < Minitest::Test
  using SmartFactbase

  def test_finds_a_value_containing_an_apostrophe
    fb = Factbase.new.with(type: "Won't fix").with(type: 'Task')
    assert_equal(["Won't fix"], fb.picks(type: "Won't fix").map(&:type))
  end

  def test_matches_a_frozen_time_in_a_non_utc_zone
    instant = Time.new(2026, 1, 2, 12, 0, Rational(1, 2), '+03:00').freeze
    fb = Factbase.new.with(when: instant.getutc).with(when: instant.getutc - 60)
    assert_equal([instant], fb.picks(when: instant).map(&:when))
  end
end
