# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'fbe/octo'
require 'time'
require_relative '../../lib/incremate'
require_relative '../../lib/today'

today = Jp.today
f = Fbe.fb.query(
  "(and
    (eq what '#{$judge}')
    (absent stale)
    (absent tombstone)
    (gt when (minus (to_time '#{today.utc.iso8601(9)}') '1 days'))
    (lte when (to_time '#{today.utc.iso8601(9)}')))"
).each.first
if f.nil?
  f = Fbe.fb.insert
  f.what = $judge
  f.when = today
end

Jp.incremate(f, __dir__, 'total')

Fbe.octo.print_trace!
