#!/usr/bin/env bash
# STEP 3 - Assemble the Flatpak's contents and set its permissions. No internet.
# This works because Claude Desktop is an Electron app (app.asar + Electron base).
set -euo pipefail
# shellcheck source=config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
need flatpak tar file awk
check_vendor

D="$WORK/AppDir"   # the extracted .deb
B="$WORK/build"    # the Flatpak being built
F="$B/files"       # what will be /app inside the sandbox
[ -d "$D" ] || die "run ./2-extract.sh first"

# a) Locate the app: app.asar is an Electron app's code
ASAR="$(find "$D" -name app.asar -type f | head -n 1)"
[ -n "$ASAR" ] || die "the .deb layout changed: app.asar not found"
APPROOT="$(dirname "$(dirname "$ASAR")")"

# b) Locate the executable: usr/bin/claude-desktop is usually a link to it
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

# c) Start from the Electron base app (includes zypak, which keeps Chromium's
#    internal sandbox). Same as "flatpak build-init --base" without the SDK.
say "Preparing the Electron base app"
rm -rf "${B:?}"
mkdir -p "$B/var" "$F"
tar -xf "$VENDOR/electron-base.tar" -C "$F"
# Check the .sh: "zypak-wrapper" is a link that is only valid inside /app
[ -x "$F/bin/zypak-wrapper.sh" ] || die "the Electron base app changed: zypak-wrapper.sh not found"

# d) metadata: the app's name and the runtime it needs
cat > "$B/metadata" <<META
[Application]
name=$APP_ID
runtime=org.freedesktop.Platform/$FP_ARCH/$RT
sdk=org.freedesktop.Sdk/$FP_ARCH/$RT
base=app/org.electronjs.Electron2.BaseApp/$FP_ARCH/$RT
META

# e) Copy the app and remove setuid/setgid bits (zypak provides the isolation)
say "Copying the app"
mkdir -p "$F/bin" "$F/lib" "$F/share/applications"
cp -a "$APPROOT" "$F/lib/claude"
chmod -R u+rwX,go+rX,u-s,g-s "$F/lib/claude"

# f) Launcher. Variables with \ are resolved when the app opens, not now.
cat > "$F/bin/claude-desktop" <<LAUNCHER
#!/bin/sh
export TMPDIR="\$XDG_RUNTIME_DIR/app/\$FLATPAK_ID"
exec zypak-wrapper.sh "/app/lib/claude/${BIN##*/}" --ozone-platform=wayland "\$@"
LAUNCHER
chmod 755 "$F/bin/claude-desktop"

# g) Menu entry: reuse the one from the .deb, changing Exec and Icon
SRC="$(find "$D/usr/share/applications" -name '*.desktop' | head -n 1)"
[ -n "$SRC" ] || die "the .deb layout changed: .desktop file not found"
awk -v id="$APP_ID" '
  /^Exec=/ { sub(/^Exec=("[^"]*"|[^ ]*)/, "Exec=claude-desktop") }
  /^Icon=/ { $0="Icon=" id }
  /^(TryExec|DBusActivatable)=/ { next }
  { print }' "$SRC" > "$F/share/applications/$APP_ID.desktop"

# h) Icon: must be named after the app ID
ICON=""
while IFS= read -r i; do
  size="$(file -b "$i" | sed -n 's/^PNG image data, \([0-9]*\) x \([0-9]*\),.*/\1 \2/p')"
  case "$size" in "128 128"|"256 256"|"512 512") ICON="$i"; N="${size% *}"; break ;; esac
done < <(find "$D/usr/share/icons" "$D/usr/share/pixmaps" -name '*.png' 2>/dev/null | sort)
[ -n "$ICON" ] || die "the .deb layout changed: icon not found"
install -Dm644 "$ICON" "$F/share/icons/hicolor/${N}x$N/apps/$APP_ID.png"

# i) Apply the permissions (PERMISSIONS list in config.sh)
flatpak build-finish --command=claude-desktop "${PERMISSIONS[@]}" "$B"

say "Assembled in $B (check $B/metadata). Next: ./4-package.sh"
