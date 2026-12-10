# Claude-4-Arch

Arch Linux package for [Claude Desktop](https://claude.com/download), built from Anthropic's official Linux `.deb`. Unofficial, not affiliated with Anthropic.

A hardened fork of [diazkev314/claude-desktop-aur](https://github.com/diazkev314/claude-desktop-aur):

- **Nothing updates or publishes itself.** A daily check opens an issue when a new release appears; you decide when to bump.
- **Everything is verified.** The build fails unless the `.deb` matches Anthropic's signed apt index, checked against their pinned signing key (`31DD DE24 DDFA B679 F42D 7BD2 BAA9 29FF 1A7E CACE`, from [their docs](https://code.claude.com/docs/en/desktop-linux)). Older or expired indexes are refused.
- **Releases get reviewed.** `diff-release.sh` flags new setuid files, privileged paths, symlinks and install-script changes.

## Install

```sh
git clone https://github.com/unixlover4000/Claude-4-Arch.git
cd Claude-4-Arch
makepkg -si
```

For a cleaner build, run `./scripts/build-clean.sh` (needs `devtools`), then `sudo pacman -U ./claude-desktop-*.pkg.tar.zst`. The build needs network access to `downloads.claude.ai`. Read the PKGBUILD and scripts first.

## Run

- `claude-desktop`: the app.
- `claude-desktop-sandboxed`: the same app with `~/.ssh`, `~/.gnupg`, cloud credentials and browser profiles hidden (bubblewrap). It's not a security boundary and is lightly tested; if it won't start, use `claude-desktop`.

## Update

```sh
./scripts/check-update.sh --record                     # once, on a fresh clone
./scripts/check-update.sh                              # is there a new release?
./scripts/diff-release.sh old.deb new.deb              # review it (exit 4 = read the report)
./scripts/check-update.sh --apply && makepkg -si       # apply and rebuild
```

If you edit a local file, run `updpkgsums` and `makepkg --printsrcinfo > .SRCINFO`.

## Limits

You still trust Anthropic, and the 235 MB app binary can't be audited here. The packaging is only as safe as this repo. Updates are manual, so act on the release issues.

Tests live in `tests/`.

## Credit

- [unixlover4000](https://github.com/unixlover4000): this fork
- [diazkev314](https://github.com/diazkev314/claude-desktop-aur): the original packaging
- Anthropic: Claude Desktop
