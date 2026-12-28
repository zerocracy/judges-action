# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'fbe/tombstone'
require_relative 'jp'

def Jp.origin(json, repo, issue, required)
  return :unknown unless json.respond_to?(:to_hash) && json[required]
  return :unknown unless json[:number].is_a?(Integer) && json[:number].positive?
  return :transferred if json[:number] != issue
  url = json[:repository_url]
  return :original if url.nil?
  destination = url.to_s[%r{/repos/([^/\s]+/[^/\s]+)/?\z}i, 1]
  return :unknown unless destination
  destination.casecmp?(repo) ? :original : :transferred
end

def Jp.issue_was_lost(where, repository, issue)
  Fbe::Tombstone.new.bury!(where, repository, issue)
  stale =
    Fbe.fb.query(
      "(and
      (eq where '#{where}')
      (eq repository #{repository})
      (eq issue #{issue})
      (absent stale)
      (absent tombstone))"
    ).each { |f| f.stale = 'issue' }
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
