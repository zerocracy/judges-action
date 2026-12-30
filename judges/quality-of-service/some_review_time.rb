# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'faraday'
require 'fbe/octo'
require 'fbe/unmask_repos'
require 'octokit'
require_relative '../../lib/humans'
require_relative '../../lib/qos_search'

def Jp.commenters(repo, pr, fact)
  return [] unless pr[:comments]&.positive?
  merged = pr.dig(:pull_request, :merged_at)
  return [] unless merged&.between?(fact.since, fact.when)
  excluded = [pr.dig(:user, :id), 10_137]
  Jp.human_comments(Fbe.octo.issue_comments(repo, pr[:number])).filter_map do |comment|
    id = comment.dig(:user, :id)
    id if !excluded.include?(id) && comment[:created_at] && comment[:created_at] <= merged
  end
rescue Octokit::Error, Fbe::OffQuota, Faraday::ConnectionFailed, Faraday::TimeoutError => e
  $loog.warn("Skipping the reviewer count for #{repo}##{pr[:number]}: #{e.message}")
  nil
end

def some_review_time(fact)
  times = []
  waits = []
  sizes = []
  reviewers = []
  reviews = []
  Fbe.unmask_repos do |repo|
    return {} if Fbe.octo.off_quota?
    found = Jp.qosearch("repo:#{repo} type:pr is:merged closed:#{fact.since.utc.iso8601}..#{fact.when.utc.iso8601}")
    return {} if found.nil?
    found[:items].each do |pr|
      all, comments =
        begin
          [Fbe.octo.pull_request_reviews(repo, pr[:number]), Fbe.octo.review_comments(repo, pr[:number])]
        rescue Octokit::NotFound, Octokit::Deprecated => e
          $loog.info("The pull ##{pr[:number]} doesn't exist in #{repo}: #{e.message}")
          next
        rescue Octokit::Forbidden => e
          $loog.warn(
            "[#{$judge}] Access forbidden to pull ##{pr[:number]} in #{repo} " \
            "(transient, will retry next cycle): #{e.class}: #{e.message}"
          )
          next
        rescue Octokit::ServerError, Faraday::TimeoutError, Faraday::ConnectionFailed => e
          $loog.warn(
            "[#{$judge}] Transient error fetching pull ##{pr[:number]} in #{repo} " \
            "(will retry next cycle): #{e.class}: #{e.message}"
          )
          next
        end
      all = all.select { |r| r[:submitted_at] && r[:submitted_at] <= fact.when }
      first = all.min_by { |r| r[:submitted_at] }
      merged = pr.dig(:pull_request, :merged_at)
      if first && merged
        seconds = merged - first[:submitted_at]
        if seconds.negative?
          $loog.info("The pull ##{pr[:number]} in #{repo} was reviewed after it was merged")
        else
          times << seconds
          opened = pr[:created_at]
          waits << (first[:submitted_at] - opened) if opened && opened <= first[:submitted_at]
        end
      end
      sizes << comments.count { |c| c[:created_at] && c[:created_at] <= fact.when }
      users = all.map { |r| r.dig(:user, :id) }
      discussion = Jp.commenters(repo, pr, fact)
      reviewers << (users | discussion).size if discussion
      reviews << all.size
    end
  end
  {
    some_review_time: times,
    some_time_to_first_review: waits,
    some_review_size: sizes,
    some_reviewers_per_pull: reviewers,
    some_reviews_per_pull: reviews
  }
end
