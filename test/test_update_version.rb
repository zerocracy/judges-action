# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'open3'
require 'tmpdir'
require 'yaml'
require_relative 'test__helper'

class TestUpdateVersion < Jp::Test
  def test_keeps_double_asterisks_around_reference
    assert_equal(
      "Pin **zerocracy/judges-action@0.18.0** in workflows.\n",
      updated("Pin **zerocracy/judges-action@v1** in workflows.\n")
    )
  end

  def test_keeps_single_asterisks_around_reference
    assert_equal(
      "Pin *zerocracy/judges-action@0.18.0* in workflows.\n",
      updated("Pin *zerocracy/judges-action@v1* in workflows.\n")
    )
  end

  def test_keeps_punctuation_after_emphasis
    assert_equal(
      "Pin **zerocracy/judges-action@0.18.0**, or *zerocracy/judges-action@0.18.0*.\n",
      updated("Pin **zerocracy/judges-action@v1**, or *zerocracy/judges-action@v1*.\n")
    )
  end

  def test_keeps_underscores_around_reference
    assert_equal(
      "Pin __zerocracy/judges-action@0.18.0__ or _zerocracy/judges-action@0.18.0_.\n",
      updated("Pin __zerocracy/judges-action@v1__ or _zerocracy/judges-action@v1_.\n")
    )
  end

  def test_keeps_underscores_around_emphasized_phrase
    assert_equal(
      "_Pin zerocracy/judges-action@0.18.0_ or __pin zerocracy/judges-action@0.18.0__.\n",
      updated("_Pin zerocracy/judges-action@v1_ or __pin zerocracy/judges-action@v1__.\n")
    )
  end

  def test_keeps_period_inside_underscore_emphasis
    assert_equal(
      "_Use zerocracy/judges-action@0.18.0._ Or __zerocracy/judges-action@0.18.0.__\n",
      updated("_Use zerocracy/judges-action@v1._ Or __zerocracy/judges-action@v1.__\n")
    )
  end

  def test_keeps_tildes_around_reference
    assert_equal(
      "~~zerocracy/judges-action@0.18.0~~ is gone.\n",
      updated("~~zerocracy/judges-action@v1~~ is gone.\n")
    )
  end

  def test_keeps_escaped_asterisks_around_reference
    assert_equal(
      "\\*zerocracy/judges-action@0.18.0\\* stays literal.\n",
      updated("\\*zerocracy/judges-action@v1\\* stays literal.\n")
    )
  end

  def test_keeps_terminal_punctuation_in_prose
    assert_equal(
      "Pin zerocracy/judges-action@0.18.0.\n",
      updated("Pin zerocracy/judges-action@v1.\n")
    )
  end

  def test_keeps_comment_after_yaml_pin
    assert_equal(
      "      - uses: zerocracy/judges-action@0.18.0 # pinned\n",
      updated("      - uses: zerocracy/judges-action@0.17.21 # pinned\n")
    )
  end

  def test_leaves_another_owner_alone
    text = "      - uses: another-owner/judges-action@v1 # leave this fork alone\n"
    assert_equal(text, updated(text))
  end

  def test_keeps_closing_backtick_of_code_span
    assert_equal(
      "Use `zerocracy/judges-action@0.18.0` in a step.\n",
      updated("Use `zerocracy/judges-action@v1` in a step.\n")
    )
  end

  def test_replaces_slash_separated_ref_in_prose
    assert_equal(
      "Try zerocracy/judges-action@0.18.0 first.\n",
      updated("Try zerocracy/judges-action@release/1.2.x first.\n")
    )
  end

  private

  def updated(readme)
    step = YAML.load_file(
      File.expand_path('../.github/actions/update-version/action.yml', __dir__)
    )['runs']['steps'].first
    script = step['with']['script'].gsub('${{ inputs.owner }}', 'zerocracy').gsub('${{ inputs.repo }}', 'judges-action')
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'README.md'), readme)
      File.write(
        File.join(dir, 'step.cjs'),
        [
          "const github = { rest: { repos: { getLatestRelease: async () => ({ data: { tag_name: '0.18.0' } }) } } };",
          'const core = { info: () => {}, setFailed: (msg) => { throw new Error(msg); } };',
          "(async () => {\n#{script}\n})().catch((e) => { console.error(e); process.exit(1); });"
        ].join("\n")
      )
      _, stderr, status = Open3.capture3('node', 'step.cjs', chdir: dir)
      assert_predicate(status, :success?, stderr)
      File.read(File.join(dir, 'README.md'))
    end
  end
end
