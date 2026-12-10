#!/usr/bin/env bash
#
# Tests claude-desktop-sandboxed.sh with a stand-in program. Needs bwrap and
# working unprivileged user namespaces; skips itself if they aren't there.

set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fails=0

if ! command -v bwrap >/dev/null || ! bwrap --bind / / true 2>/dev/null; then
  echo "skip  bwrap is not usable here"
  exit 0
fi

mkdir -p "$T/home/.ssh" "$T/home/.config/gcloud" "$T/home/projects"
echo secret > "$T/home/.ssh/id_test"
echo secret > "$T/home/.config/gcloud/creds"
echo secret > "$T/home/.netrc"
echo ok > "$T/home/projects/file"
printf '.config/extra\n# comment\n' > "$T/home/.config/claude-desktop-sandbox.conf"
mkdir -p "$T/home/.config/extra"; echo secret > "$T/home/.config/extra/x"

run() { # SHELL-COMMAND: runs it inside the sandbox with HOME set to the fake home
  HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" CLAUDE_DESKTOP_BIN=/bin/sh \
    "$ROOT/claude-desktop-sandboxed.sh" -c "$1"
}

expect() { # NAME WANT-OUTPUT GOT-OUTPUT
  if [[ "$2" == "$3" ]]; then printf 'ok    %s\n' "$1"; else
    printf 'FAIL  %s (want "%s", got "%s")\n' "$1" "$2" "$3"; fails=$((fails + 1)); fi
}

expect "home .ssh is empty"        ""       "$(run "ls -A '$T/home/.ssh'")"
expect "home .config/gcloud is empty" ""      "$(run "ls -A '$T/home/.config/gcloud'")"
expect "home .netrc reads empty"    ""      "$(run "cat '$T/home/.netrc'")"
expect "path from the conf file is hidden" "" "$(run "ls -A '$T/home/.config/extra'")"
expect "other files are visible"   "ok"    "$(run "cat '$T/home/projects/file'")"
# shellcheck disable=SC2016  # the single quotes are intended: the inner shell expands it
expect "SSH_AUTH_SOCK is unset"    ""      "$(SSH_AUTH_SOCK=/tmp/x run 'printf %s "${SSH_AUTH_SOCK:-}"')"
expect "host files are untouched"  "secret" "$(cat "$T/home/.ssh/id_test")"

if (( fails )); then printf '\n%d test(s) failed\n' "$fails"; exit 1; fi
printf '\nall passed\n'
