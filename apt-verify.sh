#!/usr/bin/env bash
#
# Shared checks for Anthropic's signed apt repository. Sourced by
# scripts/check-update.sh and verify-deb.sh; not run on its own.
#
# The caller defines die() and sets WORKDIR (a scratch directory) and
# KEYFILE (Anthropic's signing key). Nothing from the repository is used
# before prepare_release has verified its signature.

REPO_URL="${REPO_URL:-https://downloads.claude.ai/claude-desktop/apt/stable}"

# Primary key fingerprint of Anthropic's apt signing key, as published in
# Anthropic's Claude Desktop for Linux install docs. The key file is only
# accepted if it contains exactly this one primary key.
EXPECTED_FPR="${CLAUDE_APT_FPR:-31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE}"

RELEASE_EPOCH=""

# Fails unless the gpg --status-fd output STATUS shows a good signature
# made by the pinned key (as the primary key or one of its subkeys).
check_signature_status() {
  local status="$1"

  if grep -Eq '^\[GNUPG:\] (BADSIG|ERRSIG|EXPKEYSIG|REVKEYSIG|NO_PUBKEY)' <<< "$status"; then
    die "Signature check failed: $(grep -E '^\[GNUPG:\] (BADSIG|ERRSIG|EXPKEYSIG|REVKEYSIG|NO_PUBKEY)' <<< "$status" | head -n 1)"
  fi
  # VALIDSIG fields: 3 = signing key, 12 = its primary key.
  awk -v fpr="$EXPECTED_FPR" '
    $1 == "[GNUPG:]" && $2 == "VALIDSIG" && $12 == fpr { ok = 1 }
    END { exit !ok }
  ' <<< "$status" \
    || die "No valid signature from the pinned key ($EXPECTED_FPR)"
}

# Downloads the repo's Release metadata into $WORKDIR/Release and verifies
# it against the pinned key. Must run in the main shell, not a subshell,
# because it sets GNUPGHOME for the later gpg calls.
prepare_release() {
  local primaries
  local status

  [[ -r "$KEYFILE" ]] || die "Signing key not found: $KEYFILE
Download it, check the fingerprint, then save it there:
  curl -fsSLo claude-desktop-archive-keyring.pgp https://downloads.claude.ai/claude-desktop/key.asc
  gpg --show-keys claude-desktop-archive-keyring.pgp   # must show $EXPECTED_FPR"

  # One primary key, exactly the pinned one: the first fpr record after
  # each pub record is that primary key's fingerprint.
  primaries="$(gpg --batch --show-keys --with-colons "$KEYFILE" 2>/dev/null \
    | awk -F: '$1 == "pub" { p = 1; next } p && $1 == "fpr" { print $10; p = 0 }')" \
    || die "Could not read the key file $KEYFILE"
  [[ "$primaries" == "$EXPECTED_FPR" ]] \
    || die "$KEYFILE does not contain exactly the pinned key. Expected $EXPECTED_FPR, got: ${primaries:-nothing}"

  # A private keyring holding only the pinned key.
  GNUPGHOME="$WORKDIR/gnupg"
  export GNUPGHOME
  mkdir -m 700 "$GNUPGHOME"
  gpg --batch --quiet --import "$KEYFILE" 2>/dev/null \
    || die "Could not import $KEYFILE"

  # Prefer InRelease (signed and readable in one file); fall back to a
  # detached Release.gpg. The signed text is only used after the status
  # lines confirm the signature.
  if curl -fsSL -o "$WORKDIR/InRelease" "${REPO_URL}/dists/stable/InRelease" 2>/dev/null; then
    status="$(gpg --batch --status-fd 1 --output "$WORKDIR/Release" \
      --decrypt "$WORKDIR/InRelease" 2>/dev/null)" || true
  else
    curl -fsSL -o "$WORKDIR/Release" "${REPO_URL}/dists/stable/Release" \
      || die "Could not download InRelease or Release"
    curl -fsSL -o "$WORKDIR/Release.gpg" "${REPO_URL}/dists/stable/Release.gpg" \
      || die "Could not download InRelease or Release.gpg"
    status="$(gpg --batch --status-fd 1 \
      --verify "$WORKDIR/Release.gpg" "$WORKDIR/Release" 2>/dev/null)" || true
  fi
  check_signature_status "$status"
}

# Fails unless the downloaded Packages FILE for ARCHITECTURE matches the
# SHA256 listed in the signed Release.
verify_index_hash() {
  local architecture="$1"
  local file="$2"
  local path="main/binary-${architecture}/Packages"
  local expected
  local actual

  expected="$(awk -v path="$path" '
    /^SHA256:/ { in_sha = 1; next }
    /^[^ ]/ { in_sha = 0 }
    in_sha && $3 == path { print $1; exit }
  ' "$WORKDIR/Release")"
  [[ "$expected" =~ ^[0-9a-f]{64}$ ]] \
    || die "The signed Release has no SHA256 for $path"
  actual="$(sha256sum -- "$file")"
  actual="${actual%% *}"
  [[ "$actual" == "$expected" ]] \
    || die "$path does not match the signed Release (expected $expected, got $actual)"
}

# Reads an apt Packages index on stdin and prints the value of FIELD
# (e.g. Depends) for VERSION. A version without FIELD prints nothing
# and exits 0. Exits 1 with a reason on stderr if VERSION is not in the
# index, or if FIELD wraps onto a continuation line, which this parser
# does not support.
package_field() {
  local version="$1"
  local field="$2"

  awk -v RS= -v FS='\n' -v version="$version" -v field="$field" '
    {
      is_target = 0
      for (i = 1; i <= NF; i++) {
        if ($i == "Version: " version) {
          is_target = 1
          break
        }
      }
      if (!is_target) {
        next
      }

      found = 1
      for (i = 1; i <= NF; i++) {
        if (index($i, field ": ") != 1) {
          continue
        }
        if ($(i + 1) ~ /^[ \t]/) {
          printf "%s of %s wraps onto a continuation line\n", field, version > "/dev/stderr"
          wrapped = 1
        } else {
          print substr($i, length(field) + 3)
        }
      }
    }
    END {
      if (!found) {
        printf "Version %s is not in the index\n", version > "/dev/stderr"
      }
      exit !found || wrapped
    }
  '
}

# Checks the signed Release's dates, and sets RELEASE_EPOCH to its Date.
# Refuses a Release past its Valid-Until, or older than the date saved in
# STATE_FILE (the last release accepted), so an old but validly signed
# index can't be replayed to roll you back.
check_release_freshness() {
  local state_file="${1:-}"
  local date_line
  local valid_until
  local last

  date_line="$(awk -F': ' '$1 == "Date" { print $2; exit }' "$WORKDIR/Release")"
  valid_until="$(awk -F': ' '$1 == "Valid-Until" { print $2; exit }' "$WORKDIR/Release")"

  if [[ -n "$valid_until" ]]; then
    local until_epoch
    until_epoch="$(date -d "$valid_until" +%s)" \
      || die "Cannot read Valid-Until: $valid_until"
    (( until_epoch >= $(date +%s) )) \
      || die "The signed Release expired on $valid_until"
  fi

  if [[ -z "$date_line" ]]; then
    printf 'Warning: the signed Release has no Date, so rollback protection is off\n' >&2
    return
  fi
  RELEASE_EPOCH="$(date -d "$date_line" +%s)" \
    || die "Cannot read the Release Date: $date_line"

  if [[ -n "$state_file" && -r "$state_file" ]]; then
    last="$(< "$state_file")"
    [[ "$last" =~ ^[0-9]+$ ]] || die "Bad date in $state_file"
    (( RELEASE_EPOCH >= last )) \
      || die "The signed Release ($date_line) is older than the last one accepted: possible rollback"
  fi
}
