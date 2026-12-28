# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'fbe/overwrite'
require 'fbe/tombstone'
require_relative 'today'

def Jp.repairable?(fact, field)
  return true unless fact['stale'] || fact['pull_revival_checked']
  return false if fact['stale'] && fact['stale'] != [field]
  checked = fact['pull_revival_checked']&.first
  if checked
    age = Jp.today - checked
    return false if age >= 0 && age < 5 * 86_400
  end
  return false if Fbe::Tombstone.new.has?(fact.where, fact.repository, fact.issue)
  id = fact['_id']&.first
  return true if id.nil? || Fbe.fb.query('(eq _id $id)').each(Fbe.fb, 'id' => id).take(2).one?
  $loog.warn("Cannot repair #{field} because fact ID #{id} is not unique")
  false
end

def Jp.repair(fact, field, value)
  if !fact['_id'] && (fact['stale'] || fact['pull_revival_checked'])
    fact._id = (Fbe.fb.query('(max _id)').one || 0) + 1
  end
  if value.nil?
    Fbe.overwrite(fact, { 'stale' => field, 'pull_revival_checked' => Jp.today })
  else
    Fbe.overwrite(fact, { field => value, 'stale' => [], 'pull_revival_checked' => [] })
  end
end
