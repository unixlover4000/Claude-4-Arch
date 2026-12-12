#!/usr/bin/env bash
#
# Builds the package in a clean chroot (devtools), so the build can't read
# your home directory or anything you have installed. It still needs network
# access to download Anthropic's .deb and check its signature.
#
# Needs: sudo pacman -S devtools
# After a successful build it removes leftovers from older versions.
# Then install the result with: sudo pacman -U ./*.pkg.tar.zst

set -euo pipefail

command -v extra-x86_64-build >/dev/null \
  || { echo "Install devtools first: sudo pacman -S devtools" >&2; exit 1; }

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
extra-x86_64-build "$@"

# The build worked: remove leftovers from older versions (see clean.sh).
./scripts/clean.sh --yes
