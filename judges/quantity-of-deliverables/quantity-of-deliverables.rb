# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/consider'
require 'fbe/octo'
require 'fbe/pmp'
require_relative '../../lib/cover_qo'
require_relative '../../lib/incremate'

days = Fbe.pmp.scope.qod_days
today = Jp.today
Jp.cover_qo(days, today:)
Fbe.consider(
  "(and (eq what '#{$judge}') (exists since) (exists when) (gt when since)
    (lte when (to_time '#{today.iso8601(9)}')))"
) do |f|
  Jp.incremate(f, __dir__, 'total', avoid_duplicate: true)
end
Fbe.octo.print_trace!
