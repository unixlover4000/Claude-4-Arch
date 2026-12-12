#!/usr/bin/env bash
#
# Tests scripts/clean.sh in a throwaway git repo. No network.

set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fails=0

mkdir -p "$T/repo/scripts" && cd "$T/repo"
git init -q . && git config user.email t@t.invalid && git config user.name t
cp "$ROOT/scripts/clean.sh" scripts/
printf 'pkgbase = claude-desktop\n\tpkgver = 2.0\n' > .SRCINFO
echo keep > PKGBUILD
git add -A && git commit -qm init

mk() { printf x > "$1"; }
mk claude-desktop_1.0_amd64.deb;  mk claude-desktop_1.0_arm64.deb
mk claude-desktop_2.0_amd64.deb;  mk claude-desktop_2.0_arm64.deb
mk claude-desktop-1.0-1-x86_64.pkg.tar.zst; mk claude-desktop-2.0-1-x86_64.pkg.tar.zst
mk build.log; mk claude-desktop-2.0-1-x86_64-prepare.log
mkdir src pkg; mk src/a; mk pkg/b
mk claude-desktop-1.0-1-x86_64.pkg.tar.zst-namcap.log   # matches both the log and the package pattern
mk notes.txt                                  # unrelated: must survive
mk claude-desktop_9.9_amd64.deb; git add -f claude-desktop_9.9_amd64.deb; git commit -qm tracked  # tracked: must survive

exists() { [[ -e "$1" ]]; }
check() { # NAME CONDITION...
  local name="$1"; shift
  if "$@"; then printf 'ok    %s\n' "$name"; else printf 'FAIL  %s\n' "$name"; fails=$((fails + 1)); fi
}

./scripts/clean.sh > "$T/out"
check "dry run deletes nothing" exists claude-desktop_1.0_amd64.deb
check "dry run lists the old .deb" grep -q 'would remove  claude-desktop_1.0_amd64.deb' "$T/out"

./scripts/clean.sh --yes > "$T/out" 2>&1
check "old amd64 .deb removed"    bash -c '! [[ -e claude-desktop_1.0_amd64.deb ]]'
check "old arm64 .deb removed"    bash -c '! [[ -e claude-desktop_1.0_arm64.deb ]]'
check "old package removed"       bash -c '! [[ -e claude-desktop-1.0-1-x86_64.pkg.tar.zst ]]'
check "logs removed"              bash -c '! [[ -e build.log || -e claude-desktop-2.0-1-x86_64-prepare.log ]]'
check "src/ and pkg/ removed"     bash -c '! [[ -e src || -e pkg ]]'
# shellcheck disable=SC2016  # single quotes are intended: the inner shell expands them
check "each item is listed once" bash -c '[[ $(grep -c "x86_64.pkg.tar.zst-namcap.log" "$0") -eq 1 ]]' "$T/out"
check "current package kept"      exists claude-desktop-2.0-1-x86_64.pkg.tar.zst
check "current amd64 .deb kept"   exists claude-desktop_2.0_amd64.deb
check "current arm64 .deb removed" bash -c '! [[ -e claude-desktop_2.0_arm64.deb ]]'
check "unrelated file kept"       exists notes.txt
check "tracked file kept"         exists claude-desktop_9.9_amd64.deb

./scripts/clean.sh --yes --all > /dev/null
check "--all removes the current ones" bash -c '! [[ -e claude-desktop_2.0_amd64.deb || -e claude-desktop-2.0-1-x86_64.pkg.tar.zst ]]'
check "--all still keeps tracked files" exists claude-desktop_9.9_amd64.deb
check "nothing left to clean" bash -c './scripts/clean.sh | grep -q "Nothing to clean"'

if (( fails )); then printf '\n%d test(s) failed\n' "$fails"; exit 1; fi
printf '\nall passed\n'
