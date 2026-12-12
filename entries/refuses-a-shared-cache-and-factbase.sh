#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail
source "$1/makes/test-common.sh"

scratch=$(mktemp -d)
trap 'rm -rf "${scratch}"' EXIT
cd "${scratch}"
cat > judges <<'MOCK'
#!/usr/bin/env bash
for arg in "$@"; do
    case "${arg}" in
        pull|download) echo "${arg}" > "${!#}" ;;
        update) exit 2 ;;
    esac
done
MOCK
chmod +x judges
printf '%s\n' 'original' > job.fb
ln -s job.fb symbolic.sqlite
ln job.fb hard.sqlite
for cache in './job.fb' symbolic.sqlite hard.sqlite; do
    run_entry_script "$1" failure \
      "JUDGES=${PWD}/judges" \
      "GITHUB_WORKSPACE=${PWD}" \
      "INPUT_FACTBASE=job.fb" \
      "INPUT_SQLITE-CACHE=${cache}" \
      "INPUT_TOKEN=test" \
      "INPUT_GITHUB-TOKEN=test" \
      "INPUT_DRY-RUN=false" \
      "SKIP_VERSION_CHECKING=true"
    test "$(cat job.fb)" = 'original' || die "Cache ${cache} replaced the factbase"
    log_contains 'The SQLite cache and the factbase must use different files'
done
