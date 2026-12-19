# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/patches/unmask_repos'
require_relative '../fake_github'
require_relative '../test__helper'

class TestUnmaskReposUniq < Jp::Test
  def test_rejects_extra_path_components_before_expanding_inclusions_or_exclusions
    %w[foo/*/docs foo/*,-foo/first/docs foo/first/docs].each do |mask|
      server = Jp::FakeGithub.new(
        'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
        'GET /orgs/foo/repos?per_page=100&type=all' => [{ full_name: 'foo/first' }, { full_name: 'foo/second' }],
        'GET /repos/foo/first' => { full_name: 'foo/first', archived: false },
        'GET /repos/foo/second' => { full_name: 'foo/second', archived: false }
      )
      server.run do
        options = Judges::Options.new({ 'repositories' => mask })
        error = assert_raises(Fbe::Error, mask) { Fbe.unmask_repos(options:, global: {}, loog: Loog::NULL) }
        assert_includes(error.message, mask.split(',').last)
      end
      assert_empty(server.requests, "unexpected requests for #{mask}")
    end
  end

  def test_yields_a_pinned_repository_once
    $loog = Loog::NULL
    repositories =
      Jp::FakeGithub.new(
        'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
        'GET /orgs/foo/repos?per_page=100&type=all' => [{ full_name: 'foo/first' }, { full_name: 'foo/second' }],
        'GET /repos/foo/first' => { full_name: 'foo/first', archived: false },
        'GET /repos/foo/second' => { full_name: 'foo/second', archived: false }
      ).run do
        Fbe.unmask_repos(
          options: Judges::Options.new({ 'repositories' => 'foo/*,foo/first' }), global: {}, loog: Loog::NULL
        ).sort
      end
    assert_equal(
      %w[foo/first foo/second], repositories,
      'a repository matched by a wildcard and pinned by name cannot appear twice'
    )
  end
end
