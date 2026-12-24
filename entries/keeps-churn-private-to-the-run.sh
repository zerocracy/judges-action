#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail
source "$1/makes/test-common.sh"

scratch=$(mktemp -d)
trap 'rm -rf "${scratch}"' EXIT
cd "${scratch}"
cp "$1/entry.sh" entry.sh
printf '%s\n' 'unrelated contents' > churn.txt
cat > judges <<'MOCK'
#!/usr/bin/env bash
for arg in "$@"; do
    case "${arg}" in
        --churn=*) printf '%s\n' '3i/1d/7a' > "${arg#--churn=}" ;;
    esac
done
MOCK
chmod +x judges
run_entry_script "${PWD}" success \
  "JUDGES=${PWD}/judges" \
  "GITHUB_WORKSPACE=${PWD}" \
  "GITHUB_RUN_ID=" \
  "GITHUB_STEP_SUMMARY=${PWD}/summary" \
  "INPUT_DRY-RUN=true" \
  "INPUT_GITHUB-TOKEN=test" \
  "INPUT_FACTBASE=project.fb" \
  "SKIP_VERSION_CHECKING=true"
test "$(cat churn.txt)" = 'unrelated contents' || die 'Entry replaced churn.txt in the action directory'
grep -Fq '| Churn | 3i/1d/7a |' summary || die 'The summary lost the churn for this invocation'
