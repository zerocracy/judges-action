# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'open3'
require 'tmpdir'
require_relative 'test__helper'

class TestEntrySummary < Jp::Test
  def test_summary_reports_churn_and_keeps_the_custom_vitals_link_in_its_cell
    Dir.mktmpdir do |dir|
      fake = File.join(dir, 'judges')
      File.write(fake, <<~'BASH')
        #!/usr/bin/env bash
        for arg in "$@"; do
          case "$arg" in
            --churn=*) echo '3i/1d/7a' > "${arg#--churn=}" ;;
          esac
        done
        printf '%s\n' "$@" >> arguments.txt
      BASH
      File.chmod(0o700, fake)
      summary = File.join(dir, 'summary.md')
      url = 'https://reports.example.org/build)/vitals?group=a|b#daily'
      env = {
        'JUDGES' => fake, 'SKIP_VERSION_CHECKING' => 'true', 'GITHUB_WORKSPACE' => dir,
        'GITHUB_RUN_ID' => '111', 'GITHUB_SERVER_URL' => 'https://github.com',
        'GITHUB_REPOSITORY' => 'org/example', 'GITHUB_REPOSITORY_OWNER' => 'org',
        'GITHUB_STEP_SUMMARY' => summary, 'INPUT_DRY-RUN' => 'false', 'INPUT_FACTBASE' => 'base.fb',
        'INPUT_TOKEN' => 'mock', 'INPUT_OPTIONS' => "github_token=fixture\nvitals_url=#{url}",
        'INPUT_GITHUB-TOKEN' => nil, 'INPUT_SQLITE-CACHE' => nil
      }
      _, err, status = Open3.capture3(env, 'bash', File.expand_path('../entry.sh', __dir__), dir)
      assert_predicate(status, :success?, err)
      args = File.readlines(File.join(dir, 'arguments.txt'), chomp: true)
      assert_includes(args, "--option=vitals_url=#{url}")
      assert_includes(args, "--meta=vitals_url:#{url}")
      lines = File.readlines(summary, chomp: true)
      assert_includes(lines, '| Churn | 3i/1d/7a |')
      assert_includes(lines, "| Vitals | [View](<#{url.sub('|', '%7C')}>) |")
    end
  end

  def test_deletes_the_summary_after_the_factbase_is_pulled
    body = File.read(File.join(File.expand_path('..', __dir__), 'entry.sh'))
    deletion = body.index("judges-summary')\\\").delete!")
    refute_nil(deletion, 'entry.sh must delete the summary facts somewhere')
    pull = body.index(/^\s*\$\{JUDGES\} "\$\{gopts\[@\]\}" pull/)
    refute_nil(pull, 'entry.sh must pull the factbase somewhere')
    assert_operator(
      deletion, :>, pull,
      'the summary is deleted before the pull overwrites the same file, so the deletion is lost'
    )
  end
end
