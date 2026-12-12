# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'

module SmartFactbase
  refine Factbase do
    def with(**props)
      insert.then do |f|
        props.each do |prop, value|
          f.__send__(:"#{prop}=", value)
        end
      end
      self
    end

    def all
      query('(always)').each.to_a
    end

    def picks(**props)
      eqs = props.keys.map { |prop| "(eq #{prop} $#{prop})" }
      query("(and #{eqs.join(' ')})").each(self, props.transform_keys(&:to_s)).to_a
    end

    def pick(**props)
      picks(**props).first
    end

    def has?(**props)
      picks(**props).size.positive?
    end

    def one?(**props)
      picks(**props).size == 1
    end

    def many?(**props)
      picks(**props).size > 1
    end

    def none?(**props)
      !has?(**props)
    end
  end
end
