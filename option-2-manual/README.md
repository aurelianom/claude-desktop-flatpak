# Option 2: step by step, also offline

Each step is a short script that you can read, run, and check on its own. It
starts from the `.deb` you already have.

> Only for Claude Desktop (an Electron app), not just any `.deb`.

When using the app: it only works on Wayland, and Cowork will not work. Other
setups may not keep you signed in; in my experience on Fedora Workstation and
Bazzite, it does.

## What you need to work offline

| Needed | Where it comes from |
|---|---|
| The Claude Desktop `.deb` | You have it |
| System tools (flatpak, gpg, etc.) | You install them beforehand |
| Electron base app (to build) | `prepare-offline.sh` |
| Runtime and graphics driver (to install and open) | `prepare-offline.sh` |
| Key and signed index (to verify the `.deb`) | `prepare-offline.sh` |

**The freshly extracted repository does not include the base app or the
runtime.** You have to run `prepare-offline.sh` **once with internet**. After
that, the folder works offline.

## Execute permissions

The scripts are already executable and `tar` preserves that. If you see
"permission denied" (for example, after copying them to a FAT-formatted USB
drive), run this inside `option-2-manual/`:

```bash
chmod +x check-dependencies.sh prepare-offline.sh [1-5]-*.sh
```

`config.sh` does not need it: the other scripts only load it.

## 1. Install dependencies (while you have internet)

On the computer that prepares the files **and** on the one that will work
offline:

| Distribution | Command |
|---|---|
| Fedora | `sudo dnf install flatpak curl gnupg2 binutils tar xz zstd file` |
| Ubuntu, Debian | `sudo apt install flatpak curl gnupg binutils tar xz-utils zstd file` |
| Arch | `sudo pacman -S --needed flatpak curl gnupg binutils tar xz zstd file` |
| openSUSE | `sudo zypper install flatpak curl gpg2 binutils tar xz zstd file` |

Check that nothing is missing:

```bash
./check-dependencies.sh
```

If the offline computer can never connect, install those packages from your
distribution's installation media, or download them on another computer with
**the same distribution and version** that does not have them yet
(`sudo apt install --download-only ...` or `sudo dnf install --downloadonly ...`).

## 2. Prepare the offline files (with internet, once)

On a computer with the same architecture as the target:

```bash
./prepare-offline.sh              # if you already have the .deb
./prepare-offline.sh --with-deb   # or also download the latest .deb
```

Everything is saved in `vendor/`. Your Flatpaks are not touched: it uses a
temporary install.

The saved index must list your `.deb`'s version. If in doubt, use `--with-deb`.

## 3. Take it to the offline computer

Compress the entire repository folder (this preserves permissions):

```bash
tar -czf claude-offline.tar.gz claude-desktop-flatpak-en   # from the parent folder
tar -xzf claude-offline.tar.gz                             # on the target computer
```

## 4. Build and install (offline)

Inside `option-2-manual/`:

```bash
./1-verify.sh /path/to/claude-desktop.deb
./2-extract.sh
./3-assemble.sh
./4-package.sh
./5-install.sh ./Claude-VERSION-ARCH.flatpak
flatpak run local.personal.ClaudeDesktop
```

Intermediate files stay in `work/` so you can inspect them. You can delete that
folder when you are done. Offline, Flatpak may show warnings such as
`Could not update extra metadata`; if the step finishes, they do not matter.

## How the `.flatpak` is generated

### Step 1: verify (`1-verify.sh`)

It checks the chain **fingerprint → signature → index → list → `.deb`**:

```bash
gpg --import vendor/key.asc
gpg --verify vendor/Release.gpg vendor/Release   # signed by Anthropic?
sha256sum vendor/Packages                        # must appear in Release
sha256sum claude-desktop.deb                     # must appear in Packages
```

The script also requires the signature to match the fingerprint pinned in
`config.sh`; check that too if you do it by hand. If the index has expired, it
only warns. With `--no-verify` the check is skipped, at your own risk.

### Step 2: extract (`2-extract.sh`)

```bash
ar x claude.deb          # produces control.tar.* and data.tar.*
tar -xf data.tar.*       # the app's files
```

Nothing from the package is run.

### Step 3: assemble (`3-assemble.sh`)

It builds a folder with two things: `metadata` (name and runtime) and `files/`
(what the app will see as `/app`).

1. Locates the app (`app.asar`) and its executable.
2. Unpacks the Electron base app, which includes `zypak`, into `files/`.
3. Copies the app to `files/lib/claude` and removes setuid/setgid bits.
4. Creates `files/bin/claude-desktop`, which opens the app with `zypak` on
   Wayland.
5. Adapts the `.desktop` file and the icon.
6. Applies the permissions: `flatpak build-finish ... work/build`.

The permissions are in `config.sh`, in the `PERMISSIONS` list.

### Step 4: package (`4-package.sh`)

```bash
flatpak build-export REPO work/build stable
flatpak build-bundle REPO Claude.flatpak local.personal.ClaudeDesktop stable
```

`--runtime-repo` is **not** used here. A bundle created with that option (as in
option 1) will not install offline, even if the runtime is already installed.

### Step 5: install (`5-install.sh`)

If the runtime is missing, it installs it from `vendor/runtime-usb` with
`--sideload-repo`. Offline, Flatpak does not add the graphics driver on its own,
so it is requested explicitly. Then it installs your `.flatpak`.

## Update and remove

For a new version, prepare the offline files again (with internet) and repeat the
steps. Installing over the old version keeps your data. Details about your
settings, and the `flatpak update` alternative:
[main README](../README.md#updating).

```bash
flatpak uninstall --user local.personal.ClaudeDesktop
```

## Common problems

- **"offline files are missing"**: run `prepare-offline.sh` with internet.
- **"this .deb is not in the signed index"**: prepare the offline files again, or
  use `--with-deb`.
- **"already installed"**: you already have that same version. Uninstall it first
  if you want to reinstall it.
- **NVIDIA card with the proprietary driver**: you also need its
  `org.freedesktop.Platform.GL.nvidia-VERSION` extension (branch `1.4`). On the
  target, `flatpak --gl-drivers` shows the version; add that reference to the
  `REFS` list in `prepare-offline.sh` and install it with `--sideload-repo`. Not
  tested.
