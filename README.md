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

Builds leave logs and old packages behind. `./scripts/build-clean.sh` tidies up after itself; after a plain `makepkg`, run `./scripts/clean.sh` to preview and `./scripts/clean.sh --yes` to delete. It keeps the current package and amd64 `.deb`, and never touches tracked files.

## Auto-update (optional, off by default)

A daily workflow can open a pull request for each new release that passes all the checks. It never merges: you review and merge. Anything flagged becomes an issue instead.

It's a setting on the GitHub repo, not part of the code, so a fork or clone starts with it off. To turn it on for your copy:

1. Settings > Actions > General > Workflow permissions: tick "Allow GitHub Actions to create and approve pull requests".
2. Settings > Secrets and variables > Actions > Variables: add `AUTO_UPDATE` with the value `true` (or run `gh variable set AUTO_UPDATE --body true`).
3. Actions tab > auto-update > Run workflow, to test it once.

To turn it off, delete the variable. Details are at the top of `.github/workflows/auto-update.yml`.

## Limits

You still trust Anthropic, and the 235 MB app binary can't be audited here. 

Tests live in `tests/`.

## Credit

- [unixlover4000](https://github.com/unixlover4000)
- [diazkev314](https://github.com/diazkev314/claude-desktop-aur)
- Anthropic: Claude Desktop
