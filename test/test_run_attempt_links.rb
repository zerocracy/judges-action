# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'open3'
require 'tmpdir'
require 'yaml'
require_relative 'test__helper'

class TestRunAttemptLinks < Jp::Test
  def test_push_metadata_identifies_the_attempt_while_the_owner_stays_the_same
    owner = 'https://github.com/org/example/actions/runs/111'
    { '1' => "#{owner}/attempts/1", '2' => "#{owner}/attempts/2", nil => owner }.each do |attempt, url|
      Dir.mktmpdir do |dir|
        fake = File.join(dir, 'judges')
        File.write(fake, <<~'BASH')
          #!/usr/bin/env bash
          for arg in "$@"; do
            case "$arg" in
              --churn=*) echo '3i/1d/7a' > "${arg#--churn=}" ;;
            esac
          done
          if [[ " $* " == *" push "* ]]; then printf '%s\n' "$@" > push.txt; fi
        BASH
        File.chmod(0o700, fake)
        env = {
          'JUDGES' => fake, 'SKIP_VERSION_CHECKING' => 'true', 'GITHUB_WORKSPACE' => dir,
          'GITHUB_RUN_ID' => '111', 'GITHUB_RUN_ATTEMPT' => attempt, 'GITHUB_SERVER_URL' => 'https://github.com',
          'GITHUB_REPOSITORY' => 'org/example', 'GITHUB_REPOSITORY_OWNER' => 'org', 'GITHUB_STEP_SUMMARY' => nil,
          'INPUT_DRY-RUN' => 'false', 'INPUT_FACTBASE' => 'base.fb', 'INPUT_TOKEN' => 'mock',
          'INPUT_OPTIONS' => 'github_token=fixture', 'INPUT_GITHUB-TOKEN' => nil, 'INPUT_SQLITE-CACHE' => nil
        }
        _, err, status = Open3.capture3(env, 'bash', File.expand_path('../entry.sh', __dir__), dir)
        assert_predicate(status, :success?, err)
        args = File.readlines(File.join(dir, 'push.txt'), chomp: true)
        assert_includes(args, "--owner=#{owner}")
        assert_includes(args, "--meta=workflow_url:#{url}")
        assert_includes(args, '--meta=churn:3i/1d/7a')
      end
    end
  end

  def test_the_summary_and_failure_message_link_to_the_reported_attempt
    workflow = YAML.load_file(File.expand_path('../.github/workflows/zerocracy.yml', __dir__))
    steps = workflow.fetch('jobs').fetch('zerocracy').fetch('steps')
    %w[Summary failure].each do |name|
      script = steps.find { |step| step['name']&.end_with?(name) }.fetch('run')
      assert_includes(script, 'actions/runs/${{ github.run_id }}/attempts/${{ github.run_attempt }})')
    end
  end
end
