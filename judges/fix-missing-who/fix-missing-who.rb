# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'faraday'
require 'fbe/consider'
require 'fbe/issue'
require 'fbe/octo'
require 'fbe/who'
require 'octokit'
require_relative '../../lib/issue_was_lost'

{
  'issue-was-opened' => %i[issue user],
  'pull-was-opened' => %i[issue user],
  'issue-was-closed' => %i[issue closed_by],
  'pull-was-closed' => %i[issue closed_by],
  'pull-was-merged' => %i[pull_request merged_by]
}.each do |w, (api, a)|
  Fbe.consider(
    "(and
      (absent who)
      (eq what '#{w}')
      (exists issue)
      (exists repository)
      (absent stale)
      (absent tombstone)
      (absent done)
      (eq where 'github'))"
  ) do |f|
    repo =
      begin
        Fbe.octo.repo_name_by_id(f.repository)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Failed to find repository #{f.repository}: #{e.message}")
        f.stale = 'repository'
        next
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to repository #{f.repository} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        next
      rescue Octokit::TooManyRequests, Octokit::Unauthorized, Octokit::ServerError,
        Faraday::TimeoutError, Faraday::ConnectionFailed => e
        $loog.warn(
          "[#{$judge}] Transient error resolving repository ##{f.repository} " \
          "(will retry next cycle): #{e.class}: #{e.message}"
        )
        next
      end
    json =
      begin
        Fbe.octo.public_send(api, repo, f.issue)
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("#{Fbe.issue(f)} doesn't exist in #{repo}: #{e.message}")
        Jp.issue_was_lost(f.where, f.repository, f.issue)
        next
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to #{Fbe.issue(f)} in #{repo} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        next
      rescue Octokit::TooManyRequests, Octokit::Unauthorized, Octokit::ServerError,
        Faraday::TimeoutError, Faraday::ConnectionFailed => e
        $loog.warn(
          "[#{$judge}] Transient error fetching #{Fbe.issue(f)} in #{repo} " \
          "(will retry next cycle): #{e.class}: #{e.message}"
        )
        next
      end
    who = json.dig(a, :id)
    stamp = f['when']&.first
    closure = json[:closed_at]
    if a == :closed_by && stamp.is_a?(Time) && (json[:state] == 'open' || (closure && closure > stamp))
      events =
        begin
          Fbe.octo.issue_events(repo, f.issue)
        rescue Fbe::OffQuota, Octokit::NotFound, Octokit::Deprecated, Octokit::Forbidden, Octokit::Unauthorized,
          Octokit::ServerError, Faraday::ConnectionFailed, Faraday::TimeoutError => e
          $loog.warn("Cannot read the closure history of #{repo}##{f.issue}: #{e.class}: #{e.message}")
          next
        rescue Octokit::ClientError => e
          raise unless e.response_status == 429
          $loog.warn("Rate limit reached reading the closure history of #{repo}##{f.issue}: #{e.message}")
          next
        end
      closed = events.select { |event| event[:event] == 'closed' && event[:created_at] == stamp }
      next unless closed.one?
      who = closed.first.dig(:actor, :id)
    end
    if who.nil?
      f.stale = 'who'
      $loog.info("Authorship is lost in #{Fbe.issue(f)}")
    else
      f.who = who
      $loog.info("Authorship is restored in #{Fbe.issue(f)}: #{f.who}")
    end
  end
end

Fbe.octo.print_trace!
