#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail

SELF=$1

source "${SELF}/makes/setup-test-env.sh"
source "${SELF}/makes/test-common.sh"
setup_test_env "${SELF}" name

note="earlier step wrote ${name} ÃƒÂ¼nÃƒÂ¯cÃƒÂ¶dÃƒÂ©"
echo "${note}" > step.md
curl() {
  touch "${CURL_MARKER}"
  return 1
}
export -f curl

run_entry_script "${SELF}" success \
  "GITHUB_WORKSPACE=$(pwd)" \
  "GITHUB_RUN_ID=42" \
  "GITHUB_REPOSITORY=foo/foo" \
  "SKIP_VERSION_CHECKING=true" \
  "CURL_MARKER=$(pwd)/curl-requested" \
  "GITHUB_STEP_SUMMARY=$(pwd)/step.md" \
  "INPUT_FACTBASE=${name}.fb" \
  "INPUT_CYCLES=1" \
  "INPUT_REPOSITORIES=yegor256/factbase" \
  "INPUT_VERBOSE=false" \
  "INPUT_TOKEN=something" \
  "INPUT_DRY-RUN=true" \
  "INPUT_GITHUB-TOKEN=THETOKEN"

grep -qF '## zerocracy run' step.md || die "The run report is not published to the step summary at $(pwd)/step.md"
grep -qF "${note}" step.md || die "The step summary at $(pwd)/step.md lost what an earlier step wrote into it"
grep -qF '| Facts | 1 |' step.md || die 'The run report did not count its fixture fact'
test ! -e curl-requested || die "Publishing the job summary sent an HTTP request"
facts=$(sed -n 's/^| Facts | \(.*\) |$/\1/p' step.md)
test -n "${facts}" || die "The job summary omitted the fact count"
log_contains " to ${facts} facts" "The result in the log did not match the job summary"
test ! -e summary.md || die "The run report is left as a stray file at $(pwd)/summary.md"

# A completed update can still leave the reporting process unable to read the file.
echo 'unreadable factbase' > "${name}.fb"
: > unreadable.md
run_entry_script "${SELF}" success \
  "JUDGES=true" \
  "SKIP_VERSION_CHECKING=true" \
  "GITHUB_WORKSPACE=$(pwd)" \
  "GITHUB_STEP_SUMMARY=$(pwd)/unreadable.md" \
  "INPUT_FACTBASE=${name}.fb" \
  "INPUT_DRY-RUN=true" \
  "INPUT_GITHUB-TOKEN=THETOKEN"
grep -qF '| Facts | ? |' unreadable.md || die 'An unreadable factbase was reported as empty'
