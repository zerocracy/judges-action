# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestLabelWasAttachedLater < Jp::Test
  using SmartFactbase

  def test_sees_a_label_attached_after_the_first_scan
    fb = Factbase.new
    fb.with(_id: 1, what: 'issue-was-opened', repository: 42, issue: 44, where: 'github')
      .with(
        _id: 2, what: 'label-was-attached', repository: 42, issue: 44, where: 'github',
        label: 'question', who: 222_111
      )
    Jp::FakeGithub.new(
      'GET /rate_limit' => {
        resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000, limit: 1000 }
      },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/issues/44/timeline?per_page=100' => [
        {
          event: 'labeled', created_at: Time.parse('2025-05-01 10:00:00 UTC'),
          label: { name: 'question' }, actor: { id: 222_111, login: 'user1' }
        },
        {
          event: 'labeled', created_at: Time.parse('2025-05-02 10:00:00 UTC'),
          label: { name: 'bug' }, actor: { id: 222_111, login: 'user1' }
        }
      ],
      'GET /user/222111' => { login: 'user1', id: 222_111 }
    ).run do
      load_it('label-was-attached', fb)
    end
    assert(
      fb.one?(what: 'label-was-attached', repository: 42, issue: 44, where: 'github', label: 'bug'),
      'a label attached after the first scan must still be recorded'
    )
  end
end
