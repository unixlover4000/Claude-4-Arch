# claude-desktop

Personal fork of [diazkev314/claude-desktop-aur](https://github.com/diazkev314/claude-desktop-aur): an Arch package that repackages Anthropic's official Claude Desktop `.deb`. Not affiliated with Anthropic.

Versions and checksums are pinned and bumped by hand. CI builds, lints and runs the tests; the daily check only opens an issue.

```sh
makepkg -si
```

## One-time setup

The update check verifies Anthropic's signed apt index. Save their key into the repo and confirm the fingerprint yourself:

```sh
curl -fsSLo keys/claude-desktop-archive-keyring.asc https://downloads.claude.ai/claude-desktop/key.asc
gpg --show-keys keys/claude-desktop-archive-keyring.asc   # 31DD DE24 DDFA B679 F42D 7BD2 BAA9 29FF 1A7E CACE
```

The scripts refuse any key that isn't exactly that fingerprint, which comes from Anthropic's Linux install docs.

## Bumping

1. `./scripts/check-update.sh` verifies the signed index and prints a newer version if there is one.
2. Compare the old and new `.deb` files: `./scripts/diff-release.sh old.deb new.deb`. Exit 4 means read the report.
3. Edit `pkgver` and the sums (`./scripts/check-update.sh --apply` does it after verification), then `makepkg -si`.

`./tests/verify-signature.sh` and `./tests/diff-release.sh` test the scripts.
