# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/consider'
require 'tmpdir'
require_relative '../../lib/incremate'
require_relative '../test__helper'

class TestIncremateDeferred < Jp::Test
  def test_several_unavailable_metrics_share_one_slot_after_reloading_the_factbase
    saved = [$fb, $global, $local, $judge, $options, $loog]
    $judge = 'quality-of-service'
    $options = Judges::Options.new({})
    $loog = Loog::NULL
    $fb = Factbase.new
    window = $fb.insert
    window.what = $judge
    window.when = Time.utc(2026, 8, 2)
    window.since = Time.utc(2026, 8, 1)
    $local = {}
    Dir.mktmpdir do |dir|
      {
        'alpha' => '{}', 'beta' => '$local[:available] ? { metric_beta: 11 } : {}',
        'ready' => '{ metric_ready: 7 }'
      }.each do |metric, definition|
        File.write(File.join(dir, "metric_#{metric}.rb"), <<~RUBY)
          def metric_#{metric}(_fact)
            $local[:attempts] << '#{metric}'
            #{definition}
          end
        RUBY
      end
      Fbe.stub(:over?, false) do
        epoch = Time.now
        previous = nil
        %w[alpha beta ready alpha beta alpha alpha beta].each_with_index do |expected, cycle|
          if cycle == 6
            epoch += 60
            $local[:available] = true
          end
          $global = {}
          $local[:attempts] = []
          Fbe.consider("(eq what 'quality-of-service')") do |fact|
            Jp.incremate(fact, dir, 'metric', max_per_fact: 1, epoch:)
          end
          assert_equal([expected], $local[:attempts], 'each run must attempt exactly one pending collector')
          packed = $fb.export
          assert_equal(previous, packed, 'repeated retries must leave the factbase stable') if (3..5).cover?(cycle)
          previous = packed
          $fb = Factbase.new
          $fb.import(packed)
        end
      end
      windows = $fb.query('(always)').each.to_a
      assert_equal(1, windows.size)
      assert_equal([7], windows.first['metric_ready'])
      assert_equal([11], windows.first['metric_beta'], 'a later update must retry a previously unavailable metric')
      assert_equal([Time.utc(2026, 8, 1)], windows.first['since'])
      assert_equal(1, windows.first['_incremate_metric_cursor'].size)
    end
  ensure
    $fb, $global, $local, $judge, $options, $loog = saved
  end

  def test_rotating_the_cursor_preserves_a_different_fact_with_the_same_id
    saved = [$fb, $options, $loog, $global]
    $global = {}
    $options = Judges::Options.new({})
    $loog = Loog::NULL
    $fb = Factbase.new
    other = $fb.insert
    other._id = 77
    other.what = 'pull-was-merged'
    other.issue = 29
    window = $fb.insert
    window._id = 77
    window.what = 'quality-of-service'
    window._incremate_part_cursor = 'part_alpha.rb'
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'part_alpha.rb'), "def part_alpha(_fact) = {}\n")
      File.write(File.join(dir, 'part_beta.rb'), "def part_beta(_fact) = {}\n")
      File.write(File.join(dir, 'part_ready.rb'), "def part_ready(_fact) = { part_ready: 42 }\n")
      Fbe.stub(:over?, false) do
        epoch = Time.now
        2.times do
          current = $fb.query("(eq what 'quality-of-service')").each.first
          Jp.incremate(current, dir, 'part', max_per_fact: 1, epoch:)
        end
      end
    end
    assert_equal([29], $fb.query("(eq what 'pull-was-merged')").each.map(&:issue))
    assert_equal([42], $fb.query("(eq what 'quality-of-service')").each.map(&:part_ready))
  ensure
    $fb, $options, $loog, $global = saved
  end

  def test_retries_an_unchanged_cursor_without_writing_a_new_id
    saved = [$fb, $options, $loog, $local, $global]
    $fb = Factbase.new
    $fb.insert.what = 'quality-of-service'
    $options = Judges::Options.new({})
    $loog = Loog::NULL
    $local = { attempts: 0 }
    $global = {}
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'pending_only.rb'), <<~RUBY)
        def pending_only(_fact)
          $local[:attempts] += 1
          {}
        end
      RUBY
      Fbe.stub(:over?, false) do
        epoch = Time.now
        Jp.incremate($fb.query('(always)').each.first, dir, 'pending', max_per_fact: 1, epoch:)
        assert_equal(1, $local[:attempts])
        packed = $fb.export
        $fb = Factbase.new
        $fb.import(packed)
        window = $fb.query('(always)').each.first
        assert_equal(['pending_only.rb'], window['_incremate_pending_cursor'])
        assert_nil(window['_id'])
        Jp.incremate(window, dir, 'pending', max_per_fact: 1, epoch: epoch + 60)
        assert_equal(2, $local[:attempts])
        assert_nil($fb.query('(always)').each.first['_id'])
        assert_equal(packed, $fb.export)
      end
    end
  ensure
    $fb, $options, $loog, $local, $global = saved
  end

  def test_one_unavailable_metric_does_not_block_an_available_metric
    fb = Factbase.new
    fb.insert.what = 'quality-of-service'
    previous = $options
    logger = $loog
    $options = Judges::Options.new({})
    $loog = Loog::NULL
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'sample_blocked.rb'), <<~RUBY)
        def sample_blocked(fact)
          fact['sample_ready'] ? { sample_blocked: 19 } : {}
        end
      RUBY
      File.write(File.join(dir, 'sample_ready.rb'), <<~RUBY)
        def sample_ready(_fact)
          { sample_ready: 7 }
        end
      RUBY
      Fbe.stub(:over?, false) do
        3.times do
          fact = fb.query('(always)').each.first
          Jp.incremate(fact, dir, 'sample', max_per_fact: 1)
          saved = fb.export
          fb = Factbase.new
          fb.import(saved)
        end
      end
      fact = fb.query('(always)').each.first
      assert_equal([7], fact['sample_ready'], 'the available metric must get its turn')
      assert_equal([19], fact['sample_blocked'], 'the unavailable metric must be retried')
    end
  ensure
    $options = previous
    $loog = logger
  end
end
