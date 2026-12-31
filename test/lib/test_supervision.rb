# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'logger'
require 'stringio'
require_relative '../../lib/supervision'
require_relative '../test__helper'

class TestSupervision < Minitest::Test
  def test_a_closed_log_stream_does_not_replace_the_judge_failure
    stream = StringIO.new
    logger = Logger.new(stream, reraise_write_errors: [IOError])
    stream.close
    failure = RuntimeError.new('event failed')
    raised =
      assert_raises(RuntimeError) do
        Jp.supervision({ 'issue' => 125 }, loog: logger) { raise(failure) }
      end
    assert_same(failure, raised)
    assert_nil(raised.cause)
  end

  def test_supervision
    $loog = Loog::Buffer.new
    assert_raises(RuntimeError) do
      Jp.supervision({ 'repo' => 'zerocracy/judges-action', 'issue' => 125 }) do
        raise(RuntimeError, 'some error')
      end
    end
    $loog.to_s.then do |s|
      assert_match('RuntimeError: some error', s)
      assert_match('"repo": "zerocracy/judges-action"', s)
      assert_match('"issue": 125', s)
    end
  end
end
