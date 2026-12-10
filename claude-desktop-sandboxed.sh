#!/bin/bash
# Runs Claude Desktop under bubblewrap with credential files and folders
# hidden from it: the app sees an empty ~/.ssh, ~/.gnupg, ~/.aws and so on.
#
# This is a speed bump, not a security boundary. The app can still use your
# network, your D-Bus session, your X11/Wayland display and everything else
# in your home directory that isn't listed. It limits what stray or
# malicious code running inside the app can read by accident or by
# default; it won't stop something written to escape.
#
# Add your own paths (relative to your home, one per line, '#' for comments)
# to $XDG_CONFIG_HOME/claude-desktop-sandbox.conf (default
# ~/.config/claude-desktop-sandbox.conf).
#
# Set CLAUDE_SANDBOX_DRY_RUN=1 to print the bwrap command instead of
# running it.
set -euo pipefail

target="${CLAUDE_DESKTOP_BIN:-/usr/bin/claude-desktop}"
home="${HOME:?HOME is not set}"
conf="${XDG_CONFIG_HOME:-$home/.config}/claude-desktop-sandbox.conf"

# Relative to $HOME. Missing ones are skipped.
hide=(
  .ssh .gnupg .aws .azure .kube .docker .netrc .git-credentials .npmrc .pypirc
  .password-store .local/share/keyrings .local/share/chezmoi
  .config/gcloud .config/gh .config/rclone .config/sops .config/1Password
  .config/Bitwarden .config/keepassxc .config/pass
  .mozilla .config/google-chrome .config/chromium .config/BraveSoftware
  .config/microsoft-edge .config/vivaldi .var/app/org.mozilla.firefox
  .bash_history .zsh_history .histfile
)

if [[ -r $conf ]]; then
  while IFS= read -r line || [[ -n $line ]]; do
    line="${line%%#*}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -n $line ]] && hide+=("$line")
  done <"$conf"
fi

args=(--bind / / --dev-bind /dev /dev --die-with-parent --new-session
  --unsetenv SSH_AUTH_SOCK --unsetenv GPG_AGENT_INFO)

for rel in "${hide[@]}"; do
  case $rel in
    /* | *..*) printf 'claude-desktop-sandboxed: ignoring %s (must be inside home)\n' "$rel" >&2; continue ;;
  esac
  path="$home/$rel"
  if [[ -d $path ]]; then
    args+=(--tmpfs "$path")
  elif [[ -e $path ]]; then
    args+=(--ro-bind /dev/null "$path")
  fi
done

# The gpg-agent socket directory.
if [[ -n ${XDG_RUNTIME_DIR:-} && -d $XDG_RUNTIME_DIR/gnupg ]]; then
  args+=(--tmpfs "$XDG_RUNTIME_DIR/gnupg")
fi

if [[ -n ${CLAUDE_SANDBOX_DRY_RUN:-} ]]; then
  printf '%q ' bwrap "${args[@]}" -- "$target" "$@"
  printf '\n'
  exit 0
fi

exec bwrap "${args[@]}" -- "$target" "$@"
