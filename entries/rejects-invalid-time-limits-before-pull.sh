#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail

SELF=$1
source "${SELF}/makes/test-common.sh"

for input in INPUT_TIMEOUT INPUT_LIFETIME; do
    run_entry_script "${SELF}" failure \
        "SKIP_VERSION_CHECKING=true" \
        "JUDGES=echo" \
        "GITHUB_WORKSPACE=$(pwd)" \
        "INPUT_FACTBASE=project.fb" \
        "INPUT_SQLITE-CACHE=cache.db" \
        "INPUT_DRY-RUN=false" \
        "INPUT_TOKEN=test-token" \
        "INPUT_GITHUB-TOKEN=test-token" \
        "${input}=invalid"
    log_contains "${input} must be a positive integer"
    log_not_contains " pull " "A factbase was requested with an invalid time limit"
    log_not_contains " eval " "The factbase was modified with an invalid time limit"
    log_not_contains " download " "The cache was requested with an invalid time limit"
done
