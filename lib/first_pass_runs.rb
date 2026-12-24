# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'fbe/over'
require_relative 'jp'

def Jp.runs(repo, since, finish)
  return if Fbe.over?(quota_aware: false) || Fbe.octo.off_quota?
  page = Fbe.octo.repository_workflow_runs(repo, created: "#{since.iso8601}..#{finish.iso8601}")
  runs = page[:workflow_runs]
  return if runs.nil?
  total = page[:total_count] || runs.size
  if total >= 1000 && since < finish
    midpoint = since + ((finish - since) / 2).floor
    left = runs(repo, since, midpoint)
    return if left.nil?
    right = runs(repo, midpoint + 1, finish)
    left + right unless right.nil?
  elsif total <= runs.size
    runs
  end
end
