# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../fake_github'
require_relative '../test__helper'

class TestFixWrongClosures < Jp::Test
  using SmartFactbase

  class SilentLookup < Jp::FakeGithub
    private

    def answer(socket, method, path)
      return super unless @routes["#{method} #{path}"] == :timeout
      socket.read
    end
  end

  class LookupClient < Faraday::Adapter::NetHttp
    def call(env)
      env.request.read_timeout = 0.2 if env.url.path == '/repositories/42'
      super
    end
  end

  def run_lookup(routes, server: Jp::FakeGithub, &)
    routes['GET /rate_limit'] = {
      resources: { search: { remaining: 30, limit: 30 } }, rate: { remaining: 1000, limit: 1000 }
    }
    github = server.new(routes)
    github.run(&)
    assert_equal(routes.keys.to_set, github.requests.to_set)
  end
  private :run_lookup

  def test_converts_the_closure_of_a_merged_pull_into_a_merge
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/pulls/55' => {
        id: 50, number: 55, state: 'closed', merged: true,
        merged_at: Time.parse('2025-09-30 18:00:00 UTC'),
        head: { ref: '55', sha: 'aa123' }
      }
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 55, who: 44)
    run_lookup(routes) { load_it('fix-wrong-closures', fb) }
    assert(
      fb.one?(what: 'pull-was-merged', where: 'github', repository: 42, issue: 55, who: 44),
      'The closure of a merged pull is not converted into a merge'
    )
  end

  def test_takes_the_time_of_the_merge_from_the_pull
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/pulls/58' => {
        id: 53, number: 58, state: 'closed',
        merged_at: Time.parse('2025-10-01 07:15:00 UTC')
      }
    }
    fb = Factbase.new
    fb.with(
      _id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 58, when: Time.parse('2025-09-29T11:00Z')
    )
    run_lookup(routes) { load_it('fix-wrong-closures', fb) }
    assert(
      fb.one?(what: 'pull-was-merged', issue: 58, when: Time.parse('2025-10-01 07:15:00 UTC')),
      'The time of the merge is not the one of the pull'
    )
  end

  def test_keeps_the_hoc_of_a_converted_closure
    seed = Random.new_seed
    hoc = Random.new(seed).rand(1..100_000)
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/pulls/59' => {
        id: 54, number: 59, state: 'closed',
        merged_at: Time.parse('2025-10-02 09:30:00 UTC')
      }
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 59, who: 44, hoc:)
    run_lookup(routes) { load_it('fix-wrong-closures', fb) }
    assert(
      fb.one?(what: 'pull-was-merged', issue: 59, hoc:),
      "The hoc #{hoc} of the converted closure is lost, seed #{seed}"
    )
  end

  def test_forgets_the_closure_of_a_pull_whose_merge_is_known
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/pulls/60' => {
        id: 55, number: 60, state: 'closed',
        merged_at: Time.parse('2025-10-03 12:45:00 UTC')
      }
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-merged', where: 'github', repository: 42, issue: 60, who: 44)
    fb.with(_id: 2, what: 'pull-was-closed', where: 'github', repository: 42, issue: 60, who: 44)
    run_lookup(routes) { load_it('fix-wrong-closures', fb) }
    assert(
      fb.one?(what: 'pull-was-merged', where: 'github', repository: 42, issue: 60),
      'The closure of a pull with a known merge is turned into a second merge'
    )
  end

  def test_forgets_the_closure_of_a_reopened_pull
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/pulls/56' => {
        id: 51, number: 56, state: 'open', merged: false, merged_at: nil,
        head: { ref: '56', sha: 'bb456' }
      }
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 56, who: 44)
    run_lookup(routes) { load_it('fix-wrong-closures', fb) }
    assert(
      fb.none?(what: 'pull-was-closed', where: 'github', repository: 42, issue: 56),
      'The closure of a reopened pull cannot survive'
    )
  end

  def test_keeps_the_closure_of_a_pull_that_stays_closed
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/foo/foo/pulls/57' => {
        id: 52, number: 57, state: 'closed', merged: false, merged_at: nil,
        head: { ref: '57', sha: 'cc789' }
      }
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 57, who: 44)
    run_lookup(routes) { load_it('fix-wrong-closures', fb) }
    assert(
      fb.one?(what: 'pull-was-closed', where: 'github', repository: 42, issue: 57),
      'The closure of a pull that stays closed cannot be forgotten'
    )
  end

  def test_rescues_not_found_on_repo_name_lookup
    routes = {
      'GET /repos/foo/foo' => { id: 42, name: 'foo', full_name: 'foo/foo' },
      'GET /repositories/42' => [404, { message: 'Not Found' }]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', repository: 42, issue: 44, where: 'github')
    run_lookup(routes) { load_it('fix-wrong-closures', fb) }
    assert(
      fb.one?(what: 'pull-was-closed', repository: 42, issue: 44),
      'A vanished repository must not delete the closure and must not abort the judge'
    )
  end

  def test_keeps_the_closure_when_repo_name_lookup_fails_with_server_error
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repositories/42' => [500, { message: 'Server Error' }]
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 58, who: 44)
    run_lookup(routes) { load_it('fix-wrong-closures', fb) }
    assert(
      fb.one?(what: 'pull-was-closed', where: 'github', repository: 42, issue: 58),
      'The closure is lost after a server error on the repository lookup'
    )
  end

  def test_keeps_the_closure_when_repo_name_lookup_times_out
    rackenv = ENV.fetch('RACK_ENV', nil)
    ENV['RACK_ENV'] = 'test'
    routes = { 'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' }, 'GET /repositories/42' => :timeout }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 59, who: 44)
    loog = Loog::Buffer.new
    Faraday.stub(:default_adapter, LookupClient) do
      run_lookup(routes, server: SilentLookup) { load_it('fix-wrong-closures', fb, loog:) }
    end
    assert_match(/Transient error resolving repository #42 [^\n]*Faraday::TimeoutError/, loog.to_s)
    assert(
      fb.one?(what: 'pull-was-closed', where: 'github', repository: 42, issue: 59),
      'The closure is lost after a timeout on the repository lookup'
    )
  ensure
    rackenv.nil? ? ENV.delete('RACK_ENV') : ENV['RACK_ENV'] = rackenv
  end

  def test_checks_the_next_pull_after_server_error_on_repo_name_lookup
    routes = {
      'GET /repos/foo/foo' => { id: 42, full_name: 'foo/foo' },
      'GET /repos/bar/bar' => { id: 43, full_name: 'bar/bar' },
      'GET /repositories/42' => [502, { message: 'Bad Gateway' }],
      'GET /repositories/43' => { id: 43, full_name: 'bar/bar' },
      'GET /repos/bar/bar/pulls/61' => {
        id: 53, number: 61, state: 'open', merged: false, merged_at: nil,
        head: { ref: '61', sha: 'dd012' }
      }
    }
    fb = Factbase.new
    fb.with(_id: 1, what: 'pull-was-closed', where: 'github', repository: 42, issue: 60, who: 44)
    fb.with(_id: 2, what: 'pull-was-closed', where: 'github', repository: 43, issue: 61, who: 44)
    run_lookup(routes) do
      load_it('fix-wrong-closures', fb, Judges::Options.new({ 'repositories' => 'foo/foo,bar/bar' }))
    end
    assert(
      fb.none?(what: 'pull-was-closed', where: 'github', repository: 43, issue: 61),
      'The judge stops before the next repository after a server error'
    )
  end
end
