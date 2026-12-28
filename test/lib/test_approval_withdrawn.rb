# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../../lib/approval'
require_relative '../test__helper'

class TestApprovalWithdrawn < Minitest::Test
  def test_a_shared_ghost_id_does_not_prove_the_author_approved_their_own_pull
    earlier = review(4, 'APPROVED', 1)
    later = review(10_137, 'APPROVED', 2)
    assert_equal(later, Jp.approval([earlier, later], Time.utc(2026, 1, 3), 10_137))
    assert_equal(earlier, Jp.approval([earlier, review(7, 'APPROVED', 2)], Time.utc(2026, 1, 3), 7))
  end

  def test_a_changes_request_from_a_deleted_account_cannot_identify_the_reviewer_of_a_prior_approval
    [nil, 10_137].each do |id|
      approval = review(id, 'APPROVED', 1)
      objection = review(id, 'CHANGES_REQUESTED', 2)
      assert_equal(approval, Jp.approval([approval, objection]))
    end
  end

  def test_the_remaining_approval_wins_when_another_reviewer_changes_their_decision
    remaining = review(4, 'APPROVED', 1)
    withdrawn = review(7, 'APPROVED', 2)
    objection = review(7, 'CHANGES_REQUESTED', 3)
    comment = review(4, 'COMMENTED', 4)
    assert_equal(remaining, Jp.approval([remaining, withdrawn, objection, comment], Time.utc(2026, 1, 5)))
  end

  def test_a_reviewer_can_approve_again_after_requesting_changes
    old = review(7, 'APPROVED', 1)
    objection = review(7, 'CHANGES_REQUESTED', 2)
    final = review(7, 'APPROVED', 3)
    late = review(7, 'CHANGES_REQUESTED', 5)
    assert_equal(final, Jp.approval([old, objection, final, late], Time.utc(2026, 1, 4)))
  end

  def test_uses_the_last_review_when_every_approval_has_been_withdrawn
    old = review(7, 'APPROVED', 1)
    objection = review(7, 'CHANGES_REQUESTED', 2)
    assert_equal(objection, Jp.approval([old, objection], Time.utc(2026, 1, 3)))
  end

  def test_a_changes_request_can_withdraw_an_approval_in_the_same_second
    approval = review(7, 'APPROVED', 1)
    objection = review(7, 'CHANGES_REQUESTED', 1)
    assert_equal(objection, Jp.approval([approval, objection]))
    assert_equal(approval, Jp.approval([objection, approval]))
  end

  def test_equal_approval_timestamps_keep_the_order_of_the_submitted_reviews
    first = review(8, 'APPROVED', 2)
    last = review(7, 'APPROVED', 2)
    earlier = review(7, 'CHANGES_REQUESTED', 1)
    assert_equal(last, Jp.approval([earlier, first, last], Time.utc(2026, 1, 2)))
    assert_equal(first, Jp.approval([earlier, last, first], Time.utc(2026, 1, 2)))
  end

  private

  def review(user, state, day)
    { user: { id: user }, state:, submitted_at: Time.utc(2026, 1, day) }
  end
end
