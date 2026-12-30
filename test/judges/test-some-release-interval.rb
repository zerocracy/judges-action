# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../fake_github'
require_relative '../test__helper'

require_relative '../../judges/quality-of-service/some_release_interval'

class TestSomeReleaseInterval < Jp::Test
  def test_measures_gaps_between_releases_of_one_repository
    seed = Random.new_seed
    random = Random.new(seed)
    gap = random.rand(600..86_400)
    shift = random.rand(1...gap)
    base = Time.parse('2024-08-10 00:00:00 UTC')
    foo = [{ id: 2, published_at: (base + gap).utc.iso8601 }, { id: 1, published_at: base.utc.iso8601 }]
    bar = [
      { id: 4, published_at: (base + shift + gap).utc.iso8601 },
      { id: 3, published_at: (base + shift).utc.iso8601 }
    ]
    fact = Factbase.new.insert
    fact.since = Time.parse('2024-08-01 00:00:00 UTC')
    fact.when = Time.parse('2024-09-01 00:00:00 UTC')
    $global = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo,foo/bar' })
    intervals =
      Jp::FakeGithub.new(
        'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
        'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
        'GET /repos/foo/bar' => { id: 43, full_name: 'foo/bar' },
        'GET /repos/foo/foo/releases?per_page=100' => [
          200, [foo.first], { 'Link' => '</repos/foo/foo/releases?page=2>; rel="next"' }
        ],
        'GET /repos/foo/foo/releases?page=2' => [foo.last],
        'GET /repos/foo/bar/releases?per_page=100' => [200, bar]
      ).run { some_release_interval(fact)[:some_release_interval] }
    assert_equal(
      [gap, gap], intervals,
      "the intervals #{intervals.inspect} are gaps between releases of different repositories, seed #{seed}"
    )
  end

  def test_counts_a_boundary_pair_once
    at = Time.utc(2026, 12, 3, 18, 15, 37)
    window = Struct.new(:since, :when)
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'org/project' })
    $loog = Loog::NULL
    $judge = 'quality-of-service'
    $epoch = $kickoff = Time.now
    Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repos/org/project' => { id: 11, full_name: 'org/project' },
      'GET /repos/org/project/releases?per_page=100' => [
        { id: 4, published_at: (at + 90).iso8601 },
        { id: 3, published_at: at.iso8601 },
        { id: 2, published_at: at.iso8601 },
        { id: 1, published_at: (at - 60).iso8601 }
      ]
    ).run do
      first = some_release_interval(window.new(at - 600, at))
      second = some_release_interval(window.new(at, at + 600))
      whole = some_release_interval(window.new(at - 600, at + 600))
      assert_equal([60], first[:some_release_interval])
      assert_equal([0, 90], second[:some_release_interval])
      assert_equal([60, 0, 90], whole[:some_release_interval])
      assert_equal(whole[:some_release_interval], first[:some_release_interval] + second[:some_release_interval])
    end
  end

  def test_skips_repository_with_a_single_release
    seed = Random.new_seed
    random = Random.new(seed)
    gap = random.rand(600..86_400)
    base = Time.parse('2024-08-10 00:00:00 UTC')
    foo = [{ id: 2, published_at: (base + gap).utc.iso8601 }, { id: 1, published_at: base.utc.iso8601 }]
    bar = [{ id: 3, published_at: (base + random.rand(1...gap)).utc.iso8601 }]
    fact = Factbase.new.insert
    fact.since = Time.parse('2024-08-01 00:00:00 UTC')
    fact.when = Time.parse('2024-09-01 00:00:00 UTC')
    $global = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo,foo/bar' })
    intervals =
      Jp::FakeGithub.new(
        'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
        'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
        'GET /repos/foo/bar' => { id: 43, full_name: 'foo/bar' },
        'GET /repos/foo/foo/releases?per_page=100' => [200, foo],
        'GET /repos/foo/bar/releases?per_page=100' => [200, bar]
      ).run { some_release_interval(fact)[:some_release_interval] }
    assert_equal(
      [gap], intervals,
      "the lonely release of foo/bar became an interval #{intervals.inspect}, seed #{seed}"
    )
  end
end
