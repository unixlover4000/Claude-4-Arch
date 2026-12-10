#!/usr/bin/env bash
#
# Usage: verify-deb.sh DEB ARCH VERSION KEYFILE
#
# Checks that DEB (the downloaded claude-desktop package for ARCH, amd64 or
# arm64) is the file Anthropic's signed apt index lists for VERSION. Run
# from the PKGBUILD's prepare(), so a wrong hash in the PKGBUILD can't get
# a package built: the PKGBUILD's sha256sums and Anthropic's signed index
# must both agree with the file.
#
# Needs network access to downloads.claude.ai. Fails if it can't get it.

set -Eeuo pipefail
trap 'exit 1' ERR

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR=""
trap '[[ -z "$WORKDIR" ]] || rm -rf -- "$WORKDIR"' EXIT

die() {
  printf 'verify-deb: %s\n' "$*" >&2
  exit 1
}

[[ $# -eq 4 ]] || die "usage: verify-deb.sh DEB ARCH VERSION KEYFILE"
deb="$1"
arch="$2"
version="$3"
KEYFILE="$4"
[[ "$arch" == amd64 || "$arch" == arm64 ]] || die "unknown architecture: $arch"
[[ -r "$deb" ]] || die "cannot read $deb"

# shellcheck source=apt-verify.sh
source "$HERE/apt-verify.sh"

WORKDIR="$(mktemp -d)"
prepare_release
check_release_freshness ""

index="$WORKDIR/Packages.$arch"
curl -fsSL -o "$index" "${REPO_URL}/dists/stable/main/binary-${arch}/Packages"
verify_index_hash "$arch" "$index"

expected="$(package_field "$version" SHA256 < "$index")" \
  || die "version $version is not in Anthropic's signed index"
[[ "$expected" =~ ^[0-9a-f]{64}$ ]] || die "no valid SHA256 for $version in the signed index"
actual="$(sha256sum -- "$deb")"
actual="${actual%% *}"
[[ "$actual" == "$expected" ]] \
  || die "$deb does not match Anthropic's signed index (expected $expected, got $actual)"

printf 'verify-deb: %s matches the signed index (%s)\n' "${deb##*/}" "$expected" >&2
