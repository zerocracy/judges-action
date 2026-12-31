#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail

# Elapsed time is measured by the uptime of the machine, which is not changed
# when somebody adjusts the system clock while the action is running.
uptime_seconds() {
    local up
    if [[ -r /proc/uptime ]] && read -r up _ </proc/uptime; then
        echo "${up%.*}"
    else
        ruby -e 'clock = Process.const_defined?(:CLOCK_BOOTTIME) ? Process::CLOCK_BOOTTIME : Process::CLOCK_MONOTONIC
                 puts Process.clock_gettime(clock, :second)'
    fi
}

start=$(uptime_seconds)

# This value is modified by the .rultor.yml script:
VERSION=0.0.0

echo "The 'judges-action' ${VERSION} is running"

auth_args=()
if [ -n "$(printenv "INPUT_GITHUB-TOKEN")" ]; then
    auth_args=(-H "Authorization: Bearer $(printenv "INPUT_GITHUB-TOKEN")")
fi
if [ "${SKIP_VERSION_CHECKING}" != 'true' ]; then
    resp=$(curl --silent --connect-timeout 5 --max-time 40 "${auth_args[@]}" -H "Accept: application/vnd.github.v3+json" https://api.github.com/repos/zerocracy/judges-action/releases/latest || true)
    latest=$(echo -n "$resp" | jq -Rrs "try (fromjson | .tag_name // empty) catch empty")
    if [ -z "${latest}" ]; then
        echo "!!! Could not fetch the latest version from GitHub."
        echo "!!! GitHub returned: "
        echo "$resp"
        echo "!!! Disabling version checking for the rest of the script."
        SKIP_VERSION_CHECKING=true
    elif [ "${latest}" != "${VERSION}" ]; then
        echo "!!! The latest version of the judges-action plugin available in"
        echo "!!! its GitHub repository is ${latest}: https://github.com/zerocracy/judges-action."
        echo "!!! However, you are using a different version: ${VERSION}."
        echo "!!! This will most likely lead to runtime issues and maybe even data corruption."
        echo "!!! It is strongly advised to upgrade."
    fi
fi

# Mask token values in CI logs before enabling bash tracing.
# Without these workflow commands, "set -x" emits the full command line
# including "--option=github_token=ghp_..." and "--token=ZRCY-..." into
# Actions logs, which are readable by anyone with read access to the repo.
if [ -n "$(printenv "INPUT_GITHUB-TOKEN")" ]; then
    echo "::add-mask::$(printenv "INPUT_GITHUB-TOKEN")"
fi
if [ -n "${INPUT_TOKEN}" ]; then
    echo "::add-mask::${INPUT_TOKEN}"
fi

enabled() {
    case "$1" in
        true|True|TRUE) return 0 ;;
        *) return 1 ;;
    esac
}

dry_run=$(printenv "INPUT_DRY-RUN" || true)
if enabled "${INPUT_VERBOSE}"; then
    set -x
fi

if [ -z "$1" ]; then
    SELF=$(dirname "$0")
else
    SELF=$1
fi

if [ -z "${JUDGES}" ]; then
    BUNDLE_GEMFILE="${SELF}/Gemfile"
    export BUNDLE_GEMFILE
    JUDGES='bundle exec judges'
fi

${JUDGES} --version

if [ -z "${GITHUB_WORKSPACE}" ]; then
    echo 'Probably you are running this Docker image not from GitHub Actions.'
    echo 'In order to do it right, do this:'
    echo '  docker build . -t judges-action'
    echo '  docker run -it --rm --entrypoint /bin/bash judges-action'
    exit 1
fi

name="$(basename -- "${INPUT_FACTBASE}")"
name="${name%.*}"
fb="$( [[ ${INPUT_FACTBASE} = /* ]] && echo "${INPUT_FACTBASE}" || echo "${GITHUB_WORKSPACE}/${INPUT_FACTBASE}" )"
mkdir -p "$(dirname "${fb}")"
fb=$(realpath "${fb}")
if [[ ! "${name}" =~ ^[a-z][a-z0-9-]{1,23}$ ]]; then
    echo "The base name (\"${name}\") of the factbase file doesn't match the expected pattern."
    echo "The file name is: \"${INPUT_FACTBASE}\""
    echo "A base name must only include lowercase English letters, numbers, and a dash,"
    echo "may start only with a letter, and may not be longer than 24 characters."
    exit 1
fi

if [ -z "${INPUT_TOKEN}" ] && ! enabled "${dry_run}"; then
    echo "The 'token' plugin parameter is not set."
    echo "We stop here, since all further operations will fail anyway."
    echo "By the way, if you want to run it in 'dry' mode,"
    echo "without any connections to the server, use 'dry-run: true'."
    exit 1
fi

sqlite=$(printenv "INPUT_SQLITE-CACHE" || true)
if [ -n "${sqlite}" ]; then
    sqlite=$(realpath "$( [[ ${sqlite} = /* ]] && echo "${sqlite}" || echo "${GITHUB_WORKSPACE}/${sqlite}" )")
    if [ "${sqlite}" = "${fb}" ] || [ "${sqlite}" -ef "${fb}" ]; then
        echo 'The SQLite cache and the factbase must use different files' >&2
        exit 1
    fi
fi

export GLI_DEBUG=true

cd "${SELF}"

declare -a gopts=(--echo)
if enabled "${INPUT_VERBOSE}"; then
    gopts+=('--verbose')
else
    echo "Since 'verbose' is not set to 'true', you will not see detailed logs"
fi

GITHUB_REPO_NAME="${GITHUB_REPOSITORY#"${GITHUB_REPOSITORY_OWNER}/"}"
VITALS_URL="https://${GITHUB_REPOSITORY_OWNER}.github.io/${GITHUB_REPO_NAME}/${name}-vitals.html"

declare -a options=()
while IFS= read -r o; do
    s="${o#"${o%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    if [ "${s}" = "" ]; then
        continue
    fi
    k="${s%%=*}"
    v=""
    if [[ "${s}" == *=* ]]; then
        v="=${s#*=}"
    fi
    if [[ "${k}" == vitals_url ]]; then
        VITALS_URL="${v#=}"
        continue
    fi
    options+=("--option=${k}${v}");
done <<< "${INPUT_OPTIONS}"
repositories_found=false
for opt in "${options[@]}"; do
    if [[ "${opt}" == "--option=repositories="* ]]; then
        repositories_found=true
        break
    fi
done
if [ "${repositories_found}" == "false" ]; then
    if [ -z "${INPUT_REPOSITORIES}" ]; then
        echo "The 'repositories' plugin parameter is not set, using current repository: ${GITHUB_REPOSITORY}"
        options+=("--option=repositories=${GITHUB_REPOSITORY}");
    else
        options+=("--option=repositories=${INPUT_REPOSITORIES}");
    fi
fi

job_name_found=false
for opt in "${options[@]}"; do
    if [[ "${opt}" == "--option=job_name="* ]]; then
        job_name_found=true
        break
    fi
done
if [ "${job_name_found}" == "false" ]; then
    options+=("--option=job_name=${name}")
fi

if [ -n "${GITHUB_RUN_ID}" ]; then
    options+=("--option=job_id=${GITHUB_RUN_ID}")
fi

options+=("--option=action_version=${VERSION}")
options+=("--option=vitals_url=${VITALS_URL}")
if enabled "$(printenv "INPUT_FAIL-FAST" || true)"; then
    options+=("--fail-fast");
    echo "Since 'fail-fast' is set to 'true', we will stop after the first failure"
else
    echo "Since 'fail-fast' is not set to 'true', we will run all judges even if some of them fail"
fi

declare -a trash=()
cleanup() {
    if ((${#trash[@]})); then
        rm -rf "${trash[@]}"
    fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if enabled "${dry_run}"; then
    if [ -f "${fb}" ]; then
        preview=$(mktemp)
        trash+=("${preview}")
        cat "${fb}" > "${preview}"
        fb="${preview}"
    fi
    ALL_JUDGES=$(mktemp -d)
    trash+=("${ALL_JUDGES}")
    options+=("--no-expect-judges")
    summary=off
    echo "We are in 'dry' mode; keeping the summary facts of the factbase intact"
else
    ALL_JUDGES=${SELF}/judges
    summary=add
fi

github_token_found=false
for opt in "${options[@]}"; do
    if [[ "${opt}" == "--option=github_token="* ]]; then
        github_token_found=true
        break
    fi
done
if [ "${github_token_found}" == "true" ]; then
    echo "The 'github_token' option is set, using it"
fi
if [ "${github_token_found}" == "false" ]; then
    if [ -z "$(printenv "INPUT_GITHUB-TOKEN")" ]; then
        echo "The 'github-token' plugin parameter is not set (\$INPUT_GITHUB-TOKEN is empty)"
    else
        echo "The 'github-token' plugin parameter is set, using it"
        options+=("--option=github_token=$(printenv "INPUT_GITHUB-TOKEN")");
        github_token_found=true
    fi
fi
if [ "${github_token_found}" == "false" ]; then
    echo "You have not provided a GitHub token via the 'github-token' option."
    echo "We stop here because all further processing will most likely fail."
    exit 1
fi

bots_found=false
for opt in "${options[@]}"; do
    if [[ "${opt}" == "--option=bots="* ]]; then
        bots_found=true
        break
    fi
done
if [ "${bots_found}" == "false" ]; then
    if [ -n "$(printenv "INPUT_BOTS")" ]; then
        echo "The 'bots' plugin parameter is set, using it"
        options+=("--option=bots=$(printenv "INPUT_BOTS")");
    fi
fi

cache_min_age=false
declare -a kept=()
for opt in "${options[@]}"; do
    if [[ "${opt}" == "--option=sqlite_cache_min_age=" ]]; then
        continue
    fi
    if [[ "${opt}" == "--option=sqlite_cache_min_age="* ]]; then
        cache_min_age=true
    fi
    kept+=("${opt}")
done
options=("${kept[@]}")
if [ "${cache_min_age}" == "false" ]; then
    options+=("--option=sqlite_cache_min_age=3600");
fi

cycles=${INPUT_CYCLES}
if [ -n "${cycles}" ]; then
    if ! [[ "${cycles}" =~ ^[1-9][0-9]*$ ]]; then
        echo "INPUT_CYCLES must be a positive integer, got: ${cycles}" >&2
        exit 1
    fi
else
    cycles=2
fi
echo "The total number of cycles to run is ${cycles}"

owner="${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}"
if enabled "${dry_run}"; then
    echo "We are in 'dry' mode; skipping 'pull'"
else
    ${JUDGES} "${gopts[@]}" pull \
        --timeout=0 \
        "--token=${INPUT_TOKEN}" \
        "--owner=${owner}" \
        "${name}" "${fb}"
    ${JUDGES} "${gopts[@]}" eval \
        "${fb}" \
        "\$fb.query(\"(eq what 'judges-summary')\").delete!"
fi

if [ -n "${sqlite}" ]; then
    options+=("--option=sqlite_cache=${sqlite}");
    echo "Using SQLite for HTTP caching: ${sqlite}"
    if ! enabled "${dry_run}"; then
        ${JUDGES} "${gopts[@]}" download \
            "--token=${INPUT_TOKEN}" \
            "--owner=${owner}" \
            "${name}" "${sqlite}"
    else
        echo "We are in 'dry' mode; skipping SQLite download"
    fi
else
    echo "SQLite is not used for HTTP caching because the sqlite-cache option is not set"
fi

timeout=${INPUT_TIMEOUT}
if [ -z "${timeout}" ]; then
    timeout=10
fi
if ! [[ "${timeout}" =~ ^[1-9][0-9]*$ ]]; then
    echo "INPUT_TIMEOUT must be a positive integer, got: ${timeout}" >&2
    exit 1
fi
timeout=$((timeout * 60))
echo "Each judge will spend up to ${timeout} seconds"

lifetime=${INPUT_LIFETIME}
if [ -z "${lifetime}" ]; then
    lifetime=15
fi
if ! [[ "${lifetime}" =~ ^[1-9][0-9]*$ ]]; then
    echo "INPUT_LIFETIME must be a positive integer, got: ${lifetime}" >&2
    exit 1
fi
lifetime=$((lifetime * 60))
echo "The update will run for up to ${lifetime} seconds"

pairs=$(mktemp)
churn_dir=$(mktemp -d)
churn="${churn_dir}/churn.txt"
trash+=("${pairs}" "${churn_dir}")
declare -a flags=()
for opt in "${options[@]}"; do
    if [[ "${opt}" == --option=github_token=* ]]; then
        printf '%s\n' "${opt#--option=}" >> "${pairs}"
    else
        flags+=("${opt}")
    fi
done

${JUDGES} "${gopts[@]}" --hello update \
    --no-log \
    --quiet \
    "--summary=${summary}" \
    --shuffle=github-events \
    --seed="${GITHUB_RUN_ID:-$$}" \
    --boost=github-events \
    --lifetime "${lifetime}" \
    --timeout "${timeout}" \
    --lib "${SELF}/lib" \
    --max-cycles "${cycles}" \
    --statistics \
    "--churn=${churn}" \
    "--options-file=${pairs}" \
    "${flags[@]}" \
    "${ALL_JUDGES}" \
    "${fb}"

if [ -e "${sqlite}" ] && ! enabled "${dry_run}"; then
    ${JUDGES} "${gopts[@]}" upload \
        "--token=${INPUT_TOKEN}" \
        "--owner=${owner}" \
        "${name}" "${sqlite}"
elif [ -e "${sqlite}" ]; then
    echo "We are in 'dry' mode; skipping SQLite upload"
else
    echo "SQLite is not used for HTTP caching because the sqlite-cache option is not set"
fi

if [ "${SKIP_VERSION_CHECKING}" != 'true' ]; then
    resp=$(curl --retry 5 --retry-delay 5 --retry-max-time 40 --connect-timeout 5 -sL "${auth_args[@]}" https://api.github.com/repos/zerocracy/judges-action/releases/latest || true)
    refreshed=$(echo -n "${resp}" | jq -Rrs "try (fromjson | .tag_name // empty) catch empty")
    latest=${refreshed:-${latest}}
    if [ "${latest}" == "${VERSION}" ]; then
        action_version=${VERSION}
    else
        action_version="${VERSION}!${latest}"
    fi
else
    action_version=${VERSION}
fi

if enabled "${dry_run}"; then
    echo "We are in 'dry' mode; skipping 'push'"
else
    ${JUDGES} "${gopts[@]}" push \
        --no-zip \
        --timeout=0 \
        "--owner=${owner}" \
        "--meta=workflow_url:${owner}${GITHUB_RUN_ATTEMPT:+/attempts/${GITHUB_RUN_ATTEMPT}}" \
        "--meta=churn:$(cat "${churn}")" \
        "--meta=vitals_url:${VITALS_URL}" \
        "--meta=duration:$(($(uptime_seconds) - start))" \
        "--meta=action_version:${action_version}" \
        "--token=${INPUT_TOKEN}" \
        "${name}" "${fb}"
fi

churn_val=$(cat "${churn}" 2>/dev/null || echo '0i/0d/0a')
fb_size=$(ruby -e "require 'factbase'; f=Factbase.new; f.import(File.binread(ARGV[0])); puts f.size" "$fb" 2>/dev/null || echo '0')

echo "judges-action ${action_version} did ${churn_val} to ${fb_size} facts"

if [ -n "${GITHUB_STEP_SUMMARY}" ]; then
    summary_has_text=false
    if [ -s "${GITHUB_STEP_SUMMARY}" ]; then
        summary_has_text=true
    fi
    {
        if [ "${summary_has_text}" = true ]; then
            printf '\n\n'
        fi
        echo "## zerocracy run"
        echo ""
        echo "| Metric | Value |"
        echo "|--------|-------|"
        echo "| Version | ${action_version} |"
        echo "| Churn | ${churn_val} |"
        echo "| Facts | ${fb_size} |"
        echo "| Duration | $(($(uptime_seconds) - start))s |"
        echo "| Owner | ${owner} |"
        echo "| Vitals | [View](<${VITALS_URL//|/%7C}>) |"
    } >> "${GITHUB_STEP_SUMMARY}" || echo "Failed to write the run report to ${GITHUB_STEP_SUMMARY} (non-critical)"
fi
