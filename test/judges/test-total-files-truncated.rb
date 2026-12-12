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
    result =
      Jp::FakeGithub.new(paths).run do
        Fbe.stub(:unmask_repos, proc { |&b| b.call('foo/big') }) { total_files(nil) }
      end
    assert_equal({ total_files: 7 }, result)
    paths.delete('GET /repos/foo/big/git/trees/nested?recursive=true')
    $global = {}
    Jp::FakeGithub.new(paths).run do
      Fbe.stub(:unmask_repos, proc { |&b| b.call('foo/big') }) { assert_empty(total_files(nil)) }
    end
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

  def test_drops_the_total_when_a_later_repository_is_truncated
    $judge = 'dimensions-of-terrain'
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'foo/one,foo/two' })
    octo = Object.new
    octo.define_singleton_method(:repository) { |_repo| { size: 100, default_branch: 'master' } }
    octo.define_singleton_method(:tree) do |repo, _branch, **|
      repo == 'foo/one' ? { truncated: false, tree: [{ type: 'blob' }] * 5 } : { truncated: true, tree: [] }
    end
    load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_files.rb'))
    result =
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, proc { |&b| %w[foo/one foo/two].each { |r| b.call(r) } }) { total_files(nil) }
      end
    assert_empty(result, 'the total of foo/one is reported although the tree of foo/two is truncated')
  end

  def test_reports_the_total_when_every_tree_is_complete
    $judge = 'dimensions-of-terrain'
    $loog = Loog::NULL
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'foo/one,foo/two' })
    octo = Object.new
    octo.define_singleton_method(:repository) { |_repo| { size: 100, default_branch: 'master' } }
    octo.define_singleton_method(:tree) do |repo, _branch, **|
      { truncated: false, tree: [{ type: 'blob' }] * (repo == 'foo/one' ? 5 : 3) }
    end
    load(File.join(__dir__, '../../judges/dimensions-of-terrain/total_files.rb'))
    result =
      Fbe.stub(:octo, octo) do
        Fbe.stub(:unmask_repos, proc { |&b| %w[foo/one foo/two].each { |r| b.call(r) } }) { total_files(nil) }
      end
    assert_equal({ total_files: 8 }, result, 'the blobs of both complete trees must add up')
  end
end
