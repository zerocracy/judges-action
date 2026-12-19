# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'octokit'
require_relative 'fake_github'
require_relative 'test__helper'

class TestFakeGithub < Jp::Test
  def test_restores_the_callers_allowed_hosts_after_an_error
    uri = URI('http://fixture.example.invalid')
    WebMock.disable_net_connect!(allow: uri.host) do
      assert_raises(RuntimeError) { Jp::FakeGithub.new.run { raise(RuntimeError, 'test failure') } }
      assert(WebMock.net_connect_allowed?(uri), 'the caller must retain its original permitted host')
    end
  end

  def test_an_outer_server_still_accepts_requests_after_an_inner_server_finishes
    Jp::FakeGithub.new('GET /repos/foo/foo' => { id: 42 }).run do |outer|
      Jp::FakeGithub.new.run { |inner| refute_equal(outer, inner) }
      assert_equal(42, Octokit::Client.new.repository('foo/foo')[:id])
    end
  end

  def test_no_content_has_no_length_or_body_and_head_keeps_only_the_get_length
    body = { name: 'café' }
    Jp::FakeGithub.new('GET /empty' => 204, 'GET /cached' => [304, body], 'HEAD /repos/foo/bar' => body).run do |url|
      uri = URI(url)
      ['GET /empty', 'GET /cached', 'HEAD /repos/foo/bar'].each do |request|
        raw =
          TCPSocket.open(uri.host, uri.port) do |socket|
            socket.write("#{request} HTTP/1.1\r\nHost: #{uri.host}\r\n\r\n")
            socket.read
          end
        headers, content = raw.split("\r\n\r\n", 2)
        assert_empty(content, request)
        if request == 'GET /empty'
          assert_includes(headers, '204')
          refute_includes(headers, 'Content-Length:')
        else
          assert_includes(headers, "Content-Length: #{body.to_json.bytesize}")
        end
      end
    end
  end

  def test_serves_array_body
    seed = Random.new_seed
    number = Random.new(seed).rand(1_000_000)
    Jp::FakeGithub.new(
      'GET /repos/foo/foo/releases' => [{ id: number, name: 'Ω первый' }]
    ).run do
      assert_equal(
        number, Octokit::Client.new.releases('foo/foo').first[:id],
        "the array body did not reach the client as the single release declared, seed #{seed}"
      )
    end
  end

  def test_serves_array_body_of_several_items
    seed = Random.new_seed
    random = Random.new(seed)
    numbers = [random.rand(1_000_000), random.rand(1_000_000)]
    Jp::FakeGithub.new(
      'GET /repos/foo/foo/releases' => [{ id: numbers.first, name: '' }, { id: numbers.last, name: 'Ω' }]
    ).run do
      assert_equal(
        numbers, Octokit::Client.new.releases('foo/foo').map { |release| release[:id] },
        "the array body of two releases did not reach the client in the order declared, seed #{seed}"
      )
    end
  end

  def test_serves_empty_array_body
    Jp::FakeGithub.new(
      'GET /repos/foo/foo/releases' => []
    ).run do
      assert_empty(
        Octokit::Client.new.releases('foo/foo'),
        'the empty array body did not reach the client as an empty list of releases'
      )
    end
  end

  def test_follows_the_next_release_page
    Jp::FakeGithub.new(
      'GET /repos/foo/foo/releases?per_page=100' => [
        200, [{ id: 1 }], { 'Link' => '</repos/foo/foo/releases?page=2>; rel="next"' }
      ],
      'GET /repos/foo/foo/releases?page=2' => [{ id: 2 }]
    ).run do
      client = Octokit::Client.new(auto_paginate: true)
      assert_equal([1, 2], client.releases('foo/foo').map { |release| release[:id] })
    end
  end

  def test_serves_status_paired_with_array_body
    seed = Random.new_seed
    number = Random.new(seed).rand(1_000_000)
    Jp::FakeGithub.new(
      'GET /repos/foo/foo/releases' => [200, [{ id: number, name: '' }]]
    ).run do
      assert_equal(
        number, Octokit::Client.new.releases('foo/foo').first[:id],
        "the status paired with an array body did not reach the client as the release declared, seed #{seed}"
      )
    end
  end

  def test_serves_hash_body
    seed = Random.new_seed
    number = Random.new(seed).rand(1_000_000)
    Jp::FakeGithub.new(
      'GET /repos/foo/foo' => { id: number, full_name: 'foo/foo' }
    ).run do
      assert_equal(
        number, Octokit::Client.new.repository('foo/foo')[:id],
        "the hash body did not reach the client as the repository declared, seed #{seed}"
      )
    end
  end
end
