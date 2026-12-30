# Claude Desktop as a Flatpak

Scripts that repackage **Claude Desktop** from Anthropic's official `.deb` into a
`.flatpak` file with minimal permissions. This is a personal, **unofficial**
project with no affiliation with Anthropic.

## Why this project exists

The **Umber Finch incident** prompted this project. In December 2026,
Anthropic disclosed that a device-inspection test in Claude Desktop ran
from December 15 to 27. The company acknowledged that its code could
access more system information than the test required. The test affected
users across Free, Pro, Max, and Ultra plans ([Anthropic's explanation](https://support.claude.com/en/articles/19289096-removing-a-fraud-prevention-test-from-claude)).

The incident raised a basic concern: **users should control what an
application can access on their computers** — not depend only on the
permissions chosen by its developers.

This project repackages the official Claude Desktop application as a
Flatpak. That adds a separate isolation layer and lets users inspect,
remove, or grant permissions with **[Flatseal](https://github.com/tchx84/Flatseal)**
or `flatpak override`.

Flatpak is not a guarantee against data collection or network
transmission. It limits the application's access to the host. The
default permissions follow the principle of least privilege.

A secondary goal is to make Claude Desktop available on more Linux
distributions.

> **Note: this is not a `.deb`-to-Flatpak converter.** It works with Claude
> Desktop because it is an **Electron app**: it reuses the Electron base app from
> Flathub, and the scripts look for this package's layout (`app.asar`, its
> executable, its `.desktop` file, and its icon). It does not work with just any
> `.deb`.

> **Note on installing offline.** A `.flatpak` created the way the option 1
> script does it (with `--runtime-repo`) **will not install without internet,
> even if the runtime is already installed**. Offline, you can only do the
> building/repackaging, not install that file. Option 2 creates the bundle
> without `--runtime-repo`, so it does install offline.

## Pick an option

| | [Option 1: automatic](option-1-automatic/README.md) | [Option 2: manual](option-2-manual/README.md) |
|---|---|---|
| What it is | One script that does everything | One short script per step |
| Internet | Yes, always | Only once, to prepare the offline files |
| The `.deb` | The script downloads it | You provide it (or the preparation step downloads it) |
| Installs the app | No, it shows you the command | Yes, with `5-install.sh` |
| Result installs offline | No | Yes |

Each folder has its own guide: dependencies, usage, and explanation.

## How the `.deb` becomes a `.flatpak`

1. **Verify.** Anthropic signs its repository index. The index contains the
   checksum of the package list, and the list contains the checksum of the
   `.deb`. With the key fingerprint pinned in the script, the whole chain is
   checked.
2. **Extract.** The `.deb` is opened with `ar` and `tar`. It is not installed and
   its scripts are not run.
3. **Add the base.** The Electron base app from Flathub provides `zypak`, which
   lets Chromium's internal sandbox work inside Flatpak.
4. **Assemble.** The app is copied, a launcher is created, the menu entry and
   icon are adapted, and the permissions are declared.
5. **Package.** `flatpak build-export` and `flatpak build-bundle` produce a
   single file.

## Permissions

This Flatpak follows the **principle of least privilege**. Its default permission set explicitly grants three permissions:

| Permission | Purpose |
|---|---|
| `--share=network` | Internet access. This also includes access to your local network. |
| `--socket=wayland` | Display the application in Wayland sessions. |
| `--device=dri` | GPU access for graphics acceleration. |

It does **not** request broad access to your home directory or host
filesystem, X11, or the desktop keyring.

### Your permissions, your choice

These are package defaults, not locked settings. You can inspect, remove,
or grant permissions:

- **[Flatseal](https://github.com/tchx84/Flatseal):** manage permissions
  through a graphical interface.
- **[Flatpak CLI](https://docs.flatpak.org/en/latest/flatpak-command-reference.html):**
  use `flatpak override` from the terminal.

For example, to grant access to a specific project directory:

```bash
flatpak override --user \
  --filesystem="$HOME/Projects/my-app:rw" \
  local.personal.ClaudeDesktop
```

To remove your user-level overrides and return to the permissions
declared by this package:

```bash
flatpak override --user --reset local.personal.ClaudeDesktop
```

Removing permissions may affect functionality. Granting more permissions reduces isolation. Restart the app after changing permissions.

## Limitations

With the permissions set by the script:

- **It only works in Wayland sessions**, not X11.
- **Cowork will not work**: it needs QEMU/KVM, which is not in the sandbox.
- **Sign-in:** because there is no access to the desktop keyring, other setups
  may not keep you signed in. My tests on Fedora 45 Workstation and
  Bazzite confirm that sign-in is retained.
- It has no free access to your files or to the programs on your computer.
- It does not update itself (see [Updating](#updating)).

Do not share the `.flatpak` or the `.deb`: they contain Anthropic software. That
is why `.gitignore` keeps them out of the repository.

## Your settings are kept

If you remove the installed version of **this same Flatpak** and then install a
new one, your settings are still there, **unless you deleted their folder or
files**:

```
~/.var/app/local.personal.ClaudeDesktop/
```

- `flatpak uninstall` keeps them; `flatpak uninstall --delete-data` deletes them.
- **They do not carry over from other installs.** Settings from a Claude Desktop
  installed from the `.deb` (usually in `~/.config/Claude`) or from another
  Flatpak with a different ID are not imported.
- Anything the app writes inside the sandbox outside that folder is not kept.
- About sign-in, see [Limitations](#limitations).

## Updating

1. **What this project does:** generate the `.flatpak` again with the new version
   and install it (`flatpak install --user ./Claude-VERSION-ARCH.flatpak`).
2. **Possible, but this project does not do it:** update with `flatpak update`
   from your own local repository, where you publish each new version.

The idea behind the second way, in case you want to implement it (`build/` is the
assembled folder; in option 2, `option-2-manual/work/build`):

```bash
flatpak build-export ~/my-flatpak-repo build/ stable     # publish (each version)
flatpak remote-add --user --no-gpg-verify my-claude ~/my-flatpak-repo   # once
flatpak install --user my-claude local.personal.ClaudeDesktop           # once
flatpak update --user local.personal.ClaudeDesktop                      # update
```

- If you already installed it from a `.flatpak` file, uninstall it first (without
  `--delete-data`) so you can install it from the repository.
- The repository must live in a folder that does not get deleted. The scripts use
  temporary folders or `work/`, which gets emptied.
- `--no-gpg-verify` turns off signature verification for that repository. Use it
  only for a local one you control; for anything else, sign it.

Documentation:

- [flatpak build-update-repo](https://man.archlinux.org/man/extra/flatpak/flatpak-build-update-repo.1.en):
  using a repository as a remote with a `file:` address.
- [Command reference](https://docs.flatpak.org/en/latest/flatpak-command-reference.html):
  `build-export`, `remote-add`, and `update`.
- [Repositories](https://docs.flatpak.org/en/latest/repositories.html) and
  [hosting one](https://docs.flatpak.org/en/latest/hosting-a-repository.html)
  (with a web server).

## Testing

### Tested on real systems

Claude Desktop was successfully installed and run on both:

- **Fedora 45 Workstation**
- **Bazzite** (an atomic Fedora-based distribution)

The application works well on both systems.

### Script and packaging checks

The packaging scripts were also tested with **simulated** sources (a fake
`.deb`, an index signed with a test key, and a local Electron base app and
Flathub), using Flatpak 1.14.6:

- The scripts pass `shellcheck`.
- Option 1 generates the `.flatpak`.
- Option 2: preparation, then steps 1 to 5 with the network cut off and a user
  with no existing Flatpaks.
- Step 1 rejects a modified `.deb` and damaged offline files.
- A minimal test bundle created with `--runtime-repo` does not install offline;
  without it, it installs and updates.
- `flatpak update` works with that minimal bundle from a local repository.

**Not tested:** NVIDIA-specific graphics configurations and every possible
Linux distribution or hardware combination. The two systems listed above are
the configurations tested with the real application.

## Contributing

Use GitHub Issues to report problems or suggest improvements. Contributions
can be submitted through pull requests. When reporting a problem, include
your Linux distribution, desktop session (Wayland or X11), and relevant
Flatpak version or error messages.

## Layout

```
.
├── README.md
├── option-1-automatic/
│   ├── README.md
│   └── claude-flatpak.sh
└── option-2-manual/
    ├── README.md
    ├── check-dependencies.sh
    ├── config.sh               shared configuration and permissions
    ├── prepare-offline.sh      step 0 (with internet)
    ├── 1-verify.sh
    ├── 2-extract.sh
    ├── 3-assemble.sh
    ├── 4-package.sh
    ├── 5-install.sh
    └── vendor/                 downloads are saved here
```
