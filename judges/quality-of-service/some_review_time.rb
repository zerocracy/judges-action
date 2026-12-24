# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'fbe/unmask_repos'
require 'octokit'
require_relative '../../lib/qos_search'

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
        end
      all = all.select { |r| r[:submitted_at] && r[:submitted_at] <= fact.when }
      seen = Set.new
      all = all.select { |r| r[:id].nil? || seen.add?(r[:id]) }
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
      noted = Set.new
      sizes << comments.count do |c|
        c[:created_at] && c[:created_at] <= fact.when && (c[:id].nil? || noted.add?(c[:id]))
      end
      users = all.map { |r| r.dig(:user, :id) }
      users.uniq!
      reviewers << users.size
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
