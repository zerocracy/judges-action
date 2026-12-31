# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'fbe/if_absent'
require 'fbe/overwrite'
require_relative 'jp'

class Jp::ClosureRetries
  def initialize
    @pending = {}
    Fbe.fb.query("(and (eq what 'iterate') (eq where 'github') (exists closure_retry))").each do |marker|
      @pending[marker.repository] = marker['closure_retry'].to_a
    end
    @original = @pending.dup
  end

  def iterate(&)
    Fbe.iterate(&)
  ensure
    @pending.each do |repo, issues|
      next if issues == @original.fetch(repo, [])
      Fbe.overwrite(marker(repo), 'closure_retry', issues)
    end
  end

  def filter
    return '(gt issue $before)' if @pending.empty?
    due = ['(gt issue $before)']
    @pending.each do |repo, issues|
      matches = issues.take(8)
      matches.map! { |issue| "(eq issue #{Integer(issue)})" }
      due << "(and (eq repository #{Integer(repo)}) (or #{matches.join(' ')}))"
    end
    "(or #{due.join(' ')})"
  end

  def remember(repository, issue, missing)
    known = @pending.fetch(repository, [])
    return unless missing || known.include?(issue)
    remaining = known - [issue]
    remaining << issue if missing
    @pending[repository] = remaining
  end

  private

  def marker(repository)
    Fbe.if_absent(always: true) do |f|
      f.what = 'iterate'
      f.where = 'github'
      f.repository = repository
    end
  end
end
