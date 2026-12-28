#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail
source "$1/makes/test-common.sh"

scratch=$(mktemp -d)
trap 'rm -rf "${scratch}"' EXIT
cd "${scratch}"
mkdir job.fb cache.sqlite
if (factbase_exists job); then
    die 'A directory passed the factbase assertion'
fi
if (file_exists cache.sqlite); then
    die 'A directory passed the SQLite file assertion'
fi
rmdir job.fb cache.sqlite
touch job.fb cache.sqlite
factbase_exists job
file_exists cache.sqlite
ln -s job.fb linked.fb
ln -s cache.sqlite linked.sqlite
factbase_exists linked
file_exists linked.sqlite
