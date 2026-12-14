# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../fake_github'
require_relative '../test__helper'

require_relative '../../judges/quality-of-service/some_pull_hoc_size'

class TestSomePullHocSize < Jp::Test
  def test_records_zero_when_the_pull_has_no_changed_files
    result = sizes({ number: 10, additions: 5, deletions: 3 })
    assert_equal([8], result[:some_pull_hoc_size])
    assert_equal([0], result[:some_pull_files_size])
  end

  def test_retries_the_whole_sample_if_a_pull_reports_neither_side_of_the_diff
    first = { number: 10, additions: 5, deletions: 3, changed_files: 2 }
    last = { number: 11, changed_files: 1 }
    assert_empty(sizes(first, last))
    assert_empty(sizes(first, last.merge(additions: nil, deletions: nil)))
    assert_equal(
      { some_pull_hoc_size: [8, 0], some_pull_files_size: [2, 1] },
      sizes(first, last.merge(additions: 0, deletions: 0))
    )
  end

  private

  def sizes(*pulls)
    fact = Factbase.new.insert
    fact.since = Time.parse('2025-01-01 00:00:00 UTC')
    fact.when = Time.parse('2025-02-01 00:00:00 UTC')
    $global = {}
    $loog = Loog::NULL
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' })
    found = { items: pulls.map { |p| { number: p[:number] } } }
    paths = {
      'GET /rate_limit' => { resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000 } },
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' }
    }
    pulls.each { |p| paths["GET /repos/foo/foo/pulls/#{p[:number]}"] = p }
    Jp::FakeGithub.new(paths).run { Jp.stub(:qosearch, found) { some_pull_hoc_size(fact) } }
  end
end
