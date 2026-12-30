# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require_relative '../../lib/qos_search'
require_relative '../fake_github'
require_relative '../test__helper'

class TestQosSearchTransient < Jp::Test
  SEARCH = 'GET /search/issues?per_page=100&q=repo%3Afoo%2Ffoo+type%3Aissue'

  def setup
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::Buffer.new
    $judge = 'test-qos-search-transient'
    Jp.qoreset
  end

  def test_answers_nil_on_a_connection_failure
    server = Jp::FakeGithub.new(routes)
    server.define_singleton_method(:answer) do |socket, method, path|
      next if path.start_with?('/search/issues?')
      super(socket, method, path)
    end
    server.run { assert_nil(Jp.qosearch('repo:foo/foo type:issue')) }
    assert_includes(server.requests, SEARCH)
    assert_empty(server.requests - (routes.keys + [SEARCH]))
    assert_includes($loog.to_s, 'Faraday::ConnectionFailed')
  end

  def test_forbidden_latches_the_next_search
    rate_limit_up
    stub_request(:get, %r{search/issues}).to_return(
      status: 403,
      body: { message: 'You have triggered an abuse detection mechanism' }.to_json,
      headers: { 'Content-Type' => 'application/json' }
    )
    assert_nil(Jp.qosearch('repo:foo/foo type:issue'))
    $global[:octo] = nil
    assert_nil(Jp.qosearch('repo:foo/foo type:pr'))
    assert_requested(:get, 'https://api.github.com/rate_limit', times: 1)
    assert_requested(:get, %r{search/issues}, times: 1)
  end

  def test_stops_searching_after_abuse_detection
    server = Jp::FakeGithub.new(
      routes.merge(
        SEARCH => [
          403,
          { message: 'You have triggered an abuse detection mechanism' }
      ]
      )
    )
    server.run do
      assert_nil(Jp.qosearch('repo:foo/foo type:issue'))
      assert_includes(server.requests, SEARCH)
      assert_empty(server.requests - (routes.keys + [SEARCH]))
      before = server.requests.dup
      assert_nil(Jp.qosearch('repo:foo/foo type:pr'))
      assert_equal(before, server.requests)
    end
  end

  private

  def routes
    {
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } },
        rate: { remaining: 1000, limit: 1000 }
      }
    }
  end
end
