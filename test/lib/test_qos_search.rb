# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'stringio'
require_relative '../../lib/qos_search'
require_relative '../fake_github'
require_relative '../test__helper'

class TestQosSearch < Jp::Test
  ISSUE = 'repo:foo/foo type:issue'
  CODE = 'repo:foo/foo test'
  PULL = 'repo:foo/foo type:pr'
  RATE = 'GET /rate_limit'
  ISSUES = 'GET /search/issues?per_page=100&q=repo%3Afoo%2Ffoo+type%3Aissue'
  FILES = 'GET /search/code?per_page=100&q=repo%3Afoo%2Ffoo+test'
  PULLS = 'GET /search/issues?per_page=100&q=repo%3Afoo%2Ffoo+type%3Apr'

  class LinkedSearch < Jp::FakeGithub
    def initialize(routes, first, following)
      super(routes)
      @first = first
      @following = following
    end

    private

    def answer(socket, method, path)
      return super unless "#{method} #{path}" == @first
      page = StringIO.new
      super(page, method, path)
      socket.print(page.string.sub("\r\n", "\r\nLink: <#{@following}>; rel=\"next\"\r\n"))
    end
  end

  def setup
    @rackenv = ENV.fetch('RACK_ENV', nil)
    ENV['RACK_ENV'] = 'test'
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    $judge = 'test-qos-search'
    Jp.qoreset
  end

  def teardown
    if @rackenv.nil?
      ENV.delete('RACK_ENV')
    else
      ENV['RACK_ENV'] = @rackenv
    end
  end

  def test_returns_results_while_quota_available
    with_github do |server|
      found = Jp.qosearch(ISSUE)
      assert_equal(1, found[:total_count])
      assert_equal(1, found[:items].first[:number])
      assert_includes(server.requests, ISSUES)
    end
  end

  def test_does_not_follow_pagination_links
    with_pages(ISSUES, [{ number: 1 }, { number: 2 }]) do |server, following|
      found = Jp.qosearch(ISSUE)
      assert_equal([1], found[:items].map { |issue| issue[:number] })
      refute_includes(server.requests, following)
      client = Octokit::Client.new(auto_paginate: true)
      assert_equal([1, 2], client.search_issues(ISSUE)[:items].map { |issue| issue[:number] })
      assert_includes(server.requests, following)
    end
  end

  def test_does_not_follow_pagination_links_for_code_search
    with_pages(FILES, [{ name: 'a.rb' }, { name: 'b.rb' }], search: 0) do |server, following|
      assert_nil(Jp.qosearch(ISSUE))
      refute_includes(server.requests, ISSUES)
      found = Jp.qosearch(CODE, method: :search_code)
      assert_equal(['a.rb'], found[:items].map { |file| file[:name] })
      refute_includes(server.requests, following)
      client = Octokit::Client.new(auto_paginate: true)
      assert_equal(%w[a.rb b.rb], client.search_code(CODE)[:items].map { |file| file[:name] })
      assert_includes(server.requests, following)
    end
  end

  def test_secondary_search_limit_postpones_requests_to_other_resources
    routes = { FILES => [403, { message: 'Secondary rate limit' }], ISSUES => issues }
    with_github(routes, search: 3, code: 3) do |server|
      start = Time.utc(2025, 1, 1)
      Time.stub(:now, start) { assert_nil(Jp.qosearch(CODE, method: :search_code)) }
      Time.stub(:now, start + 59) { assert_nil(Jp.qosearch(ISSUE)) }
      refute_includes(server.requests, ISSUES)
      Time.stub(:now, start + 60) { assert_equal(1, Jp.qosearch(ISSUE)[:total_count]) }
      assert_includes(server.requests, FILES)
      assert_includes(server.requests, ISSUES)
    end
  end

  def test_code_search_quota_does_not_stop_issue_search
    with_github(search: 3, code: 0) do |server|
      assert_nil(Jp.qosearch(CODE, method: :search_code))
      refute_includes(server.requests, FILES)
      assert_equal(1, Jp.qosearch(ISSUE)[:total_count])
    end
  end

  def test_skips_search_when_core_quota_low
    with_github({ RATE => quota(core: 49, search: 30) }) do |server|
      assert_nil(Jp.qosearch(ISSUE))
      assert_equal([RATE], server.requests.uniq)
    end
  end

  def test_skips_search_when_search_quota_zero
    with_github({}, search: 0) do |server|
      assert_nil(Jp.qosearch(ISSUE))
      assert_equal([RATE], server.requests.uniq)
    end
  end

  def test_skips_search_when_search_quota_missing
    with_github({ RATE => { rate: { remaining: 1000, limit: 1000 } } }) do |server|
      assert_nil(Jp.qosearch(ISSUE))
      assert_equal([RATE], server.requests.uniq)
    end
  end

  def test_latches_after_zero_remaining_search_quota
    routes = { ISSUES => issues(total: 58) }
    with_github(routes, search: 100, core: 100) do |server|
      assert_equal(58, Jp.qosearch(ISSUE)[:total_count])
      $global[:octo] = nil
      routes[RATE] = quota(core: 0, search: 0)
      assert_nil(Jp.qosearch(PULL))
      refute_includes(server.requests, PULLS)
    end
  end

  def test_latches_on_too_many_requests
    with_github({ ISSUES => [403, { message: 'API rate limit exceeded' }] }) do |server|
      assert_nil(Jp.qosearch(ISSUE))
      assert_nil(Jp.qosearch(PULL))
      assert_includes(server.requests, ISSUES)
      refute_includes(server.requests, PULLS)
    end
  end

  def test_latch_lifts_after_the_search_window
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { resources: { search: { remaining: 0, limit: 30 } }, rate: { remaining: 1000, limit: 1000 } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '1000' }
    )
    assert_nil(Jp.qosearch('repo:foo/foo type:issue'))
    assert(Jp.instance_variable_get(:@offquota)[$judge], 'search quota latch is not set')
    Jp.instance_variable_set(:@offquotatime, { $judge => Time.now - Jp::SEARCH_WINDOW_SECONDS - 1 })
    $global[:octo] = nil
    rate_limit_up
    searchstub('repo:foo/foo type:pr', body: { total_count: 1, items: [{ number: 2 }] })
    assert_equal(1, Jp.qosearch('repo:foo/foo type:pr')[:total_count])
  end

  def test_latch_blocks_a_probe_within_the_window
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { resources: { search: { remaining: 0, limit: 30 } }, rate: { remaining: 1000, limit: 1000 } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '1000' }
    )
    assert_nil(Jp.qosearch('repo:foo/foo type:issue'))
    assert(Jp.instance_variable_get(:@offquota)[$judge], 'search quota latch is not set')
    $global[:octo] = nil
    rate_limit_up
    searchstub('repo:foo/foo type:pr', body: { total_count: 1, items: [{ number: 2 }] })
    assert_nil(Jp.qosearch('repo:foo/foo type:pr'))
    assert_requested(:get, 'https://api.github.com/rate_limit', times: 1)
    assert_not_requested(:get, /type:pr/)
  end

  def test_missing_search_quota_latches_once
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 1000, limit: 1000 } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '1000' }
    )
    assert_nil(Jp.qosearch('repo:foo/foo type:issue'))
    assert(Jp.instance_variable_get(:@offquota)[$judge], 'missing search quota latch is not set')
    $global[:octo] = nil
    assert_nil(Jp.qosearch('repo:foo/foo type:pr'))
    assert_requested(:get, 'https://api.github.com/rate_limit', times: 1)
    assert_not_requested(:get, %r{search/issues})
  end

  def test_qoreset_clears_the_latch
    routes = { PULLS => { total_count: 1, items: [{ number: 2 }] } }
    with_github(routes, search: 0, core: 0) do |server|
      assert_nil(Jp.qosearch(ISSUE))
      refute_includes(server.requests, ISSUES)
      Jp.qoreset
      $global[:octo] = nil
      routes[RATE] = quota
      assert_equal(2, Jp.qosearch(PULL)[:items].first[:number])
    end
  end

  def test_dispatches_search_after_window_budget_is_spent
    with_github do
      Jp.instance_variable_set(:@scount, { $judge => Jp::SEARCH_WINDOW_BUDGET })
      Jp.instance_variable_set(:@swstart, { $judge => Time.now })
      found = Jp.stub(:sleep, nil) { Jp.qosearch(ISSUE) }
      refute_nil(found, 'search is not dispatched once the window budget is spent')
    end
  end

  def test_sleeps_out_the_rest_of_window_when_budget_is_spent
    with_github do
      Jp.instance_variable_set(:@scount, { $judge => Jp::SEARCH_WINDOW_BUDGET })
      Jp.instance_variable_set(:@swstart, { $judge => Time.now - Jp::SEARCH_WINDOW_SECONDS + 10 })
      naps = []
      Jp.stub(:sleep, ->(pause) { naps << pause }) { Jp.qosearch(ISSUE) }
      assert_in_delta(10, naps.sum, 1, 'slept time is not the rest of the window')
    end
  end

  def test_opens_fresh_budget_after_sleeping_out_window
    with_github do
      naps = []
      Jp.stub(:sleep, ->(pause) { naps << pause }) do
        (2 * Jp::SEARCH_WINDOW_BUDGET).times { Jp.qosearch(ISSUE) }
      end
      assert_equal(1, naps.size, 'window is not reopened after sleeping out the spent budget')
    end
  end

  def test_resets_budget_after_window_elapses
    routes = { ISSUES => issues }
    with_github(routes) do
      Jp::SEARCH_WINDOW_BUDGET.times { refute_nil(Jp.qosearch(ISSUE)) }
      Jp.instance_variable_set(:@swstart, { $judge => Time.now - Jp::SEARCH_WINDOW_SECONDS - 1 })
      $global[:octo] = nil
      routes[ISSUES] = { total_count: 1, items: [{ number: 2 }] }
      assert_equal(2, Jp.qosearch(ISSUE)[:items].first[:number])
    end
  end

  def test_stops_after_too_many_requests_respects_window
    routes = { ISSUES => [403, { message: 'API rate limit exceeded' }] }
    with_github(routes) do
      assert_nil(Jp.qosearch(ISSUE))
      assert_equal(1, Jp.instance_variable_get(:@scount)[$judge])
      assert(Jp.instance_variable_get(:@offquota)[$judge])
      Jp.qoreset
      $global[:octo] = nil
      routes[ISSUES] = issues
      Jp::SEARCH_WINDOW_BUDGET.times { refute_nil(Jp.qosearch(ISSUE)) }
    end
  end

  private

  def issues(total: 1)
    { total_count: total, items: [{ number: 1 }] }
  end

  def quota(core: 1000, search: 30, code: 3)
    {
      rate: { remaining: core, limit: 1000 },
      resources: { search: { remaining: search, limit: 30 }, code_search: { remaining: code, limit: 10 } }
    }
  end

  def with_pages(first, items, search: 30)
    following = first.delete_prefix('GET ').sub('?', '?page=2&')
    routes = {
      RATE => quota(search:),
      first => { total_count: 2, items: [items.first] },
      "GET #{following}" => { total_count: 2, items: [items.last] }
    }
    server = LinkedSearch.new(routes, first, following)
    server.run { yield(server, "GET #{following}") }
    assert_empty(server.requests - routes.keys)
  end

  def with_github(routes = { ISSUES => issues }, **limits)
    routes[RATE] ||= quota(**limits)
    server = Jp::FakeGithub.new(routes)
    server.run { yield(server) }
    assert_empty(server.requests - routes.keys)
  end
end
