# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/conclude'
require 'fbe/consider'
require 'fbe/delete'
require 'fbe/delete_one'
require 'fbe/fb'
require 'fbe/octo'
require 'fbe/overwrite'
require 'octokit'
require_relative '../../lib/nick_of'
require_relative '../../lib/today'

alive = []
details = ->(id, nick) { "We found out that the user ##{id} is known in GitHub as @#{nick}." }

Fbe.conclude do
  on "(and
    (absent stale)
    (absent tombstone)
    (absent done)
    (exists what)
    (exists who)
    (eq where 'github')
    (unique who)
    (empty (and
      (eq who $who)
      (eq what '#{$judge}')
      (eq where $where))))"
  follow 'who where'
  draw do |n, f|
    nick =
      begin
        Jp.nick_of(f.who)
      rescue Fbe::Error => e
        case e.cause
        when Octokit::Forbidden
          $loog.warn(
            "[#{$judge}] Access forbidden to user ##{f.who} " \
            "(transient, will retry next cycle): #{e.cause.class}: #{e.cause.message}"
          )
          throw(:rollback)
        when Octokit::NotFound
          nil
        else
          raise
        end
      end
    if nick.nil?
      f.stale = 'who'
      throw :rollback
    end
    alive << f.who
    n.name = nick
    n.when = Jp.today
    n.what = $judge
    Fbe.overwrite(n, 'details', details.call(f.who, nick))
  end
end

unique =
  lambda do |fact|
    id = fact['_id']&.first
    next true if id && Fbe.fb.query('(eq _id $id)').each(Fbe.fb, 'id' => id).take(2).one?
    $loog.warn("Cannot replace a name or clear a stale flag without a unique fact ID: #{id.inspect}")
    false
  end

Fbe.consider(
  "(and
    (eq what 'who-has-name')
    (lt when (minus (to_time '#{Jp.today.utc.iso8601}') '5 days'))
    (absent stale)
    (absent tombstone)
    (absent done)
    (exists who)
    (eq where 'github'))"
) do |f|
  nick =
    begin
      Jp.nick_of(f.who)
    rescue Fbe::Error => e
      case e.cause
      when Octokit::Forbidden
        $loog.warn(
          "[#{$judge}] Access forbidden to user ##{f.who} " \
          "(transient, will retry next cycle): #{e.cause.class}: #{e.cause.message}"
        )
        next
      when Octokit::NotFound
        nil
      else
        raise
      end
    end
  if nick.nil?
    f.stale = 'who'
    next
  end
  alive << f.who
  next unless unique.call(f)
  Fbe.overwrite(f, { 'name' => nick, 'when' => Jp.today, 'details' => details.call(f.who, nick) })
end

alive.uniq!
unless alive.empty?
  Fbe.fb.query(
    "(and
      (exists _id)
      (eq stale 'who')
      (exists who)
      (or #{alive.map { |u| "(eq who #{u})" }.join}))"
  ).each do |f|
    next unless f.stale == 'who'
    Fbe.delete_one(f, 'stale', 'who') if unique.call(f)
  end
end

Fbe.octo.print_trace!
