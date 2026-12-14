# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'fbe/overwrite'
require_relative 'jp'

def Jp.revive(fact, *changes)
  fb = Fbe.fb
  id = fact['_id']&.first
  if id.nil?
    fact._id = (fb.query('(max _id)').one || 0) + 1
  elsif !fb.query('(eq _id $id)').each(fb, 'id' => id).take(2).one?
    $loog.warn("Cannot update revival status because fact ID #{id} is not unique")
    return
  end
  Fbe.overwrite(fact, *changes, fb:)
end
