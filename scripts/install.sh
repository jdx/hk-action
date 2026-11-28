#!/usr/bin/env bash
# Install hk from its GitHub release, or find the one already on PATH.
# shellcheck source=scripts/lib.sh
source "$GITHUB_ACTION_PATH/scripts/lib.sh"

HK_REPO=jdx/hk
# The workflow that builds and attests hk's release assets. An attestation
# signed by any other workflow, even in jdx/hk, is not accepted.
HK_SIGNER_WORKFLOW=jdx/hk/.github/workflows/release.yml

target_for_runner() {
  local arch os
  case "${RUNNER_ARCH:-}" in
    X64) arch=x86_64 ;;
    ARM64) arch=aarch64 ;;
    *) die "no hk release build for runner architecture '${RUNNER_ARCH:-unknown}'" ;;
  esac
  case "${RUNNER_OS:-}" in
    Linux)
      # The musl build is static, so it also runs in containers without glibc.
      if ldd --version 2>&1 | grep -qi 'gnu\|glibc'; then
        os=unknown-linux-gnu
      else
        os=unknown-linux-musl
      fi
      ;;
    macOS)
      [ "$arch" = aarch64 ] ||
        die "hk publishes no Intel macOS build; use an Apple Silicon runner such as macos-latest, or install hk another way and set install: false"
      os=apple-darwin
      ;;
    Windows) os=pc-windows-msvc ;;
    *) die "no hk release build for runner OS '${RUNNER_OS:-unknown}'" ;;
  esac
  echo "$arch-$os"
}

# The SHA-256 GitHub recorded for the asset when it was uploaded, from the
# release API. This catches a corrupted or swapped download; the attestation
# below is what ties the asset to hk's release workflow.
expected_digest() {
  local version=$1 asset=$2 json
  command -v jq >/dev/null 2>&1 || die "jq is needed to read the release's checksums and is not on PATH"
  local auth=()
  [ -z "${INPUT_TOKEN:-}" ] || auth=(-H "Authorization: Bearer $INPUT_TOKEN")
  json=$(curl --proto '=https' --tlsv1.2 -fsSL --retry 3 ${auth[@]+"${auth[@]}"} \
    -H "Accept: application/vnd.github+json" \
    "https://api.github.com/repos/$HK_REPO/releases/tags/v$version") ||
    die "could not read release v$version of $HK_REPO; check that it exists at https://github.com/$HK_REPO/releases"
  jq -r --arg name "$asset" '[.assets[] | select(.name == $name) | .digest // empty] | if length == 1 then .[0] else "" end' <<<"$json"
}

verify_attestation() {
  local file=$1
  command -v gh >/dev/null 2>&1 ||
    die "verify-attestation needs the GitHub CLI (gh), which is not on PATH. Install it, or set verify-attestation: false to rely on the checksum alone"
  echo "Verifying the build provenance of $(basename "$file")"
  GH_TOKEN="$INPUT_TOKEN" gh attestation verify "$file" \
    --repo "$HK_REPO" \
    --signer-workflow "$HK_SIGNER_WORKFLOW" >/dev/null ||
    die "$(basename "$file") has no valid attestation from $HK_SIGNER_WORKFLOW. Releases older than the attestations cannot be verified; set verify-attestation: false to install one anyway"
}

install_hk() {
  local version=${INPUT_VERSION#v}
  local target asset ext exe dir
  target=$(target_for_runner)
  case "$target" in
    *windows*) ext=zip exe=hk.exe ;;
    *) ext=tar.gz exe=hk ;;
  esac
  asset="hk-$target.$ext"
  dir="$HK_ACTION_DIR/hk-$version-$target"
  local verify
  verify=$(bool verify-attestation "$INPUT_VERIFY_ATTESTATION")

  # An earlier step in this job may have installed this version. Reuse it
  # only if it was checked at least as strictly as this step asks: a copy
  # installed with verify-attestation: false is downloaded and verified again.
  if [ -x "$dir/$exe" ] && [ "$verify" = true ] && [ ! -f "$dir/.attested" ]; then
    echo "hk $version was installed here without an attestation check; downloading it again to verify it"
    rm -rf "${dir:?}"
  fi

  if [ ! -x "$dir/$exe" ]; then
    local tmp url want got
    tmp=$(mktemp -d "$HK_ACTION_DIR/download.XXXXXX")
    url="https://github.com/$HK_REPO/releases/download/v$version/$asset"
    echo "Downloading $url"
    curl --proto '=https' --tlsv1.2 -fsSL --retry 3 -o "$tmp/$asset" "$url" ||
      die "could not download $asset for hk $version; check that release v$version exists at https://github.com/$HK_REPO/releases"

    want=$(expected_digest "$version" "$asset")
    [[ "$want" =~ ^sha256:[0-9a-f]{64}$ ]] || die "release v$version lists no single sha256 digest for $asset"
    got="sha256:$(sha256_of "$tmp/$asset")"
    [ "$got" = "$want" ] || die "checksum mismatch for $asset: got $got, the release lists $want"

    [ "$verify" = false ] || verify_attestation "$tmp/$asset"

    mkdir -p "$tmp/x"
    if [ "$ext" = zip ]; then
      if command -v unzip >/dev/null 2>&1; then
        unzip -q "$tmp/$asset" "$exe" -d "$tmp/x"
      else
        7z x -y -o"$tmp/x" "$tmp/$asset" "$exe" >/dev/null
      fi
    else
      tar -xzf "$tmp/$asset" -C "$tmp/x" "$exe"
    fi
    [ -f "$tmp/x/$exe" ] || die "$asset does not contain $exe at its root"
    mkdir -p "$dir"
    install -m 0755 "$tmp/x/$exe" "$dir/$exe"
    [ "$verify" = false ] || : >"$dir/.attested"
    rm -rf "$tmp"
  fi

  local reported
  reported=$(hk_version_of "$dir/$exe")
  [ "$reported" = "$version" ] || die "downloaded hk reports version '$reported', expected '$version'"
  echo "$dir" >>"${GITHUB_PATH:?}"
  state_set HK "$dir/$exe"
  echo "Installed hk $version ($target) to $dir"
}

use_existing_hk() {
  local found reported
  found=$(command -v hk) || die "install is false but no hk is on PATH; install it first (for example with jdx/mise-action) or set install: true"
  # A relative PATH entry would point elsewhere once run.sh enters
  # working-directory.
  found="$(cd "$(dirname "$found")" && pwd)/$(basename "$found")"
  reported=$(hk_version_of "$found")
  if [ -n "${INPUT_VERSION:-}" ] && [ "$reported" != "${INPUT_VERSION#v}" ]; then
    die "hk on PATH ($found) is version '$reported', but input 'version' asks for '${INPUT_VERSION#v}'"
  fi
  state_set HK "$found"
  echo "Using $found (hk $reported)"
}

if [ "$(bool install "$INPUT_INSTALL")" = true ]; then
  install_hk
else
  use_existing_hk
fi

hk=$(state_get HK)
output path "$(native_path "$hk")"
output version "$(hk_version_of "$hk")"
