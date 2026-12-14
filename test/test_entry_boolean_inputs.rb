# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'open3'
require 'tmpdir'
require_relative 'test__helper'

class TestEntryBooleanInputs < Jp::Test
  COMMANDS = %w[pull eval download update upload push].freeze

  def test_true_spellings_skip_server_commands_and_enable_flags
    %w[True TRUE true].each do |value|
      args = launch(value)
      assert_equal(%w[update], args.intersection(COMMANDS), value)
      assert_includes(args, '--summary=off')
      assert_includes(args, '--no-expect-judges')
      assert_includes(args, '--fail-fast')
      assert_includes(args, '--verbose')
    end
  end

  def test_false_spellings_keep_normal_updates
    %w[False FALSE false].each do |value|
      args = launch(value)
      assert_equal(COMMANDS, args.intersection(COMMANDS))
      assert_includes(args, '--summary=add')
      refute_includes(args, '--fail-fast')
      refute_includes(args, '--verbose')
    end
  end

  private

  def launch(value)
    Dir.mktmpdir do |dir|
      fake = File.join(dir, 'judges')
      File.write(fake, <<~BASH)
        #!/usr/bin/env bash
        for arg in "$@"; do
          case "$arg" in
            --churn=*) echo '0i/0d/0a' > "${arg#--churn=}" ;;
            pull|eval|download|update|upload|push|--summary=*|--no-expect-judges|--fail-fast|--verbose)
              echo "$arg" >> args.txt ;;
          esac
        done
      BASH
      File.chmod(0o700, fake)
      File.write(File.join(dir, 'cache.sqlite'), '')
      env = {
        'JUDGES' => fake, 'SKIP_VERSION_CHECKING' => 'true', 'GITHUB_WORKSPACE' => dir,
        'GITHUB_REPOSITORY' => 'org/example', 'GITHUB_REPOSITORY_OWNER' => 'org', 'GITHUB_STEP_SUMMARY' => nil,
        'INPUT_DRY-RUN' => value, 'INPUT_FAIL-FAST' => value, 'INPUT_VERBOSE' => value,
        'INPUT_FACTBASE' => 'base.fb', 'INPUT_SQLITE-CACHE' => 'cache.sqlite', 'INPUT_TOKEN' => 'mock',
        'INPUT_OPTIONS' => '', 'INPUT_GITHUB-TOKEN' => 'fixture'
      }
      _, _, status = Open3.capture3(env, 'bash', File.expand_path('../entry.sh', __dir__), dir)
      assert_predicate(status, :success?, value)
      File.readlines(File.join(dir, 'args.txt'), chomp: true)
    end
  end
end
