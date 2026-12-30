#!/usr/bin/env bash
# STEP 4 - Turn the assembled folder into a single .flatpak file. No internet.
# The file is saved in the folder you run this script from.
set -euo pipefail
# shellcheck source=config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
need flatpak
[ -f "$WORK/build/metadata" ] || die "run ./3-assemble.sh first"

VER="$(cat "$WORK/version")"
OUT="$PWD/Claude-$VER-$FP_ARCH.flatpak"

# build-export: store the app in a local repository (OSTree format)
rm -rf "${WORK:?}/repo"
flatpak build-export --arch="$FP_ARCH" "$WORK/repo" "$WORK/build" stable

# build-bundle: produce a single file from that repository.
# --runtime-repo is left out on purpose: with it, installing requires internet.
trap 'rm -f "${OUT:?}.new"' EXIT
flatpak build-bundle --arch="$FP_ARCH" "$WORK/repo" "$OUT.new" "$APP_ID" stable
mv -f "$OUT.new" "$OUT"

say "Done: $OUT"
echo "    Next: $DIR/5-install.sh \"$OUT\""
