# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative 'jp'

def Jp.unassignment(events, who, assigned)
  types = %w[assigned unassigned]
  history = events.select { |e| e[:created_at] && e.dig(:assignee, :id) == who && types.include?(e[:event]) }
  before, later = history.partition { |e| e[:created_at] < assigned }
  same, after = later.partition { |e| e[:created_at] == assigned }
  assignment = ->(event) { event[:event] == 'assigned' }
  started, ended = before.partition(&assignment)
  return assigned if same.size == 2 && same.one?(&assignment) && started.size == ended.size
  after.filter_map { |e| e[:created_at] if e[:event] == 'unassigned' }.min
end
