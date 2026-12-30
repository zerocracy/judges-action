# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'fbe/tombstone'
require_relative 'jp'

def Jp.issue_was_lost(where, repository, issue)
  Fbe::Tombstone.new.bury!(where, repository, issue)
  stale = 0
  Fbe.fb.query(
    "(and
      (eq where '#{where}')
      (eq repository #{repository})
      (eq issue #{issue})
      (not (eq stale 'issue'))
      (absent tombstone))"
  ).each do |fact|
    stale += 1 unless fact['stale']
    fact.stale = 'issue'
  end
  if stale.positive?
    $loog.info("The issue #{issue} was marked as lost, #{stale} facts marked as stale")
    return
  end
  Fbe.fb.txn do |fbt|
    f =
      Fbe.if_absent(fb: fbt) do |n|
        n.issue = issue
        n.what = 'issue-was-lost'
        n.repository = repository
        n.where = where
      end
    if f.nil?
      $loog.warn("The issue ##{issue} was already lost")
      next
    end
    f.stale = 'issue'
    f.when = Time.now
    $loog.info("The issue #{issue} was marked as lost")
  end
end
