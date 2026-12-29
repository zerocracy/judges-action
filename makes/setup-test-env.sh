#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

# Sets up common test environment and returns a random factbase name
# Usage (preferred): setup_test_env "$1" dest
# Backward-compat: still echoes the name to stdout
setup_test_env() {
  set -e -o pipefail

  if [ -z "${1:-}" ]; then
    echo 'missing required argument: SELF' >&2
    return 1
  fi

  if [ ! -f "$1/Gemfile" ]; then
    echo "Gemfile not found at $1/Gemfile" >&2
    return 1
  fi

  BUNDLE_GEMFILE="$1/Gemfile"
  export BUNDLE_GEMFILE

  # Keep the destination and generated name in this function's positional arguments,
  # so a local variable cannot shadow the caller's destination.
  # tr may exit on SIGPIPE once head has collected the 16 letters.
  set -- "${2:-}" "$(LC_ALL=C tr -dc '[:lower:]' </dev/urandom 2>/dev/null | head -c 16 || true)"
  if [ -z "$2" ]; then
    echo "Failed to generate random name" >&2
    return 1
  fi

  bundle exec judges eval "$2.fb" "\$fb.insert" > /dev/null || return
  if [ -n "$1" ]; then
    printf -v "$1" '%s' "$2"
  else
    printf '%s\n' "$2"
  fi
}
