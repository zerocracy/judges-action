# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/github_graph'
require 'fbe/octo'
require 'fbe/unmask_repos'
require_relative '../../lib/patches/unmask_repos'

def total_reviews_submitted(fact)
  total = 0
  Fbe.unmask_repos.each do |repo|
    owner, name = repo.split('/')
    count = 0
    cursor = nil
    queue = []
    cursors = Set.new
    loop do
      json = Fbe.github_graph.pull_requests_with_reviews(owner, name, fact.since, cursor:)
      json['pulls_with_reviews'].each do |p|
        queue.push([p['number'], nil])
      end
      break unless json['has_next_page']
      cursor = json['next_cursor']
      raise(GraphQL::Client::Error, 'Pull request pagination did not advance') unless cursor && cursors.add?(cursor)
    end
    pages = Set.new
    seen = Set.new
    until queue.empty?
      pulls = Fbe.github_graph.pull_request_reviews(owner, name, pulls: queue.shift(10))
      window = ->(r) { r['submitted_at'] > fact.since && r['submitted_at'] <= fact.when }
      count +=
        pulls.sum do |pull|
          pull['reviews'].count { |review| window.call(review) && seen.add?(review.fetch('id')) }
        end
      pulls.select { _1['reviews_has_next_page'] }.each do |p|
        page = [p['number'], p['reviews_next_cursor']]
        raise(GraphQL::Client::Error, 'Review pagination did not advance') unless page.last && pages.add?(page)
        queue.push(page)
      end
    end
    total += count
  rescue Octokit::NotFound, Octokit::Deprecated => e
    $loog.info("Can't count submitted reviews in #{repo}, #{count} of them dropped: #{e.message}")
  rescue Octokit::Forbidden => e
    $loog.warn(
      "[#{$judge}] Access forbidden to submitted reviews in #{repo}, #{count} of them dropped " \
      "(transient, will retry next cycle): #{e.class}: #{e.message}"
    )
  rescue Fbe::Error, GraphQL::Client::Error,
    Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNRESET, Errno::ETIMEDOUT => e
    raise if e.is_a?(Fbe::Error) && e.message != "Repository '#{repo}' not found"
    $loog.warn(
      "[#{$judge}] Can't count submitted reviews in #{repo}, #{count} of them dropped " \
      "(transient, will retry next cycle): #{e.class}: #{e.message}"
    )
  end
  { total_reviews_submitted: total }
end
