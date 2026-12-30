# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative 'jp'

Jp::FILL_FACT_FORBIDDEN = %w[all_properties method_missing].freeze

def Jp.fill_fact_by_hash(fact, hash)
  raise(ArgumentError, 'The fact cannot be nil') if fact.nil?
  raise(ArgumentError, 'The hash cannot be nil') if hash.nil?
  checked =
    hash.map do |prop, value|
      raise(ArgumentError, "Invalid property name: #{prop.inspect}") unless /\A[_a-z][a-zA-Z0-9_]*\z/.match?(prop.to_s)
      if Jp::FILL_FACT_FORBIDDEN.include?(prop.to_s)
        raise(ArgumentError, "Forbidden property name: #{prop.inspect} (conflicts with fact API)")
      end
      raise(ArgumentError, "The value of #{prop.inspect} can't be nil") if value.nil?
      values = value.is_a?(Array) ? value : [value]
      raise(ArgumentError, "The value of #{prop.inspect} can't be empty") if values.empty?
      raise(ArgumentError, "The value of #{prop.inspect} can't hold a nil") if values.any?(&:nil?)
      [prop, values]
    end
  [Factbase.new.insert, fact].each do |target|
    checked.each do |prop, values|
      values.each { |v| target.public_send(:"#{prop}=", v) }
    end
  end
  hash
end
