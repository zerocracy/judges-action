# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/consider'
require 'fbe/octo'
require 'fbe/pmp'
require_relative '../../lib/cover_qo'
require_relative '../../lib/incremate'
require_relative '../../lib/qos_search'

days = Fbe.pmp.quality.qos_days
pause = Fbe.pmp.quality.qos_pause_seconds.value || 0
limit = Fbe.pmp.quality.qos_max_per_fact.value
Jp.qoreset
today = Jp.today
Jp.cover_qo(days, today:)
Fbe.consider(Jp.qowindows($judge, today)) do |f|
  Jp.incremate(f, __dir__, 'some', avoid_duplicate: true, pause:, max_per_fact: limit)
end
Fbe.octo.print_trace!
