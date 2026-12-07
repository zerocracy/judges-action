# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require_relative 'jp'

def Jp.blobs(repo, tree, counts = {})
  entries = tree[:tree]
  return entries&.count { |item| item[:type] == 'blob' } unless tree[:truncated]
  return unless tree[:sha]
  listing = Fbe.octo.tree(repo, tree[:sha])
  return if listing[:truncated] || !listing[:tree]
  nested =
    listing[:tree].select { |item| item[:type] == 'tree' }.sum do |dir|
      sha = dir[:sha]
      break unless sha
      count = counts[sha] ||= Jp.blobs(repo, Fbe.octo.tree(repo, sha, recursive: true), counts)
      break unless count
      count
    end
  return unless nested
  nested + listing[:tree].count { |item| item[:type] == 'blob' }
end
