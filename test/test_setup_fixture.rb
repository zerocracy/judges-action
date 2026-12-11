# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'open3'
require 'tmpdir'
require_relative 'test__helper'

class TestSetupFixture < Jp::Test
  def test_returns_an_initialized_factbase_name_in_both_calling_forms
    script = <<~'BASH'
      set -euo pipefail
      source "$1/makes/setup-test-env.sh"
      first=$(setup_test_env "$1")
      generated=unchanged
      setup_test_env "$1" dest
      test "$generated" = unchanged
      printf '%s\n' "$first" "$dest"
    BASH
    Dir.mktmpdir do |dir|
      stdout, stderr, status = Open3.capture3('bash', '-c', script, 'bash', File.expand_path('..', __dir__), chdir: dir)
      assert_predicate(status, :success?, stderr)
      names = stdout.lines.map(&:chomp)
      assert_equal(2, names.size)
      names.each do |name|
        assert_match(/\A[a-z]{16}\z/, name)
        fb = Factbase.new
        fb.import(File.binread(File.join(dir, "#{name}.fb")))
        assert_equal(1, fb.size)
      end
    end
  end

  def test_does_not_return_a_name_when_the_fixture_cannot_be_created
    script = <<~BASH
      set -euo pipefail
      source "$1/makes/setup-test-env.sh"
      bundle() { return 5; }
      dest=unchanged
      if setup_test_env "$1" dest; then exit 10; fi
      test "$dest" = unchanged
      if name=$(setup_test_env "$1"); then exit 11; fi
      test -z "$name"
    BASH
    stdout, stderr, status = Open3.capture3('bash', '-c', script, 'bash', File.expand_path('..', __dir__))
    assert_predicate(status, :success?, stderr)
    assert_empty(stdout)
  end
end
