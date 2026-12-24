#!/usr/bin/env bash
# Build the hk command line from the inputs and run it.
# shellcheck source=scripts/lib.sh
source "$GITHUB_ACTION_PATH/scripts/lib.sh"

hk=$(state_get HK)
[ -n "$hk" ] || die "the install step did not record an hk binary"

cd "${INPUT_WORKING_DIRECTORY:-.}"
git rev-parse --git-dir >/dev/null 2>&1 ||
  die "working-directory '${INPUT_WORKING_DIRECTORY:-.}' is not inside a git repository; check out the repository first (actions/checkout)"

cmd=() extra=()
split_words cmd "$INPUT_COMMAND"
split_words extra "$INPUT_ARGS"

# A commit that exists here, or that can be fetched. Without it hk would
# compare against an empty tree and check every file, which looks like a pass
# of the changed-files mode while doing something else.
ensure_commit() {
  local ref=$1
  if git rev-parse --verify --quiet "$ref^{commit}"; then
    return 0
  fi
  local depth=()
  if [ "$(git rev-parse --is-shallow-repository)" = true ]; then
    depth=(--depth=1)
  fi
  echo "Fetching $ref from origin" >&2
  with_token "$INPUT_TOKEN" git fetch --quiet --no-tags ${depth[@]+"${depth[@]}"} origin "$ref" >&2 ||
    die "could not fetch base '$ref' from origin; check it out with actions/checkout (fetch-depth: 0) or set 'base'"
  # A branch fetched by name lands in FETCH_HEAD, not under its own name.
  git rev-parse --verify --quiet "$ref^{commit}" ||
    git rev-parse --verify --quiet "FETCH_HEAD^{commit}" ||
    die "fetched '$ref' but it does not name a commit"
}

selection=()
case "$INPUT_FILES" in
  all) selection=(--all) ;;
  none) ;;
  changed)
    base=$INPUT_BASE
    if [ -z "$base" ] || [[ "$base" =~ ^0+$ ]]; then
      # A push that created a branch has an all-zero `before`, and a
      # workflow_dispatch has none at all: there is no "changed since".
      notice "no base commit to compare with (event '${GITHUB_EVENT_NAME:-unknown}'), so checking all files"
      selection=(--all)
    else
      base_sha=$(ensure_commit "$base")
      echo "Checking files changed between $base_sha and HEAD"
      selection=(--from-ref "$base_sha" --to-ref HEAD)
    fi
    ;;
esac

annotations=false annotation_flags=()
hk_help=$("$hk" "${cmd[0]}" --help 2>/dev/null) || true
case "$INPUT_GITHUB_ANNOTATIONS" in
  false)
    # hk releases that have this flag annotate by themselves in GitHub Actions.
    if [[ "$hk_help" == *--no-github-annotations* ]]; then
      annotation_flags=(--no-github-annotations)
    fi
    ;;
  true | auto)
    if [[ "$hk_help" == *--github-annotations* ]]; then
      annotations=true
      annotation_flags=(--github-annotations)
    elif [ "$INPUT_GITHUB_ANNOTATIONS" = true ]; then
      die "hk $(hk_version_of "$hk") has no --github-annotations flag; use a newer hk or set github-annotations: auto"
    else
      warn "hk $(hk_version_of "$hk") has no --github-annotations flag, so findings appear only in the log. Use a newer hk to get annotations and a job summary"
    fi
    ;;
esac

reports=()
abs() {
  case "$1" in
    /* | [A-Za-z]:[\\/]*) native_path "$1" ;;
    *) native_path "$PWD/$1" ;;
  esac
}
# hk resolves a relative report path from the repository root, not from
# working-directory, so pass it the same absolute path the output names.
if [ -n "$INPUT_SARIF" ]; then
  sarif=$(abs "$INPUT_SARIF")
  reports+=(--sarif "$sarif")
  output sarif "$sarif"
fi
if [ -n "$INPUT_JUNIT_XML" ]; then
  junit=$(abs "$INPUT_JUNIT_XML")
  reports+=(--junit-xml "$junit")
  output junit-xml "$junit"
fi
reports+=(${annotation_flags[@]+"${annotation_flags[@]}"})
output github-annotations "$annotations"

full=("$hk" "${cmd[@]}" ${selection[@]+"${selection[@]}"} ${extra[@]+"${extra[@]}"} ${reports[@]+"${reports[@]}"})
printf '+ hk'
printf ' %q' "${full[@]:1}"
printf '\n'

set +e
"${full[@]}"
code=$?
set -e

output exit-code "$code"
if [ "$code" -ne 0 ] && [ "$(bool fail-on-error "$INPUT_FAIL_ON_ERROR")" = true ]; then
  exit "$code"
fi
exit 0
