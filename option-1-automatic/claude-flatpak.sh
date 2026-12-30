#!/usr/bin/env bash
# Builds a minimal-permission Flatpak of Claude Desktop from Anthropic's
# official .deb. The only output is a Claude-VERSION-ARCH.flatpak file in the
# current folder. For personal use; does not use sudo.
#
#   ./claude-flatpak.sh           builds the Flatpak
#   ./claude-flatpak.sh --force   rebuilds it even if that version already exists
#
# Install or update:  flatpak install --user ./Claude-VERSION-ARCH.flatpak
#
# NOTE: this works with Claude Desktop because it is an Electron app. It does NOT
# convert just any .deb into a Flatpak.
#
# HOW TO READ THIS SCRIPT
#   0. Configuration, permissions, and preliminary checks
#   1. Download and verify the .deb (GPG signature -> index -> list -> package)
#   2. Extract the .deb
#   3. Download the Electron base app from Flathub
#   4. Assemble the app, set permissions, and generate the .flatpak file
# Detailed explanation: README.md in this folder.

# -e: stop if a command fails.  -u: error on using an undefined variable.
# -o pipefail: a pipeline fails if any of its parts fails.
set -euo pipefail

# --- 0. Configuration --------------------------------------------------------
# Anthropic's official repository: source of the key, the index, and the .deb.
BASE="https://downloads.claude.ai/claude-desktop"
# Fingerprint published at https://code.claude.com/docs/en/desktop-linux
FPR="31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE"

# The app's ID inside Flatpak (local, not official).
APP_ID="local.personal.ClaudeDesktop"
FLATHUB="https://dl.flathub.org/repo/flathub.flatpakrepo"
RT="26.08"    # runtime and Electron base app version on Flathub

# EVERYTHING the app can use outside its sandbox. Do not add home, host,
# x11, org.freedesktop.Flatpak, or org.freedesktop.secrets: they defeat the
# isolation.
# With these permissions, when you use the app:
#   - It only works in Wayland sessions (not X11).
#   - Cowork will not work (it needs QEMU/KVM, outside the sandbox).
#   - It may not keep you signed in (no keyring access). In my experience on
#     Fedora Workstation and Bazzite, it does.
PERMISSIONS=(
  --share=network     # internet (includes your local network)
  --socket=wayland    # show the window
  --device=dri        # graphics acceleration
)

# die: print an error and exit.  say: announce the current step.
die() { echo "ERROR: $*" >&2; exit 1; }
say() { echo "==> $*"; }

# The only option the script accepts: --force.
FORCE=0
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    *) die "unknown option: $arg" ;;
  esac
done

# Root is not allowed: none of this needs administrator privileges.
# Then check that all the tools exist.
[ "$(id -u)" -ne 0 ] || die "run it as your regular user, without sudo"
for c in flatpak curl gpg ar tar xz zstd sha256sum awk file; do
  command -v "$c" >/dev/null || die "'$c' is missing. Install on Fedora: sudo dnf install flatpak curl gnupg2 binutils tar xz zstd file
       On Ubuntu/Debian: sudo apt install flatpak curl gnupg binutils tar xz-utils zstd file"
done

# Debian and Flatpak use different names for the same architecture.
case "$(uname -m)" in
  x86_64)  DEB_ARCH=amd64; FP_ARCH=x86_64 ;;
  aarch64) DEB_ARCH=arm64; FP_ARCH=aarch64 ;;
  *) die "unsupported architecture: $(uname -m)" ;;
esac

# Temporary working folder. "trap ... EXIT" deletes it on exit, even after an
# error.
# In ~/.cache, not /tmp: it takes more than 1 GB, and on Fedora /tmp is in RAM.
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}"
mkdir -p "$CACHE"
W="$(mktemp -d "$CACHE/claude-flatpak.XXXXXX")"
trap 'rm -rf "$W"' EXIT
# get URL DEST: download (-f fails on HTTP errors, -L follows redirects).
get() { curl -fsSL --retry 3 "$1" -o "$2" || die "could not download $1"; }

# 1. Key -> signed index -> package list -> .deb
say "Verifying Anthropic's signature"
get "$BASE/key.asc" "$W/key.asc"
# Use Release + Release.gpg (detached signature) instead of InRelease: same key
# and same information, but InRelease was once published with an invalid signature.
get "$BASE/apt/stable/dists/stable/Release" "$W/Release"
get "$BASE/apt/stable/dists/stable/Release.gpg" "$W/Release.gpg"
get "$BASE/apt/stable/dists/stable/main/binary-$DEB_ARCH/Packages" "$W/Packages"

# Temporary GPG keyring: your personal keys are left alone.
export GNUPGHOME="$W/gnupg"
mkdir -m 700 "$GNUPGHOME"
gpg_fail() {
  echo "--- gpg details ---" >&2
  cat "$W/gpg.log" >&2
  echo "-------------------" >&2
  die "$1"
}
gpg --batch --import "$W/key.asc" 2>"$W/gpg.log" || gpg_fail "could not import the key"
# Decide based on each signature's status: none bad, and at least one good one
# made with the key pinned above.
gpg --batch --status-file "$W/status" --verify "$W/Release.gpg" "$W/Release" \
  2>>"$W/gpg.log" || true
[ -s "$W/status" ] || gpg_fail "could not check the index signature"
awk -v f="$FPR" '
  $2=="BADSIG" {bad=1}
  $2=="GOODSIG" {good=1; next}
  $2=="VALIDSIG" && good && $NF==f {ok=1}
  $2=="ERRSIG" || $2=="EXPSIG" || $2=="EXPKEYSIG" || $2=="REVKEYSIG" {good=0}
  END {exit !(ok && !bad)}' "$W/status" \
  || gpg_fail "the index has no valid signature from the expected Anthropic key"

# An expired index could be an old one served on purpose: reject it.
until="$(sed -n 's/^Valid-Until: //p' "$W/Release")"
if [ -n "$until" ]; then
  [ "$(date -d "$until" +%s)" -gt "$(date +%s)" ] || die "the repository index has expired"
fi

# The signed index says what checksum the package list must have...
want="$(awk -v p="main/binary-$DEB_ARCH/Packages" \
  '/^SHA256:/{s=1;next} /^[^ ]/{s=0} s && $3==p {print $1}' "$W/Release")"
[ -n "$want" ] || die "package list not found in the signed index"
echo "$want  $W/Packages" | sha256sum -c --quiet - || die "the package list does not match"

# ...and the list gives each .deb's version, path, and checksum. Take the
# highest version (sort -V sorts version numbers).
read -r VER FILE SHA < <(awk '
  function out() { if (p=="claude-desktop") print v, f, s; p=v=f=s="" }
  /^Package: /{p=$2} /^Version: /{v=$2} /^Filename: /{f=$2} /^SHA256: /{s=$2}
  /^$/{out()} END{out()}' "$W/Packages" | sort -V | tail -n 1) || true
[ -n "${SHA:-}" ] || die "claude-desktop not found in the repository"

# The output goes in the folder you run the script from.
OUT="$PWD/Claude-$VER-$FP_ARCH.flatpak"
if [ -e "$OUT" ] && [ "$FORCE" = 0 ]; then
  say "$OUT already exists (latest version). Use --force to rebuild it"
  exit 0
fi
[ -w "$PWD" ] || die "cannot write to $PWD"

say "Downloading Claude Desktop $VER"
get "$BASE/apt/stable/$FILE" "$W/claude.deb"
echo "$SHA  $W/claude.deb" | sha256sum -c --quiet - || die "the .deb does not match its checksum"

# With the checksum chained to the signature, the .deb is verified.

# 2. Open the box
# A .deb is an "ar" archive containing control.tar.* (package metadata) and
# data.tar.* (the files). It is only extracted; the package's install scripts are
# NOT run.
say "Extracting"
D="$W/AppDir"
mkdir "$D" "$W/deb"
(cd "$W/deb" && ar x "$W/claude.deb")
tar -xf "$W"/deb/data.tar.* -C "$D" --no-same-owner

# app.asar is an Electron app's code; it is used to locate the app's folder.
# A .deb that is not an Electron app stops here.
ASAR="$(find "$D" -name app.asar -type f | head -n 1)"
[ -n "$ASAR" ] || die "the .deb layout changed: app.asar not found"
APPROOT="$(dirname "$(dirname "$ASAR")")"

# The executable: usr/bin/claude-desktop is usually a link to it.
BIN=""
if [ -L "$D/usr/bin/claude-desktop" ]; then
  BIN="$APPROOT/$(basename "$(readlink "$D/usr/bin/claude-desktop")")"
fi
if [ ! -x "$BIN" ] || [ -z "$BIN" ]; then
  BIN=""
  for n in claude-desktop claude Claude; do
    if [ -f "$APPROOT/$n" ] && file -b "$APPROOT/$n" | grep -q '^ELF'; then BIN="$APPROOT/$n"; break; fi
  done
fi
[ -n "$BIN" ] || die "the .deb layout changed: executable not found"

# 3. Electron base app from Flathub (includes zypak, which keeps Chromium's
# internal sandbox). It goes in a temporary install: your Flatpaks are untouched.
say "Downloading the Electron base app from Flathub"
# FLATPAK_USER_DIR redirects the "user" installation to the temporary folder.
export FLATPAK_USER_DIR="$W/flatpak"
# run: execute quietly and show output only if something fails.
run() { "$@" >"$W/fp.log" 2>&1 || { cat "$W/fp.log" >&2; die "failed: $1 $2"; }; }
run flatpak remote-add --user flathub "$FLATHUB"
run flatpak install --user --noninteractive --no-deps --no-related flathub \
  "app/org.electronjs.Electron2.BaseApp/$FP_ARCH/$RT"

# 4. Assemble the app
say "Creating the Flatpak"
B="$W/build"
F="$B/files"
# Same as "flatpak build-init --base", which would require the full SDK.
BASEAPP="$FLATPAK_USER_DIR/app/org.electronjs.Electron2.BaseApp/$FP_ARCH/$RT/active/files"
# Check the .sh: "zypak-wrapper" is a link that is only valid inside /app.
[ -x "$BASEAPP/bin/zypak-wrapper.sh" ] || die "the Electron base app changed: zypak-wrapper.sh not found"
# The Electron base app is the starting point for the app's contents.
mkdir -p "$B/var"
cp -a "$BASEAPP" "$F"
# metadata: the app's name and the runtime (base libraries) it needs.
cat > "$B/metadata" <<EOF
[Application]
name=$APP_ID
runtime=org.freedesktop.Platform/$FP_ARCH/$RT
sdk=org.freedesktop.Sdk/$FP_ARCH/$RT
base=app/org.electronjs.Electron2.BaseApp/$FP_ARCH/$RT
EOF
# Copy the app to /app/lib/claude and remove setuid/setgid bits: inside the
# sandbox, zypak handles Chromium's isolation.
mkdir -p "$F/bin" "$F/lib" "$F/share/applications"
mv "$APPROOT" "$F/lib/claude"
chmod -R u+rwX,go+rX,u-s,g-s "$F/lib/claude"

# Launcher that Flatpak runs when the app opens. TMPDIR points to a folder
# shared among the app's processes.
cat > "$F/bin/claude-desktop" <<EOF
#!/bin/sh
export TMPDIR="\$XDG_RUNTIME_DIR/app/\$FLATPAK_ID"
exec zypak-wrapper.sh "/app/lib/claude/${BIN##*/}" --ozone-platform=wayland "\$@"
EOF
chmod 755 "$F/bin/claude-desktop"

# App menu entry: reuse the one from the .deb, changing the command (Exec) and
# the icon name.
SRC="$(find "$D/usr/share/applications" -name '*.desktop' | head -n 1)"
[ -n "$SRC" ] || die "the .deb layout changed: .desktop file not found"
awk -v id="$APP_ID" '
  /^Exec=/ { sub(/^Exec=("[^"]*"|[^ ]*)/, "Exec=claude-desktop") }
  /^Icon=/ { $0="Icon=" id }
  /^(TryExec|DBusActivatable)=/ { next }
  { print }' "$SRC" > "$F/share/applications/$APP_ID.desktop"

# Flatpak only exports icons named after the app ID.
ICON=""
while IFS= read -r i; do
  size="$(file -b "$i" | sed -n 's/^PNG image data, \([0-9]*\) x \([0-9]*\),.*/\1 \2/p')"
  case "$size" in "128 128"|"256 256"|"512 512") ICON="$i"; N="${size% *}"; break ;; esac
done < <(find "$D/usr/share/icons" "$D/usr/share/pixmaps" -name '*.png' 2>/dev/null | sort)
[ -n "$ICON" ] || die "the .deb layout changed: icon not found"
install -Dm644 "$ICON" "$F/share/icons/hicolor/${N}x$N/apps/$APP_ID.png"

# build-finish applies the PERMISSIONS; build-export stores the app in a local
# repository; build-bundle turns it into a single .flatpak file.
run flatpak build-finish --command=claude-desktop "${PERMISSIONS[@]}" "$B"
run flatpak build-export --arch="$FP_ARCH" "$W/repo" "$B" stable

# Create it as .new and rename at the end so no half-written file is left.
# --runtime-repo records where to download the runtime: that is why installing
# this file requires internet (to install offline, use option 2).
trap 'rm -rf "$W" "$OUT.new"' EXIT
run flatpak build-bundle --arch="$FP_ARCH" --runtime-repo="$FLATHUB" \
  "$W/repo" "$OUT.new" "$APP_ID" stable
mv -f "$OUT.new" "$OUT"

say "Done: $OUT"
echo "    To install or update it:"
echo "    flatpak install --user \"$OUT\""
