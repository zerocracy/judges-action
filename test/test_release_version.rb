# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'open3'
require 'tmpdir'
require 'yaml'
require_relative 'test__helper'

class TestReleaseVersion < Jp::Test
  def test_stamping_the_release_keeps_the_pinned_base_image
    pin = 'FROM ruby:4.0@sha256:f30806f0d42bd9fb2fc45a3f3fe11963bc863adbb12a96605030f8667404e7a7'
    root = File.expand_path('..', __dir__)
    script = YAML.load_file(File.join(root, '.rultor.yml')).fetch('release').fetch('script')
    stamp = script.lines.grep(/^sed /).join
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'Dockerfile'), %(#{pin}\nLABEL "version"="0.0.0"\n))
      File.write(File.join(dir, 'entry.sh'), "VERSION=0.0.0\n")
      File.write(File.join(dir, 'action.yml'), "  image: 'docker://yegor256/judges-action:0.0.0'\n")
      output, status = Open3.capture2e({ 'tag' => '1.2.3' }, 'bash', '-e', '-c', stamp, chdir: dir)
      assert_predicate(status, :success?, output)
      assert_equal([pin, 'LABEL "version"="1.2.3"'], File.readlines(File.join(dir, 'Dockerfile'), chomp: true))
      assert_equal("VERSION=1.2.3\n", File.read(File.join(dir, 'entry.sh')))
      assert_equal("  image: 'docker://yegor256/judges-action:1.2.3'\n", File.read(File.join(dir, 'action.yml')))
    end
  end
end
