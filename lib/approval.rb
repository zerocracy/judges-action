# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'time'
require_relative 'humans'
require_relative 'jp'

def Jp.stamp(review)
  moment = review[:submitted_at]
  return if moment.nil? || (moment.is_a?(String) && moment.strip.empty?)
  moment.is_a?(Time) ? moment : Time.parse(moment.to_s)
end

def Jp.approval(reviews, closed = nil, author = nil)
  picked = reviews.nil? ? [] : reviews
  picked = Jp.human_comments(picked)
  unidentified = [nil, 10_137]
  picked = picked.reject { |review| review.dig(:user, :id) == author } unless unidentified.include?(author)
  picked = picked.select { |review| Jp.stamp(review) }
  unless closed.nil?
    edge = closed.is_a?(Time) ? closed : Time.parse(closed.to_s)
    before = picked.select { |r| Jp.stamp(r) <= edge }
    picked = before unless before.empty?
  end
  states = %w[APPROVED CHANGES_REQUESTED]
  decisions = picked.select { |r| states.include?(r[:state]) }
  unknown, known = decisions.partition { |r| unidentified.include?(r.dig(:user, :id)) }
  histories = known.group_by { |r| r.dig(:user, :id) }
  latest = histories.values.map { |history| history.reverse_each.max_by { |r| Jp.stamp(r) } }
  approved = (unknown + latest).select { |r| r[:state] == 'APPROVED' }
  picked = picked.intersection(approved) unless approved.empty?
  picked.reverse_each.max_by { |r| Jp.stamp(r) }
end
