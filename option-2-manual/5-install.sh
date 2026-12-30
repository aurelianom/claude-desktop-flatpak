#!/usr/bin/env bash
# STEP 5 - Install the runtime (from vendor/) and the app. No internet.
# Installs for your user only, without sudo.
#
#   ./5-install.sh ./Claude-VERSION-ARCH.flatpak
set -euo pipefail
# shellcheck source=config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
need flatpak

BUNDLE="${1:-}"
[ -f "$BUNDLE" ] || die "usage: ./5-install.sh /path/Claude-VERSION-ARCH.flatpak"
case "$BUNDLE" in /*) ;; *) BUNDLE="./$BUNDLE" ;; esac

# Install only what is missing from the runtime and graphics driver
for name in org.freedesktop.Platform org.freedesktop.Platform.GL.default; do
  if flatpak info "$name//$RT" >/dev/null 2>&1; then
    say "Already installed: $name $RT"
    continue
  fi
  check_vendor
  # Register Flathub from the saved file (no network needed)
  flatpak remote-add --user --if-not-exists flathub "$VENDOR/flathub.flatpakrepo"
  # --sideload-repo: take the files from the portable repository
  flatpak install --user --noninteractive \
    --sideload-repo="$VENDOR/runtime-usb/.ostree/repo" \
    flathub "runtime/$name/$FP_ARCH/$RT"
done

say "Installing the app"
flatpak install --user --noninteractive "$BUNDLE"

say "Done. Open it from your app menu or with: flatpak run $APP_ID"
