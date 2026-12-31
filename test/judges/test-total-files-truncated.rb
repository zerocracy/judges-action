# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../fake_github'
require_relative '../test__helper'

class TestTotalFilesTruncated < Jp::Test
  def test_large_repository_counts_complete_subtrees_by_path
    $options = Judges::Options.new({ 'repositories' => 'foo/big' })
    $loog = Loog::NULL
    $global = {}
    load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_files.rb'))
    paths = {
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repos/foo/big' => { size: 100, default_branch: 'main' },
      'GET /repos/foo/big/git/trees/main?recursive=true' =>
        { sha: 'root', truncated: true, tree: [{ type: 'blob' }] },
      'GET /repos/foo/big/git/trees/root' =>
        { tree: [{ type: 'blob' }, { type: 'tree', sha: 'lib' }, { type: 'tree', sha: 'lib' }, { type: 'commit' }] },
      'GET /repos/foo/big/git/trees/lib?recursive=true' => { sha: 'lib', truncated: true, tree: [] },
      'GET /repos/foo/big/git/trees/lib' => { tree: [{ type: 'tree', sha: 'nested' }, { type: 'blob' }] },
      'GET /repos/foo/big/git/trees/nested?recursive=true' => { tree: [{ type: 'blob' }, { type: 'blob' }] }
    }
    server = Jp::FakeGithub.new(paths)
    result =
      server.run do
        Fbe.stub(:unmask_repos, proc { |&b| b.call('foo/big') }) { total_files(nil) }
      end
    assert_equal({ total_files: 7 }, result)
    %w[lib?recursive=true lib nested?recursive=true].each do |path|
      request = "GET /repos/foo/big/git/trees/#{path}"
      assert_equal(1, server.requests.count(request), request)
    end
    paths.delete('GET /repos/foo/big/git/trees/nested?recursive=true')
    $global = {}
    Jp::FakeGithub.new(paths).run do
      Fbe.stub(:unmask_repos, proc { |&b| b.call('foo/big') }) { assert_empty(total_files(nil)) }
    end
  end

  def test_missing_listings_do_not_establish_a_zero_file_count
    $options = Judges::Options.new({ 'repositories' => 'foo/one' })
    $loog = Loog::NULL
    load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_files.rb'))
    paths = {
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repos/foo/one' => { size: 100, default_branch: 'main' }
    }
    count =
      lambda do |listing|
        $global = {}
        paths['GET /repos/foo/one/git/trees/main?recursive=true'] = listing
        Jp::FakeGithub.new(paths).run do
          Fbe.stub(:unmask_repos, proc { |&b| b.call('foo/one') }) { total_files(nil) }
        end
      end
    assert_empty(count.call(sha: 'root', truncated: false))
    assert_empty(count.call(sha: 'root', tree: nil))
    assert_equal({ total_files: 0 }, count.call(sha: 'root', tree: []))
  end

  def test_says_that_the_whole_total_is_dropped
    $judge = 'dimensions-of-terrain'
    $loog = Loog::Buffer.new
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'foo/one,foo/two' })
    octo = Object.new
    octo.define_singleton_method(:repository) { |_repo| { size: 100, default_branch: 'master' } }
    octo.define_singleton_method(:tree) { |_repo, _branch, **| { truncated: true, tree: [] } }
    load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_files.rb'))
    result =
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, proc { |&b| %w[foo/one foo/two].each { |r| b.call(r) } }) { total_files(nil) }
      end
    assert_empty(result)
    assert_includes($loog.to_s, 'not reported')
  end
end
