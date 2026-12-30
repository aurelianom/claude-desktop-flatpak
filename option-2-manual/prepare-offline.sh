#!/usr/bin/env bash
# STEP 0 - REQUIRES INTERNET (only once).
# Saves in vendor/ everything you will later need to work without a network.
#
#   ./prepare-offline.sh              without the .deb (you already have it)
#   ./prepare-offline.sh --with-deb   also download the latest .deb
set -euo pipefail
# shellcheck source=config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"

WITH_DEB=0
case "${1:-}" in
  "") ;;
  --with-deb) WITH_DEB=1 ;;
  *) die "unknown option: $1" ;;
esac
need flatpak curl tar sha256sum awk

get() { curl -fsSL --retry 3 "$1" -o "$2" || die "could not download $1"; }

mkdir -p "$VENDOR"
rm -f "${VENDOR:?}/SHA256SUMS"   # without this file, the set counts as incomplete
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}"
mkdir -p "$CACHE"
T="$(mktemp -d "$CACHE/claude-prep.XXXXXX")"
trap 'rm -rf "${T:?}"' EXIT

# 1. What is needed to verify the .deb offline: key and signed index
say "Saving Anthropic's key and signed index"
get "$BASE/key.asc" "$VENDOR/key.asc"
get "$BASE/apt/stable/dists/stable/Release" "$VENDOR/Release"
get "$BASE/apt/stable/dists/stable/Release.gpg" "$VENDOR/Release.gpg"
get "$BASE/apt/stable/dists/stable/main/binary-$DEB_ARCH/Packages" "$VENDOR/Packages"

# 2. Flathub, using a temporary install that does not touch your Flatpaks
get "$FLATHUB" "$VENDOR/flathub.flatpakrepo"
export FLATPAK_USER_DIR="$T/flatpak"
flatpak remote-add --user flathub "$VENDOR/flathub.flatpakrepo"

# 3. Electron base app (needed to BUILD)
say "Downloading the Electron base app"
flatpak install --user --noninteractive --no-deps --no-related flathub \
  "app/org.electronjs.Electron2.BaseApp/$FP_ARCH/$RT"
tar -C "$FLATPAK_USER_DIR/app/org.electronjs.Electron2.BaseApp/$FP_ARCH/$RT/active/files" \
  -cf "$VENDOR/electron-base.tar" .

# 4. Runtime and graphics driver (needed to INSTALL and RUN)
say "Downloading the runtime (the largest part)"
REFS=(
  "runtime/org.freedesktop.Platform/$FP_ARCH/$RT"
  "runtime/org.freedesktop.Platform.GL.default/$FP_ARCH/$RT"
)
for ref in "${REFS[@]}"; do
  flatpak install --user --noninteractive --or-update flathub "$ref"
done
# create-usb copies those packages, with their signatures, to a portable repository.
say "Copying the runtime to vendor/"
rm -rf "${VENDOR:?}/runtime-usb"
mkdir -p "$VENDOR/runtime-usb"
flatpak create-usb --user --allow-partial "$VENDOR/runtime-usb" "${REFS[@]}"

# 5. (Optional) the latest .deb, checking its checksum
if [ "$WITH_DEB" = 1 ]; then
  read -r VER FILE SHA < <(awk '
    function out() { if (p=="claude-desktop") print v, f, s; p=v=f=s="" }
    /^Package: /{p=$2} /^Version: /{v=$2} /^Filename: /{f=$2} /^SHA256: /{s=$2}
    /^$/{out()} END{out()}' "$VENDOR/Packages" | sort -V | tail -n 1) || true
  [ -n "${SHA:-}" ] || die "claude-desktop not found in the repository"
  say "Downloading Claude Desktop $VER"
  rm -f "${VENDOR:?}"/*.deb
  DEB="$VENDOR/claude-desktop_${VER}_$DEB_ARCH.deb"
  get "$BASE/apt/stable/$FILE" "$DEB"
  echo "$SHA  $DEB" | sha256sum -c --quiet - || die "the .deb does not match its checksum"
fi

# 6. Information about the files, plus checksums to detect damaged copies
printf 'ARCH=%s\nRT=%s\nDATE=%s\n' "$FP_ARCH" "$RT" "$(date -I)" > "$VENDOR/info.txt"
(cd "$VENDOR" && find . -type f ! -name SHA256SUMS ! -name .gitkeep -print0 \
  | sort -z | xargs -0 sha256sum > "$T/sums")
mv "$T/sums" "$VENDOR/SHA256SUMS"

say "Done. Copy the whole repository folder to the offline computer."
