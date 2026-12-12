# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../../judges/quality-of-service/some_release_hoc_size'
require_relative '../fake_github'
require_relative '../test__helper'

class TestReleaseSizeBoundary < Jp::Test
  def test_counts_a_release_published_at_a_shared_boundary_in_the_later_window
    $global = {}
    $options = Judges::Options.new({ 'repositories' => 'org/project' })
    $loog = Loog::NULL
    $judge = 'quality-of-service'
    $epoch = $kickoff = Time.now
    shared = Time.utc(2026, 8, 31, 16, 16, 45)
    fact = Struct.new(:since, :when)
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 } },
      'GET /repos/org/project' => { id: 11, full_name: 'org/project', default_branch: 'master' },
      'GET /repos/org/project/releases?per_page=100' => [
        { tag_name: 'v2', published_at: shared.iso8601 },
        { tag_name: 'v1', published_at: (shared - (30 * 86_400)).iso8601 }
      ],
      'GET /repos/org/project/compare/v1...v2?per_page=100' => { total_commits: 56, files: [{ changes: 2135 }] }
    )
    server.run do
      samples = [fact.new(shared - 86_400, shared), fact.new(shared, shared + 86_400)].map { some_release_hoc_size(_1) }
      assert_equal([[], [2135]], samples.map { _1[:some_release_hoc_size] })
      assert_equal([[], [56]], samples.map { _1[:some_release_commits_size] })
    end
  end
end
