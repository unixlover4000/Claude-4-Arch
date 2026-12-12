#!/usr/bin/env bash
#
# Usage: clean.sh [--yes] [--all]
#
# Removes build leftovers from the repo folder: packages and .deb files from
# older versions, build and namcap logs, and makepkg's src/ and pkg/ folders.
# By default it only lists what it would delete; pass --yes to delete.
#
# It keeps the current version's package (so you can reinstall it) and its
# amd64 .deb (the "old" side of the next diff-release.sh). --all removes
# those too. It never touches files tracked by git, and only looks at the top
# of the repo folder.

set -Eeuo pipefail
trap 'exit 1' ERR

readonly USAGE="usage: clean.sh [--yes] [--all]"

die() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

yes=0
all=0
for arg in "$@"; do
  case "$arg" in
    --yes) yes=1 ;;
    --all) all=1 ;;
    *) die "Unknown option: $arg ($USAGE)" ;;
  esac
done

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "Not inside a git checkout"

version="$(awk '$1 == "pkgver" { print $3; exit }' .SRCINFO)"
[[ -n "$version" ]] || die "No pkgver found in .SRCINFO"

targets=()
shopt -s nullglob

for f in ./*.log; do
  targets+=("$f")
done

for f in ./claude-desktop_*.deb ./claude-desktop-*.pkg.tar.*; do
  # Logs named after a package (…pkg.tar.zst-namcap.log) are already listed.
  [[ $f == *.log ]] && continue
  keep=0
  if (( !all )); then
    case "$f" in
      "./claude-desktop_${version}_amd64.deb") keep=1 ;;
      "./claude-desktop-${version}-"*.pkg.tar.*) keep=1 ;;
    esac
  fi
  (( keep )) || targets+=("$f")
done

for d in ./src ./pkg; do
  if [[ -d "$d" && ! -L "$d" ]]; then
    targets+=("$d")
  fi
done

removed=0
bytes=0
declare -A seen=()
for t in "${targets[@]}"; do
  # Each item once, and only if it's still there.
  [[ -z "${seen[$t]:-}" ]] || continue
  seen[$t]=1
  [[ -e "$t" || -L "$t" ]] || continue
  # Never remove anything git tracks.
  if [[ -n "$(git ls-files -- "$t")" ]]; then
    printf 'skip (tracked): %s\n' "$t" >&2
    continue
  fi
  size="$(du -sb -- "$t" | cut -f1)"
  bytes=$((bytes + size))
  removed=$((removed + 1))
  if (( yes )); then
    rm -rf -- "$t"
    printf 'removed  %s\n' "${t#./}"
  else
    printf 'would remove  %s\n' "${t#./}"
  fi
done

mib=$((bytes / 1024 / 1024))
if (( removed == 0 )); then
  echo "Nothing to clean."
elif (( yes )); then
  printf 'Freed about %d MiB (%d items). Kept the %s package and amd64 .deb.\n' "$mib" "$removed" "$version"
else
  printf '\nWould free about %d MiB (%d items). Run with --yes to delete.\n' "$mib" "$removed"
fi
