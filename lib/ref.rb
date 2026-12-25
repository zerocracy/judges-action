# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative 'jp'

def Jp.ref(name)
  name&.gsub(/[%#]/, '%' => '%25', '#' => '%23')
end
