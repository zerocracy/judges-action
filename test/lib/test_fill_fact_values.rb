# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../lib/fill_fact'
require_relative '../test__helper'

class TestFillFactValues < Minitest::Test
  def test_writes_an_array_element_by_element
    f = Factbase.new.insert
    data = { 'commits' => [1, 2, 3] }
    assert_same(data, Jp.fill_fact_by_hash(f, data))
    assert_equal([1, 2, 3], f['commits'])
  end

  def test_validates_later_properties_before_writing_earlier_ones
    fact = Factbase.new.insert
    fact.what = 'pull-was-merged'
    assert_raises(ArgumentError) do
      Jp.fill_fact_by_hash(fact, { 'comments' => 2, 'comments_by_author' => [1, nil] })
    end
    assert_nil(fact['comments'])
    assert_equal('pull-was-merged', fact.what)
  end

  def test_invalid_values_leave_existing_properties_intact
    [{}, [], '', :unsupported].each do |bad|
      fact = Factbase.new.insert
      fact.comments = 1
      assert_raises(ArgumentError) do
        Jp.fill_fact_by_hash(fact, { comments: 3, commits: [2, bad] })
      end
      assert_equal([1], fact['comments'])
      assert_nil(fact['commits'])
    end
  end

  def test_reserved_names_do_not_leave_a_valid_prefix
    fact = Factbase.new.insert
    assert_raises(ArgumentError) do
      Jp.fill_fact_by_hash(fact, { 'comments' => 3, 'to_s' => 2 })
    end
    assert_nil(fact['comments'])
  end

  def test_refuses_a_nil_value
    f = Factbase.new.insert
    e = assert_raises(ArgumentError) { Jp.fill_fact_by_hash(f, { 'hoc' => nil }) }
    assert_match(/can't be nil/, e.message)
    assert_match(/hoc/, e.message)
  end

  def test_refuses_a_nil_inside_an_array
    f = Factbase.new.insert
    e = assert_raises(ArgumentError) { Jp.fill_fact_by_hash(f, { 'hoc' => [1, nil] }) }
    assert_match(/can't hold a nil/, e.message)
  end
end
