# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestUserClassificationCache < Jp::Test
  using SmartFactbase

  def test_looks_up_each_distinct_user_once
    classify
    assert_equal(1, @github.requests.count('GET /user/42'))
  end

  def test_classifies_every_fact_of_the_user
    assert_equal(5, classify.picks(who: 42, is_human: 1).size, 'every fact of the human must be classified')
  end

  def test_keeps_distinct_user_classifications
    assert_equal(1, classify.picks(who: 43, is_human: 0).size, 'the other user must keep its bot classification')
  end

  def test_caches_missing_user_responses_for_the_run
    classify(status: 404)
    assert_equal(1, @github.requests.count('GET /user/42'))
  end

  def test_marks_every_fact_of_the_missing_user_stale
    assert_equal(5, classify(status: 404).picks(who: 42, stale: 'who').size)
  end

  def test_caches_forbidden_user_responses_for_the_run
    classify(status: 403)
    assert_equal(1, @github.requests.count('GET /user/42'))
  end

  def test_retries_forbidden_users_on_the_next_run
    fb = classify(status: 403)
    classify(fb:)
    assert_equal(5, fb.picks(who: 42, is_human: 1).size, 'a later run must recover every inaccessible fact')
  end

  def test_does_not_look_up_repositories_for_log_messages
    classify
    refute_includes(@github.requests, 'GET /repositories/15')
  end

  private

  def classify(fb: seeded, status: 200)
    @github = Jp::FakeGithub.new(
      'GET /rate_limit' => { rate: { remaining: 1000, limit: 1000 } },
      'GET /user/42' => [status, { id: 42, login: 'alice', type: 'User' }],
      'GET /user/43' => { id: 43, login: 'robot', type: 'Bot' }
    )
    @github.run { load_it('is-human-or-robot', fb) }
    fb
  end

  def seeded
    fb = Factbase.new
    5.times do |index|
      fb.with(what: 'issue-was-opened', who: 42, repository: 15, issue: index + 1, where: 'github')
    end
    fb.with(what: 'issue-was-opened', who: 43, repository: 15, issue: 6, where: 'github')
    fb
  end
end
