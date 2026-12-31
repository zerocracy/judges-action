# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'fbe/tombstone'
require_relative 'jp'
require_relative 'today'

def Jp.lookup(repo, repository, issue, required)
  Fbe.octo.with_disable_auto_paginate do |client|
    json = client.issue(repo, issue)
    response = client.last_response if json.is_a?(Sawyer::Resource)
    next [json, Jp.redirect(response, repository, issue)] if response&.status == 301
    [json, Jp.origin(json, repo, issue, required)]
  end
end

def Jp.redirect(response, repository, issue)
  path = response.headers['location'].to_s
  path = path.delete_prefix(Octokit.api_endpoint.delete_suffix('/'))
  match = path.match(%r{\A/repositories/([1-9]\d*)/issues/([1-9]\d*)/?\z})
  return :unknown unless match
  match.captures == [repository.to_s, issue.to_s] ? :unknown : :transferred
end

def Jp.origin(json, repo, issue, required)
  return :unknown unless json.respond_to?(:to_hash) && json[required]
  return :unknown unless json[:number].is_a?(Integer) && json[:number].positive?
  url = json[:repository_url]
  url = "https://api.github.com/repos/#{json.dig(:repo, :full_name)}" if url.nil? && json[:repo].is_a?(Hash)
  if url.nil?
    url = json[:url].to_s
    return :unknown unless url.end_with?("/issues/#{json[:number]}")
    url = url.delete_suffix("/issues/#{json[:number]}")
  end
  destination = url.to_s[%r{\Ahttps://api\.github\.com/repos/([^/\s]+/[^/\s]+)/?\z}i, 1]
  return :unknown unless destination
  destination.casecmp?(repo) && json[:number] == issue ? :original : :transferred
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
    f.when = Jp.today
    $loog.info("The issue #{issue} was marked as lost")
  end
end
