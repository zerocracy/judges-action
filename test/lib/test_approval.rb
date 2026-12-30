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

  def test_answers_nil_when_every_review_came_after_the_closure
    reviews = [
      { state: 'APPROVED', submitted_at: Time.parse('2025-07-01 10:00:00 UTC') },
      { state: 'COMMENTED', submitted_at: Time.parse('2025-07-02 10:00:00 UTC') }
    ]
    assert_nil(Jp.approval(reviews, Time.parse('2025-06-27 19:00:05 UTC')))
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
