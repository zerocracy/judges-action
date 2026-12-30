# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative '../fake_github'
require_relative '../test__helper'

class TestEraseRepository < Jp::Test
  def test_erase_not_found_repository
    routes = {
      'GET /rate_limit' => { rate: { remaining: 222 } },
      'GET /repositories/1234' => { id: 1234, name: 'foo', full_name: 'foo/foo' },
      'GET /repositories/1235' => { id: 1235, name: 'bar', full_name: 'foo/bar' },
      'GET /repositories/404123' => [404, ''],
      'GET /repositories/404124' => [404, '']
    }
    fb = Factbase.new
    fb.insert.then do |f|
      f._id = 1
      f.where = 'github'
      f.repository = 1234
    end
    fb.insert.then do |f|
      f._id = 2
      f.where = 'github'
      f.repository = 404_123
    end
    fb.insert.then do |f|
      f._id = 3
      f.where = 'github'
      f.repository = 1235
    end
    fb.insert.then do |f|
      f._id = 4
      f.where = 'github'
      f.repository = 404_124
    end
    fb.insert.then do |f|
      f._id = 5
      f.where = 'gitlab'
      f.repository = 404_123
    end
    fb.insert.then do |f|
      f._id = 6
      f.where = 'github'
    end
    fb.insert.then do |f|
      f._id = 7
      f.where = 'gitlab'
    end
    server = Jp::FakeGithub.new(routes)
    server.run { load_it('erase-repository', fb) }
    assert_empty(server.requests - routes.keys)
    assert_empty(routes.keys - server.requests)
    assert_equal(5, fb.query('(exists repository)').each.to_a.size)
    assert_equal(2, fb.query('(exists stale)').each.to_a.size)
    assert_equal(2, fb.query('(absent repository)').each.to_a.size)
    assert_equal(4, fb.query('(and (eq where "github") (exists repository))').each.to_a.size)
    assert_equal(1, fb.query('(and (eq where "github") (absent repository))').each.to_a.size)
    assert_equal(1, fb.query('(and (eq where "gitlab") (exists repository))').each.to_a.size)
    assert_equal(1, fb.query('(and (eq where "gitlab") (absent repository))').each.to_a.size)
  end

  def test_erase_deprecated_repository
    routes = { 'GET /rate_limit' => { rate: { remaining: 222 } }, 'GET /repositories/410123' => [410, ''] }
    fb = Factbase.new
    fb.insert.then do |f|
      f._id = 1
      f.where = 'github'
      f.repository = 410_123
    end
    server = Jp::FakeGithub.new(routes)
    server.run { load_it('erase-repository', fb) }
    assert_empty(server.requests - routes.keys)
    assert_includes(server.requests, 'GET /repositories/410123')
    assert_equal(1, fb.query('(exists stale)').each.to_a.size)
    assert_equal('repository', fb.query('(exists stale)').each.to_a.first.stale)
  end

  def test_forbidden_repository_is_not_erased
    routes = { 'GET /rate_limit' => { rate: { remaining: 222 } }, 'GET /repositories/403123' => [403, ''] }
    fb = Factbase.new
    fb.insert.then do |f|
      f._id = 1
      f.where = 'github'
      f.repository = 403_123
    end
    server = Jp::FakeGithub.new(routes)
    server.run { load_it('erase-repository', fb) }
    assert_empty(server.requests - routes.keys)
    assert_includes(server.requests, 'GET /repositories/403123')
    assert_equal(0, fb.query('(exists stale)').each.to_a.size)
    assert_equal(1, fb.query('(and (eq where "github") (exists repository) (absent stale))').each.to_a.size)
  end

  def test_forbidden_repository_skipped_on_subsequent_facts
    routes = { 'GET /rate_limit' => { rate: { remaining: 222 } }, 'GET /repositories/403999' => [403, ''] }
    fb = Factbase.new
    fb.insert.then do |f|
      f._id = 1
      f.where = 'github'
      f.repository = 403_999
    end
    fb.insert.then do |f|
      f._id = 2
      f.where = 'github'
      f.repository = 403_999
    end
    server = Jp::FakeGithub.new(routes)
    server.run { load_it('erase-repository', fb) }
    assert_empty(server.requests - routes.keys)
    assert_equal(1, server.requests.count('GET /repositories/403999'))
  end

  def test_names_forbidden_repository_in_trace
    WebMock.disable_net_connect!
    seed = Random.new_seed
    id = Random.new(seed).rand(100_000..999_999)
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_github("https://api.github.com/repositories/#{id}", body: '', status: 403)
    fb = Factbase.new
    fb.insert.then do |f|
      f._id = 1
      f.where = 'github'
      f.repository = id
    end
    loog = Loog::Buffer.new
    load_it('erase-repository', fb, loog:)
    assert_includes(
      loog.to_s, "GitHub repository ##{id} is not accessible",
      "Trace of forbidden repository ##{id} does not name it, seed #{seed}"
    )
  end

  def test_erases_missing_repository_after_forbidden_one
    WebMock.disable_net_connect!
    seed = Random.new_seed
    id = Random.new(seed).rand(100_000..999_999)
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_github("https://api.github.com/repositories/#{id}", body: '', status: 403)
    stub_github("https://api.github.com/repositories/#{id + 1}", body: '', status: 404)
    fb = Factbase.new
    fb.insert.then do |f|
      f._id = 1
      f.where = 'github'
      f.repository = id
    end
    fb.insert.then do |f|
      f._id = 2
      f.where = 'github'
      f.repository = id + 1
    end
    load_it('erase-repository', fb)
    assert_equal(
      [id + 1], fb.query('(exists stale)').each.map(&:repository),
      "Missing repository ##{id + 1} after forbidden ##{id} is not erased, seed #{seed}"
    )
  end

  def test_runs_without_fbe_consider
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, 'fbe'))
      File.write(File.join(dir, 'fbe/consider.rb'), "raise('fbe/consider is loaded by erase-repository')\n")
      script = <<~RUBY
        require 'factbase'
        require 'judges/options'
        require 'loog'
        $fb = Factbase.new
        $global = {}
        $options = Judges::Options.new({ 'testing' => true })
        $loog = Loog::NULL
        $judge = 'erase-repository'
        load(#{File.join(__dir__, '../../judges/erase-repository/erase-repository.rb').inspect})
      RUBY
      out, status = Open3.capture2e('ruby', '-I', dir, '-e', script)
      assert_predicate(status, :success?, "erase-repository does not run without fbe/consider: #{out}")
    end
  end
end
