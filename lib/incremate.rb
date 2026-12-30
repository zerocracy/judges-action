# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'elapsed'
require 'fbe/octo'
require 'fbe/over'
require 'fbe/overwrite'
require 'tago'
require 'time'
require_relative 'jp'

Jp::INCREMATE_MARKER = '_incremate'

def Jp.incremate(
  fact, dir, prefix, avoid_duplicate: true, pause: 0,
  max_per_fact: nil,
  epoch: $epoch || Time.now, kickoff: $kickoff || Time.now
)
  return if max_per_fact&.zero?
  evaluated = 0
  files = Dir.glob("#{prefix}_*.rb", base: dir)
  cursor = "_incremate_#{prefix}_cursor"
  if max_per_fact
    persisted = fact[cursor]&.first
    if @epoch != epoch
      @epoch = epoch
      @schedules = {}
    end
    schedule = (@schedules[[dir, prefix, fact['_id'] || [fact['what'], fact['since'], fact['when']]]] ||= {})
    last = schedule[:after] || persisted
  end
  files = files.rotate(files.bsearch_index { |rb| rb > last } || 0) if last
  deferred = nil
  files.each do |rb|
    n = File.basename(rb, '.rb')
    if Jp.collected?(fact, n)
      $loog.debug("#{n} is here: #{fact[n]&.first || 'empty'}")
      next
    end
    if pause.positive? && evaluated.positive?
      $loog.debug("Pausing for #{pause}s before next #{prefix}_* evaluation...")
      sleep(pause)
    end
    break if Fbe.over?(epoch:, kickoff:)
    $loog.info(
      [
        "Starting to evaluate #{n}",
        (", #{($options.lifetime - Time.now.to_f + Float(epoch)).seconds} of lifetime left" if $options.lifetime),
        (", #{($options.timeout - Time.now.to_f + Float(kickoff)).seconds} of timeout left" if $options.timeout),
        '...'
      ].compact.join
    )
    require(File.expand_path(rb, dir))
    elapsed($loog, level: Logger::INFO) do
      h = __send__(n, fact)
      h.each do |k, v|
        next if [n, 'some_issue_lifetime_done'].include?(k.to_s)
        next if avoid_duplicate && fact.all_properties.include?(k.to_s)
        (v.is_a?(Time) ? [v] : Array(v)).each { fact.__send__("#{k}=", _1) }
      end
      marker = h.keys.find { |k| k.to_s == n }
      if !marker.nil? && !(avoid_duplicate && fact.all_properties.include?(n))
        value = h[marker]
        (value.is_a?(Time) ? [value] : Array(value)).each { fact.__send__("#{n}=", _1) }
      end
      if marker && h[marker] == [] && n != 'some_issue_lifetime'
        fact.__send__("#{Jp::INCREMATE_MARKER}=", n)
      end
      done = h.keys.find { |k| k.to_s == 'some_issue_lifetime_done' }
      if done && !(avoid_duplicate && fact.all_properties.include?('some_issue_lifetime_done'))
        Array(h[done]).each { fact.some_issue_lifetime_done = _1 }
      end
      deferred = rb if max_per_fact && !Jp.collected?(fact, n)
      throw(:"Collected #{n}: [#{h.map { |k, v| "#{k}: #{v}" }.join(', ')}]")
    end
    evaluated += 1
    break if max_per_fact && evaluated >= max_per_fact
  end
  return unless deferred
  schedule[:after] = deferred
  return if schedule[deferred]
  schedule[deferred] = true
  return if deferred == persisted
  unless persisted
    fact.public_send("#{cursor}=", deferred)
    return
  end
  unless fact['_id']
    fact._id = (Fbe.fb.query('(max _id)').one || 0) + 1
    @schedules[[dir, prefix, fact['_id']]] = schedule
  end
  Fbe.overwrite(fact, cursor, deferred)
end

def Jp.collected?(fact, name)
  if name == 'some_issue_lifetime'
    return true if fact['some_issue_lifetime_done']
    return true if fact['some_issue_lifetime'] && fact['some_pull_lifetime']
    false
  else
    !fact[name].nil? || (fact[Jp::INCREMATE_MARKER] || []).include?(name)
  end
end
