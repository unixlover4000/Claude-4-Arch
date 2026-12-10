# Claude-4-Arch

An Arch Linux package for [Claude Desktop](https://claude.com/download), built from Anthropic's official Linux `.deb` and checked against Anthropic's signed apt repository. Unofficial: not affiliated with Anthropic.

This is a personal fork of [diazkev314/claude-desktop-aur](https://github.com/diazkev314/claude-desktop-aur). It keeps that packaging and changes how updates and trust work: nothing updates or publishes itself, and every download is verified before anything is built.

## What's different from upstream

| | Upstream | This fork |
|---|---|---|
| Updates | Automatic, published to the AUR by a bot | Manual: the daily check only opens an issue |
| Apt index | Trusted over HTTPS | Verified against Anthropic's pinned signing key |
| `.deb` at build time | Checked against PKGBUILD checksums | Also checked against the signed index (`prepare()`) |
| Rollback | Not checked | Refuses an older or expired signed index |
| Release review | Dependency fields only | Plus a content diff: setuid files, privileged paths, symlinks, install scripts |
| Build | `makepkg` | Optional clean-chroot build |
| CI actions | Tags | Pinned to commit SHAs |

## Install

```sh
git clone https://github.com/unixlover4000/Claude-4-Arch.git
cd Claude-4-Arch
./scripts/build-clean.sh        # clean chroot; needs: sudo pacman -S devtools
# or: makepkg -si
sudo pacman -U ./claude-desktop-*.pkg.tar.zst
```

The build needs network access to `downloads.claude.ai`. It fails if the `.deb` doesn't match Anthropic's signed index.

Read `PKGBUILD`, `claude-desktop.sh` and the scripts before you build. That's the point of a fork.

## Run

- `claude-desktop`: the app. On Wayland it uses the native backend. Extra flags go in `~/.config/claude-desktop-flags.conf`.
- `claude-desktop-sandboxed`: the same app under bubblewrap, with `~/.ssh`, `~/.gnupg`, cloud-CLI credentials, browser profiles and shell history hidden. Add paths in `~/.config/claude-desktop-sandbox.conf`.

The sandbox launcher is a speed bump, not a security boundary. The app keeps your network, D-Bus session and the rest of your home directory. It's also lightly tested with the real app: if it won't start, use `claude-desktop`.

## Updating

A daily GitHub Actions job runs `scripts/check-update.sh` and opens an issue when Anthropic publishes a new release. It never edits the repo.

1. `./scripts/check-update.sh` verifies the signed index and prints a newer version, if there is one. On a fresh clone, run `./scripts/check-update.sh --record` once to save the rollback baseline.
2. Download the old and new `.deb` files and run `./scripts/diff-release.sh old.deb new.deb`. Exit code 4 means something was flagged; read the report.
3. `./scripts/check-update.sh --apply` writes the new version, checksums and rollback date.
4. Rebuild and install.

If you edit a local file (`*.sh` or the key), refresh its checksum with `updpkgsums` and regenerate `.SRCINFO` with `makepkg --printsrcinfo > .SRCINFO`. CI checks that `.SRCINFO` is current.

## Trust model

- **Pinned key.** `claude-desktop-archive-keyring.pgp` is Anthropic's apt signing key. The scripts accept it only if it contains exactly one primary key with fingerprint `31DD DE24 DDFA B679 F42D 7BD2 BAA9 29FF 1A7E CACE`, the value in Anthropic's Linux install docs. Check it against that page yourself.
- **Signed index.** `Release` (or `InRelease`) must carry a valid signature from that key. Each `Packages` file must match its hash.
- **The `.deb`.** `verify-deb.sh` checks the download against the signed index. `makepkg` separately checks the PKGBUILD's sha256 sums. Both must agree.
- **Rollback.** An index older than the last one accepted, or past `Valid-Until`, is refused.

## Limits

- You still trust Anthropic. The 235 MB app binary can't be audited here; the diff tool only catches changes in what gets installed and where.
- The packaging layer is only as safe as this repository and your GitHub account. Use 2FA.
- Updates are manual. Act on the release issues so you don't run a stale Electron.

## Repository

| File | Purpose |
|---|---|
| `PKGBUILD`, `.SRCINFO` | The package |
| `claude-desktop.sh`, `claude-desktop-sandboxed.sh` | Launchers |
| `apt-verify.sh`, `verify-deb.sh` | Signature and `.deb` checks, used at build time |
| `scripts/check-update.sh` | Finds new releases (verified), applies updates |
| `scripts/diff-release.sh` | Compares what two releases install |
| `scripts/build-clean.sh` | Clean-chroot build |
| `tests/` | Tests for the signature checks, the diff tool and the sandbox |
| `.github/workflows/` | Build and lint on every push; daily update check |

Tests: `tests/verify-signature.sh`, `tests/diff-release.sh`, `tests/sandbox.sh`.

## Credit

Packaging by [diazkev314](https://github.com/diazkev314/claude-desktop-aur). Claude Desktop belongs to Anthropic.
