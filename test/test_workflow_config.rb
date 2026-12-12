# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'open3'
require 'tmpdir'
require 'yaml'
require_relative 'test__helper'

class TestWorkflowConfig < Jp::Test
  def test_valid_yaml
    YAML.load_file(File.expand_path('../.github/workflows/zerocracy.yml', __dir__))
  end

  def test_no_stale_baza
    text = File.read(File.expand_path('../.github/workflows/zerocracy.yml', __dir__))
    repos = text[/repositories: (\S+)/, 1]
    refute_nil(repos)
    refute_includes(repos.split(','), 'zerocracy/baza')
  end

  def test_dont_cancel_running_cycle
    refute(
      YAML.load_file(File.expand_path('../.github/workflows/zerocracy.yml', __dir__))
        .dig('concurrency', 'cancel-in-progress'),
      'a new scheduled tick is allowed to cancel the cycle that is still running between update and push'
    )
  end

  def test_keeps_cycles_in_one_concurrency_group
    refute_nil(
      YAML.load_file(File.expand_path('../.github/workflows/zerocracy.yml', __dir__))
        .dig('concurrency', 'group'),
      'the cycles have no concurrency group, so two of them may update and push the same factbase at once'
    )
  end

  def test_prints_evaluated_timestamp_in_summary
    steps = YAML.load_file(
      File.expand_path('../.github/workflows/zerocracy.yml', __dir__)
    )['jobs']['zerocracy']['steps']
    script = steps.find { |s| s['name'] == 'Job Summary' }['run'].gsub(/\$\{\{[^}]*\}\}/, 'x')
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'step.md')
      env = { 'GITHUB_STEP_SUMMARY' => file, 'LC_ALL' => 'C' }
      Open3.capture3(env, 'timeout', '10', 'bash', '-c', script, chdir: dir)
      assert_match(
        /^\| Timestamp \| .*\d{2}:\d{2}:\d{2}.* \|$/, File.read(file), 'timestamp row is not the evaluated date'
      )
    end
  end

  def test_reusable_yaml_check_works_without_a_configuration_file_in_the_caller
    workflow = YAML.load_file(File.expand_path('../.github/workflows/yamllint.yml', __dir__))
    assert_includes(workflow.fetch('on'), 'workflow_call')
    steps = workflow.fetch('jobs').fetch('yamllint').fetch('steps')
    lint = steps.find { |step| step.fetch('uses', '').start_with?('ibiqlik/action-yamllint@') }
    refute_nil(lint)
    assert_nil(lint.dig('with', 'config_file'))
  end
end
