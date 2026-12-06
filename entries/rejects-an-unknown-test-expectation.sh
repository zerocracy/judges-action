#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail
source "$1/makes/test-common.sh"

scratch=$(mktemp -d)
trap 'rm -rf "${scratch}"' EXIT
cd "${scratch}"
cat > entry.sh <<'MOCK'
#!/usr/bin/env bash
touch invoked
exit "${ENTRY_STATUS:-0}"
MOCK
chmod +x entry.sh
if (run_entry_script "${PWD}" unknown ENTRY_STATUS=42); then
    die 'An unknown expectation accepted a failing entry script'
fi
test ! -e invoked || die 'The entry script ran with an unknown expectation'
run_entry_script "${PWD}" failure ENTRY_STATUS=42
run_entry_script "${PWD}" success ENTRY_STATUS=0
