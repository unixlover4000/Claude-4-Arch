# claude-desktop (personal fork)

Personal fork of [diazkev314/claude-desktop-aur](https://github.com/diazkev314/claude-desktop-aur), an Arch Linux package for [Claude Desktop](https://claude.com/download). Not affiliated with Anthropic or with the upstream packager.

The package takes Anthropic's official Debian `.deb` and installs it the Arch way: dependencies translated to Arch names, a Wayland-aware launcher, and the path fixes Cowork needs on Arch.

## Differences from upstream

- No automation. The GitHub Actions workflow that auto-bumps versions and publishes to the AUR has been removed. Nothing here changes unless I change it.
- The version and checksums in `PKGBUILD` are pinned. I bump them by hand after reviewing.

## Build and install

```sh
makepkg -si
```

For a cleaner build, use a clean chroot (`extra-x86_64-build` from `devtools`).

## Bumping to a new release

1. `./scripts/check-update.sh` prints a newer version if one exists. It only reads from Anthropic's apt index. It writes nothing unless `--apply` is passed.
2. Download the new `.deb` yourself and check its sha256 against Anthropic's signed apt metadata, not just against the number in a diff.
3. Review the changes to dependencies and to `claude-desktop.sh`.
4. Update `pkgver`, the checksums and `.SRCINFO` (`makepkg --printsrcinfo > .SRCINFO`), then build.

## Files

- `PKGBUILD`, `.SRCINFO`, `claude-desktop.sh`: the package.
- `scripts/check-update.sh`: finds new releases and compares dependencies.
