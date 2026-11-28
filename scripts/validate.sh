#!/usr/bin/env bash
# Check every input before anything is downloaded or run, so a typo fails in
# a second with a message naming the input, not halfway through a check.
# shellcheck source=scripts/lib.sh
source "$GITHUB_ACTION_PATH/scripts/lib.sh"

install=$(bool install "$INPUT_INSTALL")
bool mise "$INPUT_MISE" >/dev/null
bool verify-attestation "$INPUT_VERIFY_ATTESTATION" >/dev/null
bool fail-on-error "$INPUT_FAIL_ON_ERROR" >/dev/null

if [ "$install" = true ]; then
  [ -n "$INPUT_VERSION" ] ||
    die "input 'version' is required, for example 'version: 2.14.0'. There is no default, so a new hk release (and its new rules) reaches your CI only when you change this line"
fi
if [ -n "$INPUT_VERSION" ]; then
  [[ "$INPUT_VERSION" =~ ^v?[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
    die "input 'version' must be an exact release such as '2.14.0', got '$INPUT_VERSION'"
fi

command_words=()
split_words command_words "$INPUT_COMMAND"
case "${command_words[0]:-}" in
  check | fix)
    [ "${#command_words[@]}" -eq 1 ] || die "input 'command' takes no arguments after '${command_words[0]}'; put flags in 'args'"
    ;;
  run)
    [ "${#command_words[@]}" -eq 2 ] && [[ "${command_words[1]}" != -* ]] ||
      die "input 'command' must name one hook after 'run', such as 'run pre-commit'; put flags in 'args'"
    ;;
  *) die "input 'command' must be 'check', 'fix' or 'run <hook>', got '$INPUT_COMMAND'" ;;
esac

case "$INPUT_FILES" in
  all | changed | none) ;;
  *) die "input 'files' must be 'all', 'changed' or 'none', got '$INPUT_FILES'" ;;
esac

case "$INPUT_GITHUB_ANNOTATIONS" in
  auto | true | false) ;;
  *) die "input 'github-annotations' must be 'auto', 'true' or 'false', got '$INPUT_GITHUB_ANNOTATIONS'" ;;
esac

[ -d "${INPUT_WORKING_DIRECTORY:-.}" ] || die "working-directory '$INPUT_WORKING_DIRECTORY' does not exist"
