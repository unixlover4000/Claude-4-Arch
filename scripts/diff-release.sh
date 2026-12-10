#!/usr/bin/env bash
#
# Usage: diff-release.sh OLD.deb NEW.deb
#
# Compares what two claude-desktop releases install, beyond their
# Depends fields: files added and removed, new setuid/setgid files, files in
# places that run code or change privileges (systemd, udev, polkit, sudoers,
# cron, autostart, ld.so, pam, ...), symlink and owner changes, and changes
# to the Debian maintainer scripts. The package build ignores those
# scripts, but a change in them is a signal worth reading.
#
# It lists file metadata only; it never runs anything from either .deb.
#
# Exit codes:
#   0  nothing needing review
#   1  error
#   4  something was flagged; read the report

set -Eeuo pipefail
trap 'exit 1' ERR

readonly FLAGGED_STATUS=4
readonly USAGE="usage: diff-release.sh OLD.deb NEW.deb"

# Paths where a new or changed file can run code or change privileges.
readonly SENSITIVE_PATHS='^(etc/|usr/lib/systemd/|lib/systemd/|usr/lib/udev/|usr/share/polkit-1/|usr/lib/tmpfiles\.d/|usr/lib/sysusers\.d/|usr/lib/modules-load\.d/|usr/lib/sysctl\.d/|usr/share/dbus-1/system|usr/share/dbus-1/system-services/|usr/lib/security/|usr/lib/pam\.d/)|(^|/)(sudoers|cron|autostart|profile\.d|ld\.so\.conf)'
readonly MAINTAINER_SCRIPTS=(preinst postinst prerm postrm)

WORKDIR="$(mktemp -d)"
trap 'rm -rf -- "$WORKDIR"' EXIT

die() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

# Prints the name of the ar member of DEB whose name starts with KIND.tar
# (data.tar.xz, control.tar.zst, ...).
member_name() {
  local deb="$1"
  local kind="$2"

  ar t "$deb" | awk -v kind="$kind" 'index($0, kind ".tar") == 1 { print; exit }'
}

# Writes the decompressed tar member KIND of DEB to stdout.
unpack_member() {
  local deb="$1"
  local kind="$2"
  local name

  name="$(member_name "$deb" "$kind")"
  [[ -n "$name" ]] || die "$deb has no $kind archive"
  case "$name" in
    *.xz) ar p "$deb" "$name" | xz -dc ;;
    *.zst) ar p "$deb" "$name" | zstd -dc ;;
    *.gz) ar p "$deb" "$name" | gzip -dc ;;
    *.tar) ar p "$deb" "$name" ;;
    *) die "$deb: unsupported archive format: $name" ;;
  esac
}

# Writes "PERMS OWNER PATH[ -> TARGET]" for each file in DEB's data archive,
# sorted. Sizes and dates are left out on purpose: they change every release.
manifest() {
  local deb="$1"

  unpack_member "$deb" data | tar -tvf - | awk '
    {
      name = $6
      for (i = 7; i <= NF; i++) name = name " " $i
      sub(/^\.\//, "", name)
      print $1, $2, name
    }' | LC_ALL=C sort -k3
}

# Extracts the control archive of DEB into DIR.
extract_control() {
  local deb="$1"
  local dir="$2"

  mkdir -p "$dir"
  unpack_member "$deb" control \
    | tar -xf - -C "$dir" --no-same-owner --no-same-permissions
}

# Prints a section TITLE and the lines on stdin. If there were any lines and
# FLAG is 1, also marks the report as flagged. The mark is a file, because
# section usually runs in a pipeline, whose subshell can't set variables.
section() {
  local title="$1"
  local flag="$2"
  local body

  body="$(cat)"
  if [[ -z "$body" ]]; then
    return
  fi
  printf '== %s\n%s\n\n' "$title" "$body"
  if [[ "$flag" == 1 ]]; then
    : > "$WORKDIR/flagged"
  fi
}

main() {
  local old_deb new_deb

  [[ $# -eq 2 ]] || die "$USAGE"
  old_deb="$1"
  new_deb="$2"
  [[ -r "$old_deb" && -r "$new_deb" ]] || die "Cannot read both files ($USAGE)"

  manifest "$old_deb" > "$WORKDIR/old.manifest"
  manifest "$new_deb" > "$WORKDIR/new.manifest"

  # Path-keyed views of each manifest, for comparing the same path.
  awk '{ p = $3; print p "\t" $0 }' "$WORKDIR/old.manifest" | LC_ALL=C sort -t$'\t' -k1,1 > "$WORKDIR/old.keyed"
  awk '{ p = $3; print p "\t" $0 }' "$WORKDIR/new.manifest" | LC_ALL=C sort -t$'\t' -k1,1 > "$WORKDIR/new.keyed"

  # Paths only in one release. For symlinks the path is the first word
  # after the owner; the "-> target" part is not part of the key.
  cut -f1 "$WORKDIR/old.keyed" > "$WORKDIR/old.paths"
  cut -f1 "$WORKDIR/new.keyed" > "$WORKDIR/new.paths"
  LC_ALL=C comm -13 "$WORKDIR/old.paths" "$WORKDIR/new.paths" > "$WORKDIR/added"
  LC_ALL=C comm -23 "$WORKDIR/old.paths" "$WORKDIR/new.paths" > "$WORKDIR/removed"

  # Lines (full manifest entries) that are new or differ from the old one.
  LC_ALL=C comm -13 <(cut -f2- "$WORKDIR/old.keyed" | LC_ALL=C sort) \
    <(cut -f2- "$WORKDIR/new.keyed" | LC_ALL=C sort) > "$WORKDIR/new.or.changed"

  # 1. New or changed setuid/setgid files: s or S in the user or group
  #    execute position of the permission string.
  awk '$1 ~ /^.{3}[sS]/ || $1 ~ /^.{6}[sS]/' "$WORKDIR/new.or.changed" \
    | section "setuid/setgid files that are new or changed" 1

  # 2. New or changed files in places that run code or change privileges.
  awk '{ print $3 }' "$WORKDIR/new.or.changed" | grep -E "$SENSITIVE_PATHS" \
    | section "files in privileged or auto-run locations that are new or changed" 1 || true

  # 3. Symlinks that are new or point somewhere else.
  grep -E '^l' "$WORKDIR/new.or.changed" \
    | section "symlinks that are new or changed" 1 || true

  # 4. Files whose owner changed (same path, different owner).
  LC_ALL=C join -t$'\t' -j1 "$WORKDIR/old.keyed" "$WORKDIR/new.keyed" \
    | awk -F'\t' '{ split($2, o, " "); split($3, n, " "); if (o[2] != n[2]) print $1 ": " o[2] " -> " n[2] }' \
    | section "files whose owner changed" 1

  # 5. Maintainer scripts: added, removed or changed.
  extract_control "$old_deb" "$WORKDIR/old.control"
  extract_control "$new_deb" "$WORKDIR/new.control"
  for script in "${MAINTAINER_SCRIPTS[@]}"; do
    if [[ -e "$WORKDIR/old.control/$script" || -e "$WORKDIR/new.control/$script" ]]; then
      diff -u --label "old/$script" --label "new/$script" \
        "$([[ -e $WORKDIR/old.control/$script ]] && echo "$WORKDIR/old.control/$script" || echo /dev/null)" \
        "$([[ -e $WORKDIR/new.control/$script ]] && echo "$WORKDIR/new.control/$script" || echo /dev/null)" \
        | section "maintainer script $script changed" 1 || true
    fi
  done

  # 6. Package metadata, ignoring the fields that change every release.
  diff -u --label old/control --label new/control \
    <(grep -vE '^(Version|Installed-Size):' "$WORKDIR/old.control/control") \
    <(grep -vE '^(Version|Installed-Size):' "$WORKDIR/new.control/control") \
    | section "control file changes" 0 || true

  # 7. Files added and removed, for the record (not flagged by themselves).
  section "files added ($(wc -l < "$WORKDIR/added"))" 0 < <(head -n 100 "$WORKDIR/added")
  section "files removed ($(wc -l < "$WORKDIR/removed"))" 0 < <(head -n 100 "$WORKDIR/removed")

  if [[ -e "$WORKDIR/flagged" ]]; then
    printf 'Flagged: review the sections above before bumping.\n'
    exit "$FLAGGED_STATUS"
  fi
  printf 'Nothing flagged.\n'
}

main "$@"
