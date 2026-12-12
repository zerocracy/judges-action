# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestSameSecondAssignment < Jp::Test
  using SmartFactbase

  def test_unassigns_the_first_assignment_when_both_events_have_the_same_timestamp
    assert_equal(stamp, unassignment([['unassigned', 0], ['assigned', 0]]))
  end

  def test_a_previous_assignment_ends_before_its_same_second_replacement
    assert_nil(unassignment([['assigned', -60], ['unassigned', 0], ['assigned', 0]]))
  end

  def test_uses_the_later_unassignment_of_the_replacement
    events = [['unassigned', 60], ['assigned', -60], ['assigned', 0], ['unassigned', 0]]
    assert_equal(stamp + 60, unassignment(events))
  end

  def test_uses_only_the_assignees_own_history
    events = [['assigned', -90], ['unassigned', -60], ['assigned', -30, 422], ['unassigned', 0], ['assigned', 0]]
    assert_equal(stamp, unassignment(events))
  end

  def test_ignores_a_tied_removal_without_the_matching_assignment_event
    assert_nil(unassignment([['unassigned', 0], ['assigned', 0, 422]]))
  end

  private

  def stamp
    Time.utc(2025, 10, 2, 12)
  end

  def unassignment(events)
    path = 'GET /repos/foo/foo/issues/44/events?per_page=100'
    server = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000 }, resources: { search: { remaining: 30, limit: 30 } } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /user/421' => { id: 421, login: 'user1' },
      path => events.each_with_index.map do |(event, offset, who), index|
        { id: 400 + index, event:, assignee: { id: who || 421 }, created_at: (stamp + offset).iso8601 }
      end
    )
    fb = Factbase.new
    fb.with(what: 'issue-was-assigned', where: 'github', repository: 42, issue: 44, who: 421, when: stamp)
    server.run { load_it('issue-was-unassigned', fb, loog: Loog::NULL) }
    assert_includes(server.requests, path)
    fb.pick(issue: 44)['unassigned']&.first
  end
end
