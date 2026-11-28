# Shared helpers, sourced by every step script. Not executable on its own.
# shellcheck shell=bash

set -euo pipefail

# Everything this action writes lives under one directory, so the run step can
# find what the install step left.
HK_ACTION_DIR="${RUNNER_TEMP:?RUNNER_TEMP is not set; this script runs inside GitHub Actions}/hk-action"
HK_ACTION_STATE="$HK_ACTION_DIR/state"
mkdir -p "$HK_ACTION_DIR"

# Workflow commands go to stderr: the runner reads them from both streams, and
# stderr stays visible when a function's stdout is captured.
die() {
  echo "::error title=hk-action::$*" >&2
  exit 1
}

warn() {
  echo "::warning title=hk-action::$*" >&2
}

notice() {
  echo "::notice title=hk-action::$*" >&2
}

# Parse a boolean input strictly. A typo like `ture` silently meaning false
# would switch something off without anyone noticing.
bool() {
  local name=$1 value=$2
  case "$value" in
    true | True | TRUE) echo true ;;
    false | False | FALSE) echo false ;;
    *) die "input '$name' must be 'true' or 'false', got '$value'" ;;
  esac
}

output() {
  echo "$1=$2" >>"${GITHUB_OUTPUT:?}"
}

state_set() {
  local key=$1 value=$2
  touch "$HK_ACTION_STATE"
  grep -v "^${key}=" "$HK_ACTION_STATE" >"$HK_ACTION_STATE.tmp" || true
  printf '%s=%s\n' "$key" "$value" >>"$HK_ACTION_STATE.tmp"
  mv "$HK_ACTION_STATE.tmp" "$HK_ACTION_STATE"
}

state_get() {
  local key=$1
  [ -f "$HK_ACTION_STATE" ] || return 0
  sed -n "s/^${key}=//p" "$HK_ACTION_STATE" | tail -n1
}

# Split $2 on any whitespace, newlines included, into the array named $1, so
# an input written as a YAML block scalar keeps every line.
split_words() {
  # shellcheck disable=SC2034
  IFS=$' \t\n' read -r -d '' -a "$1" <<<"$2" || true
}

# A path other programs on the runner can open. On Windows, Git Bash paths
# such as /d/a/x become D:/a/x, which Node actions and Windows tools accept.
native_path() {
  if command -v cygpath >/dev/null 2>&1; then
    cygpath -m "$1"
  else
    echo "$1"
  fi
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    # Read from stdin: given a path with a backslash (any Windows path),
    # sha256sum escapes the line and prefixes the hash with a backslash.
    sha256sum <"$1" | awk '{print $1}'
  else
    shasum -a 256 <"$1" | awk '{print $1}'
  fi
}

# `hk 2.14.0` -> `2.14.0`
hk_version_of() {
  "$1" --version | awk '{print $2}' | tr -d '\r'
}

basic_auth() {
  printf 'x-access-token:%s' "$1" | base64 | tr -d '\n'
}

# Credentials for one git invocation, passed through the environment rather
# than written to .git/config. The empty first value resets an extraheader
# actions/checkout may already have configured, so git sends one header.
with_token() {
  local token=$1
  shift
  if [ -z "$token" ]; then
    GIT_TERMINAL_PROMPT=0 "$@"
    return
  fi
  echo "::add-mask::$(basic_auth "$token")"
  local server=${GITHUB_SERVER_URL:-https://github.com}
  GIT_TERMINAL_PROMPT=0 \
    GIT_CONFIG_COUNT=2 \
    GIT_CONFIG_KEY_0="http.${server}/.extraheader" \
    GIT_CONFIG_VALUE_0="" \
    GIT_CONFIG_KEY_1="http.${server}/.extraheader" \
    GIT_CONFIG_VALUE_1="AUTHORIZATION: basic $(basic_auth "$token")" \
    "$@"
}
