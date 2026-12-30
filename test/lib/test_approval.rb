# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'time'
require_relative '../../lib/approval'
require_relative '../test__helper'

class TestApproval < Minitest::Test
  def test_takes_the_last_approval
    reviews = [
      { state: 'CHANGES_REQUESTED', submitted_at: Time.parse('2025-06-20 10:00:00 UTC') },
      { state: 'APPROVED', submitted_at: Time.parse('2025-06-27 18:00:00 UTC') }
    ]
    assert_equal(
      Time.parse('2025-06-27 18:00:00 UTC'),
      Jp.approval(reviews, Time.parse('2025-06-27 19:00:05 UTC'))[:submitted_at]
    )
  end

  def test_skips_an_approval_after_the_pull_was_closed
    reviews = [
      { state: 'APPROVED', submitted_at: Time.parse('2025-06-21 10:00:00 UTC') },
      { state: 'APPROVED', submitted_at: Time.parse('2025-07-01 10:00:00 UTC') }
    ]
    assert_equal(
      Time.parse('2025-06-21 10:00:00 UTC'),
      Jp.approval(reviews, Time.parse('2025-06-27 19:00:05 UTC'))[:submitted_at]
    )
  end

  def test_takes_the_last_review_when_nothing_was_approved
    reviews = [
      { state: 'CHANGES_REQUESTED', submitted_at: Time.parse('2025-06-20 10:00:00 UTC') },
      { state: 'COMMENTED', submitted_at: Time.parse('2025-06-25 10:00:00 UTC') }
    ]
    assert_equal(Time.parse('2025-06-25 10:00:00 UTC'), Jp.approval(reviews, nil)[:submitted_at])
  end

  def test_answers_nil_for_no_reviews
    assert_nil(Jp.approval([], nil))
  end

  def test_ignores_a_review_written_by_the_pull_author
    author = { id: 1, type: 'User' }
    reviews = [{ state: 'COMMENTED', user: author, submitted_at: Time.parse('2025-06-20 10:00:00 UTC') }]
    assert_nil(Jp.approval(reviews, Time.parse('2025-06-27 19:00:05 UTC'), author[:id]))
  end

  def test_ignores_a_review_written_by_a_bot
    bot = { id: 9, type: 'Bot', login: 'copilot' }
    reviews = [{ state: 'APPROVED', user: bot, submitted_at: Time.parse('2025-06-21 10:00:00 UTC') }]
    assert_nil(Jp.approval(reviews, Time.parse('2025-06-27 19:00:05 UTC'), 1))
  end

  def test_takes_a_human_approval_and_ignores_the_author_and_bots
    author = { id: 1, type: 'User' }
    bot = { id: 9, type: 'Bot', login: 'copilot' }
    human = { state: 'APPROVED', user: { id: 2, type: 'User' }, submitted_at: Time.parse('2025-06-22 10:00:00 UTC') }
    reviews = [
      { state: 'COMMENTED', user: author, submitted_at: Time.parse('2025-06-20 10:00:00 UTC') },
      { state: 'APPROVED', user: bot, submitted_at: Time.parse('2025-06-21 10:00:00 UTC') },
      human
    ]
    assert_equal(human, Jp.approval(reviews, Time.parse('2025-06-27 19:00:05 UTC'), author[:id]))
  end

  def test_keeps_a_human_comment_when_only_a_bot_approved
    human = { state: 'COMMENTED', user: { id: 2, type: 'User' }, submitted_at: Time.parse('2025-06-19 10:00:00 UTC') }
    bot = {
      state: 'APPROVED', user: { id: 9, type: 'Bot', login: 'copilot' },
      submitted_at: Time.parse('2025-06-21 10:00:00 UTC')
    }
    assert_equal(human, Jp.approval([human, bot], Time.parse('2025-06-27 19:00:05 UTC'), 1))
  end

  def test_ignores_pending_reviews_without_submitted_at
    submitted = {
      state: 'COMMENTED',
      user: { id: 2, type: 'User' },
      submitted_at: Time.parse('2025-06-22 10:00:00 UTC')
    }
    [nil, '', '   '].each do |missing|
      pending = { state: 'PENDING', user: { id: 3, type: 'User' }, submitted_at: missing }
      assert_nil(Jp.stamp(pending))
      assert_nil(Jp.approval([pending], Time.parse('2025-06-27 19:00:05 UTC')))
      assert_nil(Jp.approval([pending], nil))
      assert_equal(submitted, Jp.approval([pending, submitted], Time.parse('2025-06-27 19:00:05 UTC')))
      assert_equal(submitted, Jp.approval([pending, submitted], nil))
    end
  end

  def test_ignores_pending_approval_in_favor_of_submitted_comment
    submitted = {
      state: 'COMMENTED',
      user: { id: 2, type: 'User' },
      submitted_at: Time.parse('2025-06-22 10:00:00 UTC')
    }
    pending = { state: 'APPROVED', user: { id: 3, type: 'User' }, submitted_at: nil }
    assert_equal(submitted, Jp.approval([submitted, pending], Time.parse('2025-06-27 19:00:05 UTC')))
  end

  def test_accepts_an_approval_at_the_instant_of_a_textual_close
    prior = { user: { id: 17, type: 'User' }, state: 'APPROVED', submitted_at: Time.utc(2026, 9, 3, 23, 59, 59) }
    edge = { user: { id: 18, type: 'User' }, state: 'APPROVED', submitted_at: '2026-09-04T00:00:00Z' }
    later = { user: { id: 19, type: 'User' }, state: 'APPROVED', submitted_at: '2026-09-04T00:00:01Z' }
    between = prior.merge(user: { id: 20, type: 'User' }, submitted_at: '2026-09-03T23:59:59.500Z')
    reviews = [prior, between, edge, later]
    assert_equal(between, Jp.approval(reviews, '2026-09-03T23:59:59.700Z'))
    assert_equal(edge, Jp.approval(reviews, '2026-09-03T19:00:00-05:00'))
    assert_equal(edge, Jp.approval(reviews, '2026-09-04T00:00:00Z'))
    assert_equal(prior, Jp.approval(reviews, '2026-09-03T23:59:59Z'))
  end

  def test_a_request_after_a_textual_close_cannot_undo_a_reviewers_approval
    first = { user: { id: 17, type: 'User' }, state: 'APPROVED', submitted_at: '2026-09-03T20:00:00Z' }
    second = { user: { id: 18, type: 'User' }, state: 'APPROVED', submitted_at: Time.utc(2026, 9, 3, 21) }
    late = second.merge(state: 'CHANGES_REQUESTED', submitted_at: '2026-09-03T22:00:01Z')
    reviews = [first, second, late]
    assert_equal(second, Jp.approval(reviews, '2026-09-03T22:00:00Z'))
    assert_equal(first, Jp.approval(reviews, '2026-09-03T22:00:01Z'))
  end

  def test_limits_the_comment_fallback_to_the_textual_close
    comment = { user: { id: 23, type: 'User' }, state: 'COMMENTED', submitted_at: '2026-09-03T17:10:00Z' }
    request = { user: { id: 24, type: 'User' }, state: 'CHANGES_REQUESTED', submitted_at: '2026-09-03T17:15:00Z' }
    approval = request.merge(state: 'APPROVED', submitted_at: '2026-09-03T17:20:00Z')
    reviews = [approval, request, comment]
    assert_equal(comment, Jp.approval(reviews, '2026-09-03T17:12:00Z'))
    assert_equal(request, Jp.approval(reviews, '2026-09-03T17:15:00Z'))
    assert_equal(approval, Jp.approval(reviews, '2026-09-03T17:20:00Z'))
  end

  def test_stamp_parses_iso_string_and_time
    stamp = Time.parse('2025-06-22 10:00:00 UTC')
    assert_equal(stamp, Jp.stamp({ submitted_at: stamp }))
    assert_equal(stamp, Jp.stamp({ submitted_at: '2025-06-22T10:00:00Z' }))
  end

  def test_handles_nil_reviews_and_author_plus_pending_reviews
    assert_nil(Jp.approval(nil, Time.parse('2025-06-27 19:00:05 UTC')))
    authored = { state: 'APPROVED', user: { id: 1, type: 'User' }, submitted_at: Time.parse('2025-06-21 10:00:00 UTC') }
    pending = { state: 'PENDING', user: { id: 2, type: 'User' }, submitted_at: nil }
    later = { state: 'APPROVED', user: { id: 3, type: 'User' }, submitted_at: '2025-06-23T10:00:00Z' }
    assert_equal(later, Jp.approval([authored, pending, later], Time.parse('2025-06-27 19:00:05 UTC'), 1))
  end

  def test_falls_back_to_submitted_review_after_close_when_no_prior_exists
    pending = { state: 'PENDING', user: { id: 2, type: 'User' }, submitted_at: nil }
    after = { state: 'COMMENTED', user: { id: 3, type: 'User' }, submitted_at: '2025-06-28T10:00:00Z' }
    assert_equal(after, Jp.approval([pending, after], Time.parse('2025-06-27 19:00:05 UTC')))
  end

  def test_prefers_submitted_approval_over_newer_submitted_comment_with_pending
    pending = { state: 'PENDING', user: { id: 4, type: 'User' }, submitted_at: nil }
    approved = { state: 'APPROVED', user: { id: 2, type: 'User' }, submitted_at: Time.parse('2025-06-20 10:00:00 UTC') }
    commented = { state: 'COMMENTED', user: { id: 3, type: 'User' }, submitted_at: Time.utc(2025, 6, 22, 10) }
    assert_equal(approved, Jp.approval([pending, approved, commented], Time.parse('2025-06-27 19:00:05 UTC')))
  end
end
