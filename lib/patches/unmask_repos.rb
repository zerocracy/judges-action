# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'faraday'
require 'fbe/unmask_repos'

module Fbe
  class << self
    def unmask_repos( # rubocop:disable Elegant/GoodMethodName
      options: $options, global: $global, loog: $loog, epoch: $epoch || Time.now, kickoff: $kickoff || Time.now,
      quota_aware: true, lifetime_aware: true, timeout_aware: true
    )
      raise(Fbe::Error, 'Repositories mask is not specified') unless options.repositories
      raise(Fbe::Error, 'Repositories mask is empty') if options.repositories.empty?
      return if block_given? && Fbe.over?(
        global:, options:, loog:, epoch:, kickoff:, quota_aware:, lifetime_aware:, timeout_aware:
      )
      repos = []
      listings = {}
      octo = Fbe.octo(loog:, global:, options:)
      masks = (options.repositories || '').split(',')
      masks.each do |mask|
        next if mask.delete_prefix('-').match?(%r{\A[^/]+/[^/]+\z})
        raise(Fbe::Error, "Expected an owner/repository mask, got #{mask.inspect}")
      end
      masks.reject { |m| m.start_with?('-') }.each do |mask|
        unless mask.include?('*')
          repos << mask
          next
        end
        re = Fbe.mask_to_regex(mask)
        org = mask.split('/')[0]
        list = listings[org.downcase] ||=
          begin
            begin
              octo.organization_repositories(org, type: 'all')
            rescue Octokit::NotFound
              octo.repositories(org)
            end
          rescue Octokit::NotFound, Octokit::Deprecated, Octokit::Forbidden, Octokit::Unauthorized,
            Octokit::ServerError, Faraday::ConnectionFailed, Faraday::TimeoutError => e
            loog.warn(
              "[#{$judge}] Cannot list the repositories of #{org.inspect}, " \
              "skipping the #{mask.inspect} mask (will retry next cycle): #{e.class}: #{e.message}"
            )
            next
          end
        list.each do |r|
          repos << r[:full_name] if re.match?(r[:full_name])
        end
      end
      masks.select { |m| m.start_with?('-') }.each do |mask|
        re = Fbe.mask_to_regex(mask[1..])
        repos.reject! { |r| re.match?(r) }
      end
      repos.uniq!(&:downcase)
      repos.reject! do |repo|
        json = octo.repository(repo)
        if json[:message] == 'Moved Permanently'
          $loog.warn("Repository #{repo} has moved to #{json[:url]}, dropping it")
          true
        else
          json[:archived]
        end
      rescue Octokit::NotFound, Octokit::Deprecated => e
        $loog.info("Repository #{repo} is absent, dropping it: #{e.message}")
        true
      rescue Octokit::Forbidden => e
        $loog.warn(
          "[#{$judge}] Access forbidden to #{repo} " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        false
      rescue Octokit::UnavailableForLegalReasons => e
        $loog.info("Repository #{repo} is blocked for legal reasons, dropping it: #{e.message}")
        true
      rescue Octokit::ServerError, Octokit::Unauthorized,
        Faraday::ConnectionFailed, Faraday::TimeoutError => e
        $loog.warn(
          "[#{$judge}] Cannot tell whether #{repo} is archived, assuming it is not " \
          "(transient, will retry next cycle): #{e.class}: #{e.message}"
        )
        false
      end
      raise(Fbe::Error, "No repos found matching: #{options.repositories.inspect}") if repos.empty?
      repos.shuffle!
      loog.debug("Scanning #{repos.size} repositories: #{repos.joined}...")
      return repos unless block_given?
      repos.each do |repo|
        break if Fbe.over?(global:, options:, loog:, epoch:, kickoff:, quota_aware:, lifetime_aware:, timeout_aware:)
        yield(repo)
      end
    end
  end
end
