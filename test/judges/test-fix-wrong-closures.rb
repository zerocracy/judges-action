# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/overwrite'
require_relative '../test__helper'

class TestFixWrongClosures < Jp::Test
  using SmartFactbase

  def test_repeated_live_closures_produce_one_merge_with_the_final_closure_data
    rate_limit_up
    repo = { id: 42, full_name: 'foo/foo' }
    stub_github('https://api.github.com/repos/foo/foo', body: repo)
    stub_github('https://api.github.com/repositories/42', body: repo)
    merged = Time.utc(2025, 10, 5, 9)
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/55',
      body: { number: 55, state: 'closed', merged_at: merged, merged_by: { id: 22 } }
    )
    fb = Factbase.new
    pull = { what: 'pull-was-closed', where: 'github', repository: 42, issue: 55 }
    fb.with(**pull, _id: 1, who: 22, when: merged, hoc: 19, branch: 'work')
    fb.with(**pull, _id: 2, who: 11, when: merged - 86_400, hoc: 7, branch: 'work')
    other = { what: 'pull-was-closed', where: 'gitlab', repository: 42, issue: 55 }
    fb.with(**other, _id: 2, who: 33)
    fb.with(**pull, _id: 3, who: 44, when: merged, done: 'yes')
    load_it('fix-wrong-closures', fb)
    results = fb.picks(what: 'pull-was-merged', where: 'github', repository: 42, issue: 55)
    assert_equal(1, results.size, 'the pull was merged only once')
    assert_equal([1, 22, merged, 19, 'work'], results.first.then { |f| [f._id, f.who, f.when, f.hoc, f.branch] })
    remaining = fb.picks(**pull)
    assert_equal([11], remaining.map(&:who), 'only the closure with a shared ID needs to remain in history')
    assert_equal(['closure'], remaining.first['stale'])
    assert(fb.one?(**other), 'a closure from another tracker must survive')
  end

  def test_keeps_all_closures_when_the_final_fact_cannot_be_uniquely_identified
    rate_limit_up
    repo = { id: 42, full_name: 'foo/foo' }
    stub_github('https://api.github.com/repos/foo/foo', body: repo)
    stub_github('https://api.github.com/repositories/42', body: repo)
    merged = Time.utc(2025, 10, 5, 9)
    stub_github('https://api.github.com/repos/foo/foo/pulls/55', body: { number: 55, merged_at: merged })
    fb = Factbase.new
    pull = { what: 'pull-was-closed', where: 'github', repository: 42, issue: 55 }
    fb.with(**pull, _id: 1, who: 22, when: merged)
    fb.with(**pull, _id: 2, who: 11, when: merged - 86_400)
    fb.with(**pull, where: 'gitlab', _id: 1, who: 33)
    load_it('fix-wrong-closures', fb)
    assert_equal([11, 22], fb.picks(**pull).map(&:who).sort!)
    assert_equal([33], fb.picks(**pull, where: 'gitlab').map(&:who))
    assert(fb.none?(what: 'pull-was-merged'), 'a conflicting identifier must not create a merge')
  end

  def test_leaves_the_closures_pending_if_conversion_fails
    rate_limit_up
    repo = { id: 42, full_name: 'foo/foo' }
    stub_github('https://api.github.com/repos/foo/foo', body: repo)
    stub_github('https://api.github.com/repositories/42', body: repo)
    merged = Time.utc(2025, 10, 5, 9)
    stub_github('https://api.github.com/repos/foo/foo/pulls/55', body: { number: 55, merged_at: merged })
    fb = Factbase.new
    pull = { what: 'pull-was-closed', where: 'github', repository: 42, issue: 55 }
    fb.with(**pull, _id: 1, who: 22, when: merged)
    fb.with(**pull, _id: 2, who: 11, when: merged - 86_400)
    Fbe.stub(:overwrite, ->(*) { raise(RuntimeError, 'conversion failed') }) do
      assert_raises(Fbe::Error) { load_it('fix-wrong-closures', fb) }
    end
    assert_equal(2, fb.picks(**pull).size)
    assert(fb.none?(stale: 'closure'))
    assert(fb.none?(what: 'pull-was-merged'))
  end

  def test_converts_the_closure_of_a_merged_pull_into_a_merge
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/55',
      body: {
        id: 50, number: 55, state: 'closed', merged: true,
        merged_at: Time.parse('2025-09-30 18:00:00 UTC'),
        head: { ref: '55', sha: 'aa123' }
      }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 55, who: 44)
    load_it('fix-wrong-closures', fb)
    assert(
      fb.one?(what: 'pull-was-merged', where: 'github', repository: 42, issue: 55, who: 44),
      'The closure of a merged pull is not converted into a merge'
    )
  end

  def test_takes_the_time_of_the_merge_from_the_pull
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/58',
      body: { id: 53, number: 58, state: 'closed', merged_at: Time.parse('2025-10-01 07:15:00 UTC') }
    )
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 58, when: Time.parse('2025-09-29T11:00Z')
    )
    load_it('fix-wrong-closures', fb)
    assert(
      fb.one?(what: 'pull-was-merged', issue: 58, when: Time.parse('2025-10-01 07:15:00 UTC')),
      'The time of the merge is not the one of the pull'
    )
  end

  def test_keeps_the_hoc_of_a_converted_closure
    seed = Random.new_seed
    hoc = Random.new(seed).rand(1..100_000)
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/59',
      body: { id: 54, number: 59, state: 'closed', merged_at: Time.parse('2025-10-02 09:30:00 UTC') }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 59, who: 44, hoc:)
    load_it('fix-wrong-closures', fb)
    assert(
      fb.one?(what: 'pull-was-merged', issue: 59, hoc:),
      "The hoc #{hoc} of the converted closure is lost, seed #{seed}"
    )
  end

  def test_forgets_the_closure_of_a_pull_whose_merge_is_known
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/60',
      body: { id: 55, number: 60, state: 'closed', merged_at: Time.parse('2025-10-03 12:45:00 UTC') }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-merged', where: 'github', repository: 42, issue: 60, who: 44)
    fb.with(_id: 2, what: 'pull-was-closed', where: 'github', repository: 42, issue: 60, who: 44)
    load_it('fix-wrong-closures', fb)
    assert(
      fb.one?(what: 'pull-was-merged', where: 'github', repository: 42, issue: 60),
      'The closure of a pull with a known merge is turned into a second merge'
    )
  end

  def test_forgets_the_closure_of_a_reopened_pull
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/56',
      body: {
        id: 51, number: 56, state: 'open', merged: false, merged_at: nil,
        head: { ref: '56', sha: 'bb456' }
      }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 56, who: 44)
    load_it('fix-wrong-closures', fb)
    assert(
      fb.none?(what: 'pull-was-closed', where: 'github', repository: 42, issue: 56),
      'The closure of a reopened pull cannot survive'
    )
  end

  def test_keeps_the_closure_of_a_pull_that_stays_closed
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/57',
      body: {
        id: 52, number: 57, state: 'closed', merged: false, merged_at: nil,
        head: { ref: '57', sha: 'cc789' }
      }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 57, who: 44)
    load_it('fix-wrong-closures', fb)
    assert(
      fb.one?(what: 'pull-was-closed', where: 'github', repository: 42, issue: 57),
      'The closure of a pull that stays closed cannot be forgotten'
    )
  end

  def test_rescues_not_found_on_repo_name_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, name: 'foo', full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', status: 404, body: { message: 'Not Found' })
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 44, where: 'github')
    load_it('fix-wrong-closures', fb)
    assert(
      fb.one?(what: 'pull-was-closed', repository: 42, issue: 44),
      'A vanished repository must not delete the closure and must not abort the judge'
    )
  end

  def test_skips_a_pull_whose_lookup_times_out
    rackenv = ENV.fetch('RACK_ENV', nil)
    ENV['RACK_ENV'] = 'test'
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_request(:get, 'https://api.github.com/repos/foo/foo/pulls/58').to_raise(Net::ReadTimeout)
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/59',
      body: { id: 53, number: 59, state: 'closed', merged: true, merged_at: Time.parse('2025-10-01 09:00:00 UTC') }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 58, who: 44)
    fb.with(_id: 2, what: 'pull-was-closed', where: 'github', repository: 42, issue: 59, who: 44)
    load_it('fix-wrong-closures', fb)
    assert(
      fb.none?(what: 'pull-was-closed', where: 'github', repository: 42, issue: 59),
      'A read timeout on one pull cannot stop the judge before the next merged pull'
    )
  ensure
    rackenv.nil? ? ENV.delete('RACK_ENV') : ENV['RACK_ENV'] = rackenv
  end

  def test_skips_a_pull_whose_connection_resets
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_request(:get, 'https://api.github.com/repos/foo/foo/pulls/60').to_raise(Errno::ECONNRESET)
    stub_github(
      'https://api.github.com/repos/foo/foo/pulls/61',
      body: { id: 54, number: 61, state: 'open', merged: false, merged_at: nil }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 60, who: 44)
    fb.with(_id: 2, what: 'pull-was-closed', where: 'github', repository: 42, issue: 61, who: 44)
    load_it('fix-wrong-closures', fb)
    assert(
      fb.none?(what: 'pull-was-closed', where: 'github', repository: 42, issue: 61),
      'A connection reset on one pull cannot stop the judge before the next reopened pull'
    )
  end

  def test_keeps_the_closure_of_a_pull_whose_host_is_unresolvable
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', body: { id: 42, full_name: 'foo/foo' })
    stub_request(:get, 'https://api.github.com/repos/foo/foo/pulls/62').to_raise(SocketError)
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 62, who: 44)
    load_it('fix-wrong-closures', fb)
    assert(
      fb.one?(what: 'pull-was-closed', where: 'github', repository: 42, issue: 62),
      'An unresolvable host cannot delete the closure of a pull it failed to fetch'
    )
  end

  def test_keeps_the_closure_when_repo_name_lookup_fails_with_server_error
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repositories/42', status: 500, body: { message: 'Server Error' })
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 58, who: 44)
    load_it('fix-wrong-closures', fb)
    assert(
      fb.one?(what: 'pull-was-closed', where: 'github', repository: 42, issue: 58),
      'The closure is lost after a server error on the repository lookup'
    )
  end

  def test_keeps_the_closure_when_repo_name_lookup_times_out
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_request(:get, 'https://api.github.com/repositories/42').to_timeout
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 59, who: 44)
    load_it('fix-wrong-closures', fb)
    assert(
      fb.one?(what: 'pull-was-closed', where: 'github', repository: 42, issue: 59),
      'The closure is lost after a timeout on the repository lookup'
    )
  end

  def test_checks_the_next_pull_after_server_error_on_repo_name_lookup
    WebMock.disable_net_connect!
    rate_limit_up
    stub_github('https://api.github.com/repos/foo/foo', body: { id: 42, full_name: 'foo/foo' })
    stub_github('https://api.github.com/repos/bar/bar', body: { id: 43, full_name: 'bar/bar' })
    stub_github('https://api.github.com/repositories/42', status: 502, body: { message: 'Bad Gateway' })
    stub_github('https://api.github.com/repositories/43', body: { id: 43, full_name: 'bar/bar' })
    stub_github(
      'https://api.github.com/repos/bar/bar/pulls/61',
      body: {
        id: 53, number: 61, state: 'open', merged: false, merged_at: nil,
        head: { ref: '61', sha: 'dd012' }
      }
    )
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 60, who: 44)
    fb.with(_id: 2, what: 'pull-was-closed', where: 'github', repository: 43, issue: 61, who: 44)
    load_it('fix-wrong-closures', fb, Judges::Options.new({ 'repositories' => 'foo/foo,bar/bar' }))
    assert(
      fb.none?(what: 'pull-was-closed', where: 'github', repository: 43, issue: 61),
      'The judge stops before the next repository after a server error'
    )
  end
end
