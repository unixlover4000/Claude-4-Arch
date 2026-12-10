#!/usr/bin/env bash
#
# Tests the signature checks in scripts/check-update.sh against a fake apt
# repo signed with a throwaway key. Needs gpg. Network is not used.

set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT

fails=0
export GNUPGHOME="$T/gnupg-test"
mkdir -m 700 "$GNUPGHOME"

new_key() { # NAME: creates a signing key, prints its fingerprint
  gpg --batch --quiet --passphrase '' --quick-generate-key "$1 <$1@test.invalid>" ed25519 sign never 2>/dev/null
  gpg --batch --with-colons --fingerprint "$1@test.invalid" | awk -F: '$1 == "fpr" { print $10; exit }'
}

FPR="$(new_key good)"
OTHER_FPR="$(new_key other)"
gpg --batch --armor --export good@test.invalid > "$T/good.asc"
gpg --batch --armor --export other@test.invalid > "$T/other.asc"

# A fake repo whose newest release has the same dependencies as the repo's
# current version, so a verified run exits 0.
CURRENT="$(awk '$1 == "pkgver" { print $3; exit }' "$ROOT/.SRCINFO")"
build_repo() { # DIR SIGNER
  local dir="$1" signer="$2" arch sum
  for arch in amd64 arm64; do
    mkdir -p "$dir/dists/stable/main/binary-$arch"
    printf 'Package: claude-desktop\nVersion: %s\nDepends: libc6\nSHA256: %s\n\nPackage: claude-desktop\nVersion: 99.0.0\nDepends: libc6\nSHA256: %s\n' \
      "$CURRENT" "$(printf a | sha256sum | cut -d' ' -f1)" "$(printf b | sha256sum | cut -d' ' -f1)" \
      > "$dir/dists/stable/main/binary-$arch/Packages"
  done
  {
    printf 'Origin: test\nSuite: stable\n'
    [[ -z "${REL_DATE:-}" ]] || printf 'Date: %s\n' "$REL_DATE"
    [[ -z "${VALID_UNTIL:-}" ]] || printf 'Valid-Until: %s\n' "$VALID_UNTIL"
    printf 'SHA256:\n'
    for arch in amd64 arm64; do
      f="$dir/dists/stable/main/binary-$arch/Packages"
      sum="$(sha256sum "$f" | cut -d' ' -f1)"
      printf ' %s %s main/binary-%s/Packages\n' "$sum" "$(stat -c %s "$f")" "$arch"
    done
  } > "$dir/dists/stable/Release"
  gpg --batch --yes --local-user "$signer@test.invalid" --clearsign \
    -o "$dir/dists/stable/InRelease" "$dir/dists/stable/Release" 2>/dev/null
}

run() { # DIR KEY FPR -> prints exit code
  local code=0
  REPO_URL="file://$1" KEYFILE="$2" CLAUDE_APT_FPR="$3" STATE_FILE="${STATE:-$T/no-state}" \
    "$ROOT/scripts/check-update.sh" > "$T/out" 2> "$T/err" || code=$?
  echo "$code"
}

expect() { # NAME WANT-CODE GOT-CODE [STDERR-PATTERN]
  if [[ "$2" == "$3" ]] && { [[ -z "${4:-}" ]] || grep -Eq -- "$4" "$T/err"; }; then
    printf 'ok    %s\n' "$1"
  else
    printf 'FAIL  %s (want exit %s and /%s/, got exit %s)\n' "$1" "$2" "${4:-}" "$3"
    sed 's/^/        /' "$T/err"
    fails=$((fails + 1))
  fi
}

build_repo "$T/repo" good
expect "valid signature, new release" 0 "$(run "$T/repo" "$T/good.asc" "$FPR")"

cp -r "$T/repo" "$T/tampered"
printf 'x' >> "$T/tampered/dists/stable/main/binary-amd64/Packages"
expect "tampered Packages file" 1 "$(run "$T/tampered" "$T/good.asc" "$FPR")" "does not match the signed Release"

build_repo "$T/wrongsigner" other
expect "signed by a different key" 1 "$(run "$T/wrongsigner" "$T/good.asc" "$FPR")" "ERRSIG|NO_PUBKEY|No valid signature"

expect "key file has the wrong fingerprint" 1 "$(run "$T/repo" "$T/other.asc" "$FPR")" "does not contain exactly the pinned key"
expect "pinned fingerprint mismatch" 1 "$(run "$T/repo" "$T/good.asc" "$OTHER_FPR")" "does not contain exactly the pinned key"
expect "key file missing" 1 "$(run "$T/repo" "$T/nope.asc" "$FPR")" "Signing key not found"

cp -r "$T/repo" "$T/unsigned"
cp "$T/unsigned/dists/stable/Release" "$T/unsigned/dists/stable/InRelease"
expect "InRelease is not signed" 1 "$(run "$T/unsigned" "$T/good.asc" "$FPR")" "No valid signature"

cp -r "$T/repo" "$T/detached"
rm "$T/detached/dists/stable/InRelease"
gpg --batch --yes --local-user good@test.invalid --detach-sign \
  -o "$T/detached/dists/stable/Release.gpg" "$T/detached/dists/stable/Release" 2>/dev/null
expect "detached Release.gpg fallback" 0 "$(run "$T/detached" "$T/good.asc" "$FPR")"

cp -r "$T/repo" "$T/downgrade"
sed -i 's/^Version: 99.0.0/Version: 0.0.1/' "$T/downgrade/dists/stable/main/binary-"*/Packages
expect "Packages edited to hide a newer version" 1 "$(run "$T/downgrade" "$T/good.asc" "$FPR")" "does not match the signed Release"

# --- rollback protection ------------------------------------------------
REL_DATE="Thu, 10 Dec 2026 12:00:00 UTC" build_repo "$T/dated" good
expect "dated Release, no saved state" 0 "$(run "$T/dated" "$T/good.asc" "$FPR")"

date -d "Fri, 11 Dec 2026 12:00:00 UTC" +%s > "$T/newer-state"
STATE="$T/newer-state" expect "Release older than the last accepted" 1 \
  "$(STATE="$T/newer-state" run "$T/dated" "$T/good.asc" "$FPR")" "possible rollback"

date -d "Wed, 09 Dec 2026 12:00:00 UTC" +%s > "$T/older-state"
expect "Release newer than the last accepted" 0 "$(STATE="$T/older-state" run "$T/dated" "$T/good.asc" "$FPR")"

REL_DATE="Thu, 10 Dec 2020 12:00:00 UTC" VALID_UNTIL="Fri, 11 Dec 2020 12:00:00 UTC" build_repo "$T/expired" good
expect "Release past Valid-Until" 1 "$(run "$T/expired" "$T/good.asc" "$FPR")" "expired"

code=0
REPO_URL="file://$T/dated" KEYFILE="$T/good.asc" CLAUDE_APT_FPR="$FPR" STATE_FILE="$T/recorded" \
  "$ROOT/scripts/check-update.sh" --record > "$T/out" 2> "$T/err" || code=$?
want="$(date -d "Thu, 10 Dec 2026 12:00:00 UTC" +%s)"
if [[ "$code" == 0 && "$(cat "$T/recorded" 2>/dev/null)" == "$want" ]]; then
  echo "ok    --record saves the Release date"
else
  echo "FAIL  --record saves the Release date"; sed 's/^/        /' "$T/err"; fails=$((fails + 1))
fi

# --- build-time check of the .deb ---------------------------------------
vd() { # DEB VERSION
  local code=0
  REPO_URL="file://$T/repo" CLAUDE_APT_FPR="$FPR" \
    "$ROOT/verify-deb.sh" "$1" amd64 "$2" "$T/good.asc" > "$T/out" 2> "$T/err" || code=$?
  echo "$code"
}
printf b > "$T/good.deb"
printf c > "$T/bad.deb"
expect "verify-deb: file matches the signed index" 0 "$(vd "$T/good.deb" 99.0.0)"
expect "verify-deb: file does not match" 1 "$(vd "$T/bad.deb" 99.0.0)" "does not match Anthropic"
expect "verify-deb: version not in the index" 1 "$(vd "$T/good.deb" 1.2.3)" "not in Anthropic"

if (( fails )); then
  printf '\n%d test(s) failed\n' "$fails"
  exit 1
fi
printf '\nall passed\n'
