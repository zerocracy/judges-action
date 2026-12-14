#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail

SELF=$1

source "${SELF}/makes/setup-test-env.sh"
source "${SELF}/makes/test-common.sh"
setup_test_env "${SELF}" name

bin="$(pwd)/bin"
mkdir -p "${bin}"
cat > "${bin}/curl" << 'EOF'
#!/usr/bin/env bash
if [[ -f "$(dirname "$0")/checked" ]]; then
    exit 7
fi
touch "$(dirname "$0")/checked"
echo '{"tag_name":"99.99.99"}'
EOF
chmod +x "${bin}/curl"
rm -f "${bin}/checked"
summary="$(pwd)/summary.md"
: > "${summary}"

run_entry_script "${SELF}" success \
  "PATH=${bin}:${PATH}" \
  "GITHUB_WORKSPACE=$(pwd)" \
  "INPUT_FACTBASE=${name}.fb" \
  "SKIP_VERSION_CHECKING=false" \
  "GITHUB_STEP_SUMMARY=${summary}" \
  "INPUT_CYCLES=1" \
  "INPUT_REPOSITORIES=yegor256/factbase" \
  "INPUT_VERBOSE=false" \
  "INPUT_TOKEN=something" \
  "INPUT_DRY-RUN=true" \
  "INPUT_GITHUB-TOKEN=THETOKEN"

log_contains '99.99.99' 'The first lookup should announce the newer version'
grep -Fq '!99.99.99 |' "${summary}" || die 'The summary lost the last known release' 'Inspect the version row'
