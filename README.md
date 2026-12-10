# claude-desktop

Personal fork of [diazkev314/claude-desktop-aur](https://github.com/diazkev314/claude-desktop-aur): an Arch package that repackages Anthropic's official Claude Desktop `.deb`. Not affiliated with Anthropic.

Versions and checksums are pinned and bumped by hand. CI builds, lints and tests; the daily check only opens an issue.

## Build

```sh
./scripts/build-clean.sh        # clean chroot (needs devtools), or:
makepkg -si                     # plain build
```

The build fetches Anthropic's signed apt index and fails unless the `.deb` matches it (`verify-deb.sh`, run from `prepare()`). It needs network access.

## Run

`claude-desktop` runs the app. `claude-desktop-sandboxed` runs it under bubblewrap with `~/.ssh`, `~/.gnupg`, cloud CLI credentials and browser profiles hidden. It's a speed bump, not a boundary; see the header of `claude-desktop-sandboxed.sh`. Add paths in `~/.config/claude-desktop-sandbox.conf`.

## Updating

1. `./scripts/check-update.sh` verifies the signed index (pinned key `31DD DE24 DDFA B679 F42D 7BD2 BAA9 29FF 1A7E CACE`) and prints a newer version if there is one. First run on a new clone: `./scripts/check-update.sh --record`.
2. Download the old and new `.deb`, then `./scripts/diff-release.sh old.deb new.deb`. Exit 4 means read the report.
3. `./scripts/check-update.sh --apply` writes the version, checksums and rollback date.
4. If you edit a local file (`*.sh`, the key), refresh its checksum with `updpkgsums` and regenerate `.SRCINFO` with `makepkg --printsrcinfo > .SRCINFO`.

Tests: `tests/verify-signature.sh`, `tests/diff-release.sh`, `tests/sandbox.sh`.
