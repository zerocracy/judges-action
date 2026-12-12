# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require_relative '../../lib/qos_search'
require_relative '../test__helper'

class TestQosSearch < Jp::Test
  def setup
    @rackenv = ENV.fetch('RACK_ENV', nil)
    ENV['RACK_ENV'] = 'test'
    WebMock.reset!
    WebMock.disable_net_connect!
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    $judge = 'test-qos-search'
    Jp.qoreset
    $global[:octo] = nil
  end

  def teardown
    if @rackenv.nil?
      ENV.delete('RACK_ENV')
    else
      ENV['RACK_ENV'] = @rackenv
    end
  end

  def test_returns_results_while_quota_available
    rate_limit_up
    searchstub('repo:foo/foo type:issue', body: { total_count: 1, items: [{ number: 1 }] })
    found = Jp.qosearch('repo:foo/foo type:issue')
    assert_equal(1, found[:total_count])
    assert_equal(1, found[:items].first[:number])
  end

  def test_does_not_follow_pagination_links
    rate_limit_up
    stub_github(
      'https://api.github.com/search/issues?per_page=100&q=repo:foo/foo%20type:issue',
      body: { total_count: 2, items: [{ number: 1 }] },
      headers: {
        'Content-Type' => 'application/json',
        'X-RateLimit-Remaining' => '999',
        'Link' => '<https://api.github.com/search/issues?page=2&per_page=100&q=repo:foo/foo%20type:issue>; rel="next"'
      }
    )
    Jp.qosearch('repo:foo/foo type:issue')
    assert_not_requested(:get, %r{https://api\.github\.com/search/issues\?page=2})
  end

  def test_does_not_follow_pagination_links_for_code_search
    stub_github(
      'https://api.github.com/rate_limit',
      body: { resources: { code_search: { remaining: 3 }, search: { remaining: 0 } }, rate: { remaining: 999 } }
    )
    stub_github(
      'https://api.github.com/search/code?per_page=100&q=repo:foo/foo%20test',
      body: { total_count: 2, items: [{ name: 'a.rb' }] },
      headers: {
        'Content-Type' => 'application/json',
        'X-RateLimit-Remaining' => '999',
        'Link' => '<https://api.github.com/search/code?page=2&per_page=100&q=repo:foo/foo%20test>; rel="next"'
      }
    )
    assert_nil(Jp.qosearch('repo:foo/foo type:issue'))
    found = Jp.qosearch('repo:foo/foo test', method: :search_code)
    refute_nil(found)
    assert_equal('a.rb', found[:items].first[:name])
    assert_not_requested(:get, %r{https://api\.github\.com/search/code\?page=2})
  end

  def test_secondary_search_limit_postpones_requests_to_other_resources
    stub_github(
      'https://api.github.com/rate_limit',
      body: { resources: { code_search: { remaining: 3 }, search: { remaining: 3 } }, rate: { remaining: 999 } }
    )
    stub_github(
      'https://api.github.com/search/code?per_page=100&q=repo:foo/foo%20test',
      body: { message: 'Secondary rate limit' }, status: 403
    )
    query = 'repo:foo/foo type:issue'
    searchstub(query, body: { total_count: 1, items: [{ number: 1 }] })
    start = Time.utc(2025, 1, 1)
    Time.stub(:now, start) { assert_nil(Jp.qosearch('repo:foo/foo test', method: :search_code)) }
    Time.stub(:now, start + 59) { assert_nil(Jp.qosearch(query)) }
    assert_not_requested(:get, %r{https://api\.github\.com/search/issues})
    Time.stub(:now, start + 60) { assert_equal(1, Jp.qosearch(query)[:total_count]) }
  end

  def test_code_search_quota_does_not_stop_issue_search
    stub_github(
      'https://api.github.com/rate_limit',
      body: { resources: { code_search: { remaining: 0 }, search: { remaining: 3 } }, rate: { remaining: 999 } }
    )
    query = 'repo:foo/foo type:issue'
    searchstub(query, body: { total_count: 1, items: [{ number: 1 }] })
    assert_nil(Jp.qosearch('repo:foo/foo test', method: :search_code))
    assert_not_requested(:get, %r{https://api\.github\.com/search/code})
    assert_equal(1, Jp.qosearch(query)[:total_count])
  end

  def test_skips_search_when_core_quota_low
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 49, limit: 1000 } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '49' }
    )
    assert_nil(Jp.qosearch('repo:foo/foo type:issue'))
    assert_not_requested(:get, %r{https://api\.github\.com/search/issues})
  end

  def test_skips_search_when_search_quota_zero
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 1000, limit: 1000 }, resources: { search: { remaining: 0, limit: 30 } } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '1000' }
    )
    assert_nil(Jp.qosearch('repo:foo/foo type:issue'))
    assert_not_requested(:get, %r{https://api\.github\.com/search/issues})
  end

  def test_skips_search_when_search_quota_missing
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 1000, limit: 1000 } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '1000' }
    )
    assert_nil(Jp.qosearch('repo:foo/foo type:issue'))
    assert_not_requested(:get, %r{https://api\.github\.com/search/issues})
  end

  def test_latches_after_zero_remaining_search_quota
    ratelimits(100)
    searchstub('repo:foo/foo type:issue', body: { total_count: 58, items: [{ number: 1 }] })
    assert_equal(58, Jp.qosearch('repo:foo/foo type:issue')[:total_count])
    $global[:octo] = nil
    ratelimits(0)
    assert_nil(Jp.qosearch('repo:foo/foo type:pr'))
    assert_not_requested(:get, /type:pr/)
  end

  def test_latches_on_too_many_requests
    rate_limit_up
    searchstub('repo:foo/foo type:issue', body: { message: 'API rate limit exceeded' }, remaining: 0, status: 403)
    assert_nil(Jp.qosearch('repo:foo/foo type:issue'))
    assert_nil(Jp.qosearch('repo:foo/foo type:pr'))
  end

  def test_qoreset_clears_the_latch
    ratelimits(0)
    searchstub('repo:foo/foo type:issue', body: { total_count: 0, items: [] }, remaining: 0)
    assert_nil(Jp.qosearch('repo:foo/foo type:issue'))
    Jp.qoreset
    $global[:octo] = nil
    ratelimits(1000)
    searchstub('repo:foo/foo type:pr', body: { total_count: 1, items: [{ number: 2 }] })
    assert_equal(2, Jp.qosearch('repo:foo/foo type:pr')[:items].first[:number])
  end

  def test_dispatches_search_after_window_budget_is_spent
    rate_limit_up
    searchstub('repo:foo/foo type:issue', body: { total_count: 1, items: [{ number: 1 }] })
    Jp.instance_variable_set(:@scount, { $judge => Jp::SEARCH_WINDOW_BUDGET })
    Jp.instance_variable_set(:@swstart, { $judge => Time.now })
    found = Jp.stub(:sleep, nil) { Jp.qosearch('repo:foo/foo type:issue') }
    refute_nil(found, 'search is not dispatched once the window budget is spent')
  end

  def test_sleeps_out_the_rest_of_window_when_budget_is_spent
    rate_limit_up
    searchstub('repo:foo/foo type:issue', body: { total_count: 1, items: [{ number: 1 }] })
    Jp.instance_variable_set(:@scount, { $judge => Jp::SEARCH_WINDOW_BUDGET })
    Jp.instance_variable_set(:@swstart, { $judge => Time.now - Jp::SEARCH_WINDOW_SECONDS + 10 })
    naps = []
    Jp.stub(:sleep, ->(pause) { naps << pause }) { Jp.qosearch('repo:foo/foo type:issue') }
    assert_in_delta(10, naps.sum, 1, 'slept time is not the rest of the window')
  end

  def test_opens_fresh_budget_after_sleeping_out_window
    rate_limit_up
    searchstub('repo:foo/foo type:issue', body: { total_count: 1, items: [{ number: 1 }] })
    naps = []
    Jp.stub(:sleep, ->(pause) { naps << pause }) do
      (2 * Jp::SEARCH_WINDOW_BUDGET).times { Jp.qosearch('repo:foo/foo type:issue') }
    end
    assert_equal(1, naps.size, 'window is not reopened after sleeping out the spent budget')
  end

  def test_resets_budget_after_window_elapses
    rate_limit_up
    Jp::SEARCH_WINDOW_BUDGET.times do
      searchstub('repo:foo/foo type:issue', body: { total_count: 1, items: [{ number: 1 }] })
    end
    Jp::SEARCH_WINDOW_BUDGET.times do
      refute_nil(Jp.qosearch('repo:foo/foo type:issue'))
    end
    Jp.instance_variable_set(:@swstart, { $judge => Time.now - Jp::SEARCH_WINDOW_SECONDS - 1 })
    $global[:octo] = nil
    rate_limit_up
    searchstub('repo:foo/foo type:issue', body: { total_count: 1, items: [{ number: 2 }] })
    refute_nil(Jp.qosearch('repo:foo/foo type:issue'))
  end

  def test_stops_after_too_many_requests_respects_window
    rate_limit_up
    searchstub('repo:foo/foo type:issue', body: { message: 'API rate limit exceeded' }, status: 403)
    assert_nil(Jp.qosearch('repo:foo/foo type:issue'))
    assert_equal(1, Jp.instance_variable_get(:@scount)[$judge])
    assert(Jp.instance_variable_get(:@offquota)[$judge])
    Jp.qoreset
    $global[:octo] = nil
    rate_limit_up
    Jp::SEARCH_WINDOW_BUDGET.times do
      searchstub('repo:foo/foo type:issue', body: { total_count: 1, items: [{ number: 1 }] })
    end
    Jp::SEARCH_WINDOW_BUDGET.times do
      refute_nil(Jp.qosearch('repo:foo/foo type:issue'))
    end
  end

  def test_spends_the_budget_on_the_twenty_fifth_search
    rate_limit_up
    searchstub('repo:foo/foo type:issue', body: { total_count: 1, items: [{ number: 1 }] })
    now = Time.utc(2026, 11, 8, 12)
    naps = []
    Time.stub(:now, -> { now }) do
      Jp.stub(:sleep, ->(pause) { naps << pause }) do
        24.times { refute_nil(Jp.qosearch('repo:foo/foo type:issue')) }
        assert_empty(naps, 'the search slept before the window budget was spent')
        refute_nil(Jp.qosearch('repo:foo/foo type:issue'), 'the twenty-fifth search is not dispatched')
        assert_empty(naps, 'the twenty-fifth search slept, the budget is spent too early')
        assert_equal(25, Jp.instance_variable_get(:@scount)[$judge], 'the budget is not 25 calls')
        assert_requested(:get, %r{https://api\.github\.com/search/issues}, times: 25)
        refute_nil(Jp.qosearch('repo:foo/foo type:issue'), 'the twenty-sixth search is not dispatched after the wait')
        assert_equal(1, naps.size, 'the twenty-sixth search did not wait for the window to end')
        assert_in_delta(60, naps.sum, 0.5, 'the twenty-sixth search did not sleep out the whole window')
      end
    end
    assert_requested(:get, %r{https://api\.github\.com/search/issues}, times: 26)
  end

  def test_keeps_the_budget_spent_just_before_the_window_ends
    rate_limit_up
    searchstub('repo:foo/foo type:issue', body: { total_count: 1, items: [{ number: 1 }] })
    now = Time.utc(2026, 11, 8, 12)
    naps = []
    before =
      lambda do |pause|
        naps << pause
        assert_requested(:get, %r{https://api\.github\.com/search/issues}, times: 25)
      end
    Time.stub(:now, -> { now }) do
      Jp.stub(:sleep, before) do
        25.times { Jp.qosearch('repo:foo/foo type:issue') }
        assert_empty(naps, 'the search slept although the budget was not spent')
        now += 59
        refute_nil(Jp.qosearch('repo:foo/foo type:issue'))
      end
    end
    assert_equal(1, naps.size, 'the search did not wait at 59s, the window ends too early')
    assert_in_delta(1, naps.sum, 0.5, 'the search did not sleep the last second of the window')
    assert_requested(:get, %r{https://api\.github\.com/search/issues}, times: 26)
  end

  def test_reopens_the_budget_at_the_window_end
    rate_limit_up
    searchstub('repo:foo/foo type:issue', body: { total_count: 1, items: [{ number: 1 }] })
    now = Time.utc(2026, 11, 8, 12)
    naps = []
    Time.stub(:now, -> { now }) do
      Jp.stub(:sleep, ->(pause) { naps << pause }) do
        25.times { Jp.qosearch('repo:foo/foo type:issue') }
        now += 60
        refute_nil(Jp.qosearch('repo:foo/foo type:issue'), 'the search is not dispatched at 60s')
      end
    end
    assert_empty(naps, 'the search waited although the window is over at 60s')
    assert_equal(1, Jp.instance_variable_get(:@scount)[$judge], 'the budget is not reopened with a fresh count')
    assert_requested(:get, %r{https://api\.github\.com/search/issues}, times: 26)
  end

  private

  def ratelimits(*remaining)
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      *remaining.map do |left|
        {
          body: {
            resources: { search: { remaining: left, limit: 30 } },
            rate: { remaining: left, limit: 1000 }
          }.to_json,
          headers: {
            'Content-Type' => 'application/json',
            'X-RateLimit-Remaining' => left.to_s
          }
        }
      end
    )
  end

  def searchstub(query, body:, remaining: 999, status: 200)
    stub_github(
      "https://api.github.com/search/issues?per_page=100&q=#{query.gsub(' ', '%20')}",
      body:,
      status:,
      headers: {
        'Content-Type' => 'application/json',
        'X-RateLimit-Remaining' => remaining.to_s
      }
    )
  end
end
