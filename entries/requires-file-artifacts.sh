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
cat > judges <<'MOCK'
#!/usr/bin/env bash
if [ "$1" != '--version' ]; then
    echo "Unexpected Judges command: $*"
    exit 2
fi
MOCK
chmod +x judges
ln -s cache.sqlite linked-directory.sqlite
for target in job.fb cache.sqlite linked-directory.sqlite; do
    fb=other.fb
    cache="${target}"
    if [ "${target}" = 'job.fb' ]; then
        fb=job.fb
        cache=other.sqlite
    fi
    run_entry_script "$1" failure \
      "JUDGES=${PWD}/judges" \
      "GITHUB_WORKSPACE=${PWD}" \
      "INPUT_FACTBASE=${fb}" \
      "INPUT_SQLITE-CACHE=${cache}" \
      "INPUT_TOKEN=test" \
      "INPUT_GITHUB-TOKEN=test" \
      "INPUT_DRY-RUN=false" \
      "SKIP_VERSION_CHECKING=true"
    log_not_contains 'Unexpected Judges command'
    log_contains "Expected a file, got a directory at $(realpath "${target}")"
done
rmdir job.fb cache.sqlite
touch job.fb cache.sqlite
factbase_exists job
file_exists cache.sqlite
ln -s job.fb linked.fb
ln -s cache.sqlite linked.sqlite
factbase_exists linked
file_exists linked.sqlite
