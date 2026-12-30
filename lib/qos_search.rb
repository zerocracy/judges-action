# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'faraday'
require 'fbe/octo'
require_relative 'jp'

Jp::SEARCH_WINDOW_SECONDS = 60
Jp::SEARCH_WINDOW_BUDGET = 25

def Jp.qoreset
  @offquota = {}
  @offquotatime = {}
  @scount = {}
  @swstart = {}
end

def Jp.qosearch(query, method: :search_issues, **)
  jg = $judge
  resource = method == :search_code ? :code_search : :search
  quota = [jg, resource]
  @offquota = {} unless @offquota.is_a?(Hash)
  @offquotatime = {} unless @offquotatime.is_a?(Hash)
  @scount = {} unless @scount.is_a?(Hash)
  @swstart = {} unless @swstart.is_a?(Hash)
  now = Time.now
  keys = [jg, quota]
  return if keys.any? { |key| @offquota[key] && @offquotatime[key] && now - @offquotatime[key] < @offquota[key] }
  keys.each do |key|
    @offquota.delete(key)
    @offquotatime.delete(key)
  end
  if @swstart[jg].nil? || (now - @swstart[jg]) >= Jp::SEARCH_WINDOW_SECONDS
    @swstart[jg] = now
    @scount[jg] = 0
  end
  if @scount[jg] >= Jp::SEARCH_WINDOW_BUDGET
    rest = Jp::SEARCH_WINDOW_SECONDS - (now - @swstart[jg])
    $loog.info(
      "[#{jg}] Search API budget of #{Jp::SEARCH_WINDOW_BUDGET} calls " \
      "per #{Jp::SEARCH_WINDOW_SECONDS}s is spent, sleeping #{rest.ceil}s"
    )
    sleep(rest)
    @swstart[jg] = Time.now
    @scount[jg] = 0
  end
  octo = Fbe.octo
  left = nil
  json = nil
  begin
    json = octo.get('/rate_limit')
  rescue NoMethodError => e
    raise unless e.name == :get
    left = octo.rate_limit.remaining if resource == :search
  rescue Fbe::OffQuota => e
    $loog.info("[#{jg}] Not searching, the quota is spent: #{e.message}")
    return
  end
  if json
    json = JSON.parse(json, symbolize_names: true) if json.is_a?(String)
    left = json.dig(:resources, resource, :remaining)
  end
  if left.nil?
    @offquota[quota] = Jp::SEARCH_WINDOW_SECONDS
    @offquotatime[quota] = Time.now
    $loog.warn("[#{jg}] GitHub Search API quota info unavailable, stopping search calls")
    return
  end
  if left.zero?
    @offquota[quota] = Jp::SEARCH_WINDOW_SECONDS
    @offquotatime[quota] = Time.now
    $loog.info('Too much GitHub Search API quota consumed already (0 left)')
    return
  end
  @scount[jg] += 1
  raise(RuntimeError, "Unsafe search method: #{method}") unless
    %i[search_issues search_code search_commits].include?(method)
  Fbe.octo.with_disable_auto_paginate { |octo| octo.__send__(method, query, **) }
rescue Octokit::Forbidden => e
  delay = e.response_headers&.[]('retry-after')
  seconds = Integer(delay, 10) if delay&.match?(/\A\d+\z/)
  @offquota[jg] = [Jp::SEARCH_WINDOW_SECONDS, seconds || 0].max
  @offquotatime[jg] = Time.now
  $loog.warn("[#{jg}] GitHub Search API quota exhausted, stopping search calls: #{e.message}")
  nil
rescue Octokit::ServerError, Faraday::ConnectionFailed, Faraday::TimeoutError,
  Net::OpenTimeout, Net::ReadTimeout, SocketError,
  Errno::ECONNRESET, Errno::ETIMEDOUT => e
  $loog.warn("[#{jg}] Transient error in search API call (will retry next cycle): #{e.class}: #{e.message}")
  nil
end
