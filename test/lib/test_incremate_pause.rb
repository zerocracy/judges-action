# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require_relative '../../lib/incremate'
require_relative '../fake_github'
require_relative '../test__helper'

class TestIncrematePause < Minitest::Test
  def test_avoids_a_pause_that_would_exhaust_the_timeout_or_lifetime
    previous = [$options, $loog, $global]
    $global = {}
    $loog = Loog::NULL
    Dir.mktmpdir do |dir|
      %w[first second].each do |name|
        File.write(File.join(dir, "delay_#{name}.rb"), <<~RUBY)
          def delay_#{name}(_fact)
            { delay_#{name}: 2 }
          end
        RUBY
      end
      now = Time.utc(2026, 9, 1)
      Jp::FakeGithub.new('GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } }).run do
        Time.stub(:now, now) do
          [[5, 0, false], [0, 5, false], [4, 4, true]].each do |age, running, fits|
            $options = Judges::Options.new({ 'lifetime' => 60, 'timeout' => 60 })
            fact = Factbase.new.insert
            pauses = []
            Jp.stub(:sleep, ->(delay) { pauses << delay }) do
              Jp.incremate(fact, dir, 'delay', pause: 50, epoch: now - age, kickoff: now - running)
            end
            assert_equal(fits ? [50] : [], pauses)
            assert_equal([2], fact['delay_first'])
            assert_equal(fits, fact.all_properties.include?('delay_second'))
          end
        end
      end
    end
  ensure
    $options, $loog, $global = previous
  end

  def test_stops_when_the_pause_has_eaten_the_deadline
    $global = {}
    $local = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'lifetime' => 10, 'timeout' => 10 })
    Dir.mktmpdir do |dir|
      %w[first second].each do |name|
        File.write(File.expand_path("some_#{name}.rb", dir), <<~RUBY)
          def some_#{name}(_f)
            { some_#{name}: 42 }
          end
        RUBY
      end
      time = Time.now - 8
      f = Factbase.new.insert
      Jp::FakeGithub.new('GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } }).run do
        Jp.incremate(f, dir, 'some', avoid_duplicate: true, pause: 2, epoch: time, kickoff: time)
      end
      assert_equal(42, f.some_first)
      assert_nil(f['some_second'])
    end
    $global = nil
    $local = nil
    $loog = nil
    $options = nil
  end
end
