# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/patches/unmask_repos'
require_relative '../fake_github'
require_relative '../test__helper'

class TestUnmaskRepos < Jp::Test
  ORGANIZATION = 'GET /orgs/foo/repos?per_page=100&type=all'
  USER = 'GET /users/foo/repos?per_page=100'
  PINNED = 'GET /repos/bar/bar'

  def expand(masks, routes)
    $loog = Loog::NULL
    quota = 'GET /rate_limit'
    server = Jp::FakeGithub.new(routes.merge(quota => { rate: { remaining: 1000, limit: 1000 } }))
    repos =
      server.run do
        Fbe.unmask_repos(options: Judges::Options.new({ 'repositories' => masks }), global: {}, loog: Loog::NULL)
      end
    [repos.sort, server.requests.reject { |request| request == quota }]
  end

  def test_falls_back_to_user_repositories_when_organization_is_absent
    repos, requests = expand(
      'foo/*',
      ORGANIZATION => 404,
      USER => [{ full_name: 'foo/first' }],
      'GET /repos/foo/first' => { full_name: 'foo/first', archived: false }
    )
    assert_equal(['foo/first'], repos)
    assert_equal([ORGANIZATION, USER, 'GET /repos/foo/first'], requests)
  end

  def test_fetches_the_owner_listing_once_for_two_wildcard_masks
    repos, requests = expand(
      'foo/a*,foo/b*',
      ORGANIZATION => %w[foo/alpha foo/beta foo/unrelated].map { |name| { full_name: name } },
      'GET /repos/foo/alpha' => { full_name: 'foo/alpha', archived: false },
      'GET /repos/foo/beta' => { full_name: 'foo/beta', archived: false }
    )
    assert_equal(%w[foo/alpha foo/beta], repos)
    assert_equal({ ORGANIZATION => 1, 'GET /repos/foo/alpha' => 1, 'GET /repos/foo/beta' => 1 }, requests.tally)
  end

  def test_fetches_every_repository_once
    repos, requests = expand('bar/bar', PINNED => { full_name: 'bar/bar', archived: false })
    assert_equal(['bar/bar'], repos)
    assert_equal([PINNED], requests)
  end

  def test_skips_the_mask_when_organization_listing_is_forbidden
    repos, requests = expand('foo/*,bar/bar', ORGANIZATION => 403, PINNED => { full_name: 'bar/bar', archived: false })
    assert_equal(['bar/bar'], repos)
    assert_equal([ORGANIZATION, PINNED], requests.uniq)
  end

  def test_skips_the_mask_when_neither_organization_nor_user_exists
    repos, requests = expand(
      'foo/*,bar/bar', ORGANIZATION => 404, USER => 404, PINNED => { full_name: 'bar/bar', archived: false }
    )
    assert_equal(['bar/bar'], repos)
    assert_equal([ORGANIZATION, USER, PINNED], requests)
  end

  def test_skips_the_mask_when_github_fails_to_list_the_organization
    repos, requests = expand('foo/*,bar/bar', ORGANIZATION => 500, PINNED => { full_name: 'bar/bar', archived: false })
    assert_equal(['bar/bar'], repos)
    assert_equal([ORGANIZATION, PINNED], requests.uniq)
  end

  def test_delegates_to_upstream_unmask_repos_and_restores_octo
    rate_limit_up
    stub_github('https://api.github.com/repos/bar/bar', body: { full_name: 'bar/bar', archived: false })
    $loog = Loog::NULL
    called = false
    orig = Fbe.method(:unmask_repos_upstream)
    Fbe.define_singleton_method(:unmask_repos_upstream) do |**args|
      called = true
      orig.call(**args)
    end
    before = Fbe.method(:octo)
    result = Fbe.unmask_repos(
      options: Judges::Options.new({ 'repositories' => 'bar/bar' }), global: {}, loog: Loog::NULL
    )
    assert(called, 'Fbe.unmask_repos must delegate to the upstream gem implementation')
    assert_equal(['bar/bar'], result)
    assert_equal(before.source_location, Fbe.method(:octo).source_location)
  ensure
    Fbe.define_singleton_method(:unmask_repos_upstream, orig) if orig
  end

  def test_survives_network_errors_when_listing_and_checking_repositories
    rate_limit_up
    stub_github('https://api.github.com/orgs/foo/repos?per_page=100&type=all', body: {}, status: 401)
    stub_github('https://api.github.com/repos/bar/flaky', body: {}, status: 401)
    $loog = Loog::NULL
    yielded = []
    opts = Judges::Options.new({ 'repositories' => 'foo/*,bar/flaky,bar/flaky' })
    Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL) { |repo| yielded << repo }
    assert_equal(['bar/flaky'], yielded)
  end

  def test_restores_octo_when_no_repositories_match
    rate_limit_up
    stub_github('https://api.github.com/orgs/empty/repos?per_page=100&type=all', body: [])
    $loog = Loog::NULL
    before = Fbe.method(:octo).source_location
    assert_raises(Fbe::Error) do
      Fbe.unmask_repos(options: Judges::Options.new({ 'repositories' => 'empty/*' }), global: {}, loog: Loog::NULL)
    end
    assert_equal(before, Fbe.method(:octo).source_location)
  end
end
