# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'delegate'
require 'faraday'
require 'fbe/unmask_repos'

module Fbe
  unless respond_to?(:unmask_repos_upstream)
    singleton_class.alias_method(:unmask_repos_upstream, :unmask_repos)
    class << self
      def unmask_repos( # rubocop:disable Elegant/GoodMethodName
        options: $options, global: $global, loog: $loog, epoch: $epoch || Time.now, kickoff: $kickoff || Time.now,
        quota_aware: true, lifetime_aware: true, timeout_aware: true, &
      )
        if block_given? && Fbe.over?(
          global:, options:, loog:, epoch:, kickoff:, quota_aware:, lifetime_aware:, timeout_aware:
        )
          return
        end
        repos =
          with_safe_octo(loog) do
            unmask_repos_upstream(
              options:, global:, loog:, epoch:, kickoff:, quota_aware:, lifetime_aware:, timeout_aware:
            )
          end
        repos.uniq!(&:downcase)
        return repos unless block_given?
        repos.each do |repo|
          break if Fbe.over?(global:, options:, loog:, epoch:, kickoff:, quota_aware:, lifetime_aware:, timeout_aware:)
          yield(repo)
        end
      end

      def with_safe_octo(loog) # rubocop:disable Elegant/GoodMethodName
        orig = method(:octo)
        cache = {}
        define_singleton_method(:octo) do |*pos, **kw|
          wrap_octo(orig.call(*pos, **kw), loog, cache)
        end
        yield
      ensure
        define_singleton_method(:octo, orig) if orig
      end

      def wrap_octo(octo, loog, cache) # rubocop:disable Elegant/GoodMethodName
        proxy = SimpleDelegator.new(octo)
        errors = [
          Octokit::Deprecated, Octokit::Forbidden, Octokit::Unauthorized,
          Octokit::ServerError, Faraday::ConnectionFailed, Faraday::TimeoutError
        ]
        lister =
          lambda do |org, swallow_not_found, &block|
            block.call
          rescue Octokit::NotFound => e
            raise unless swallow_not_found
            warn_list(loog, org, e)
            []
          rescue *errors => e
            warn_list(loog, org, e)
            []
          end
        proxy.define_singleton_method(:organization_repositories) do |org, *pos, **kw|
          lister.call(org, false) { octo.organization_repositories(org, *pos, **kw) }
        end
        proxy.define_singleton_method(:repositories) do |org, *pos, **kw|
          lister.call(org, true) { octo.repositories(org, *pos, **kw) }
        end
        proxy.define_singleton_method(:repository) do |repo|
          cache[repo.downcase] ||=
            begin
              octo.repository(repo)
            rescue Octokit::NotFound, Octokit::Deprecated => e
              loog.info("Repository #{repo} is absent, dropping it: #{e.message}")
              { archived: true }
            rescue Octokit::Forbidden => e
              loog.warn(
                "[#{$judge}] Access forbidden to #{repo} " \
                "(transient, will retry next cycle): #{e.class}: #{e.message}"
              )
              { archived: false }
            rescue Octokit::ServerError, Octokit::Unauthorized, Faraday::ConnectionFailed, Faraday::TimeoutError => e
              loog.warn(
                "[#{$judge}] Cannot tell whether #{repo} is archived, assuming it is not " \
                "(transient, will retry next cycle): #{e.class}: #{e.message}"
              )
              { archived: false }
            end
        end
        proxy
      end

      def warn_list(loog, org, err) # rubocop:disable Elegant/GoodMethodName
        loog.warn(
          "[#{$judge}] Cannot list the repositories of #{org.inspect}, " \
          "skipping (will retry next cycle): #{err.class}: #{err.message}"
        )
      end
      private :with_safe_octo, :wrap_octo, :warn_list
    end
  end
end
