# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/octo'
require 'octokit'
require_relative 'jp'

module Jp::RateLimit
  def self.===(error)
    error.is_a?(Fbe::OffQuota) || Octokit::RATE_LIMITED_ERRORS.any? { |type| error.is_a?(type) } ||
      (error.instance_of?(Octokit::ClientError) && error.response_status == 429)
  end
end
