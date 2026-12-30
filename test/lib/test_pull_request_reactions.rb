# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/pull_request'
require_relative '../fake_github'
require_relative '../test__helper'

class TestPullRequestReactions < Jp::Test
  def test_counts_only_the_positive_reactions
    $options = Judges::Options.new({})
    $global = {}
    $loog = Loog::NULL
    count =
      Jp::FakeGithub.new(
        'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
        'GET /repos/foo/foo/issues/comments/101/reactions' => [
          { user: { id: 42 }, content: '-1' },
          { user: { id: 43 }, content: 'confused' },
          { user: { id: 44 }, content: 'heart' }
        ]
      ).run do
        Jp.count_appreciated_comments({ base: { repo: { full_name: 'foo/foo' } } }, [{ id: 101, user: { id: 7 } }], [])
      end
    assert_equal(1, count)
  end
end
