# Option 1: one script that does everything

`claude-flatpak.sh` downloads, verifies, and repackages. It needs internet.

> Only for Claude Desktop (an Electron app), not just any `.deb`.

When using the app: it only works on Wayland, and Cowork will not work. Other
setups may not keep you signed in; in my experience on Fedora Workstation and
Bazzite, it does.

## Requirements

- x86_64 or aarch64 Linux with a **Wayland** session.
- Free space in your home folder: it takes more than 1 GB while working.
- A regular user. **Do not use `sudo`** to run the script.

## 1. Install dependencies

Fedora:

```bash
sudo dnf install flatpak curl gnupg2 binutils tar xz zstd file
```

Ubuntu or Debian:

```bash
sudo apt update
sudo apt install flatpak curl gnupg binutils tar xz-utils zstd file
```

Arch:

```bash
sudo pacman -S --needed flatpak curl gnupg binutils tar xz zstd file
```

openSUSE:

```bash
sudo zypper install flatpak curl gpg2 binutils tar xz zstd file
```

If you just installed Flatpak for the first time, log out and back in so that
apps show up in the menu.

## 2. Create the Flatpak

From the folder where you want the result:

```bash
./claude-flatpak.sh
```

If you get "permission denied": `chmod +x claude-flatpak.sh`. If the file for the
latest version already exists, it does nothing; `--force` rebuilds it.

## 3. Install, open, update, and remove

```bash
flatpak install --user ./Claude-VERSION-ARCH.flatpak  # install or update
flatpak run local.personal.ClaudeDesktop              # open (or use the menu)
flatpak uninstall --user local.personal.ClaudeDesktop # remove (--delete-data erases data)
```

To update, run the script again and install the new file. Your settings are kept
as long as you do not delete them. Details, and the `flatpak update` alternative:
[main README](../README.md#updating).

> Installing this file **requires internet**, even if the runtime is already
> installed, because it is created with `--runtime-repo`. To install offline, use
> [option 2](../option-2-manual/README.md).

## How it generates the `.flatpak`

The numbers match the comments in the script.

**0. Setup.** `set -euo pipefail` stops everything on any error. It defines the
download address, the key fingerprint, and the `PERMISSIONS` list. It works in a
temporary folder that is deleted on exit.

**1. Download and verify.** It downloads `key.asc`, `Release`, `Release.gpg`, and
`Packages`. Using a temporary keyring, `gpg` checks that `Release` is signed with
the key whose fingerprint is pinned. `Release` gives the checksum of `Packages`,
and `Packages` gives the checksum of the `.deb`. If anything does not match, it
stops.

**2. Extract.** `ar x` opens the `.deb` and `tar` pulls out the files. Then it
looks for `app.asar` and the executable.

**3. Electron base app.** It downloads it from Flathub into a temporary install
(`FLATPAK_USER_DIR`), without touching your Flatpaks.

**4. Assemble and package.** It copies the base and the app, writes `metadata`
and the launcher, and adapts the `.desktop` file and icon. `build-finish` applies
the permissions, `build-export` stores the app in a local repository, and
`build-bundle` creates the file.

## Common problems

- **"'X' is missing"**: install the dependencies above.
- **Signature or checksum error**: do not continue. Try again later.
- **"the .deb layout changed"**: Anthropic changed the package and the script
  needs adjusting.
- **The window does not open**: check that `echo $XDG_SESSION_TYPE` says
  `wayland`.
