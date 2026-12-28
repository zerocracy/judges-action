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
    if [ "${arg}" = 'pull' ]; then
        printf '%s\n' 'pulled' > "${!#}"
    fi
done
MOCK
chmod +x judges
printf '%s\n' 'local' > saved.fb
run_entry_script "$1" failure \
  "JUDGES=${PWD}/judges" \
  "GITHUB_WORKSPACE=${PWD}" \
  "INPUT_FACTBASE=saved.fb" \
  "INPUT_CYCLES=0" \
  "INPUT_TOKEN=test" \
  "INPUT_GITHUB-TOKEN=test" \
  "INPUT_DRY-RUN=false" \
  "SKIP_VERSION_CHECKING=true"

log_contains 'INPUT_CYCLES must be a positive integer'
test "$(cat saved.fb)" = 'local' || die 'An invalid cycle count overwrote the factbase'
