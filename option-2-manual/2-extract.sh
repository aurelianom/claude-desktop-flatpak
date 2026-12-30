#!/usr/bin/env bash
# STEP 2 - Open the .deb. No internet needed.
# A .deb is an "ar" archive with control.tar.* (metadata) and data.tar.* (files).
# It is only extracted: NONE of the package's install scripts are run.
set -euo pipefail
# shellcheck source=config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
need ar tar xz zstd
[ -f "$WORK/version" ] || die "run ./1-verify.sh first"

rm -rf "${WORK:?}/AppDir" "${WORK:?}/deb"
mkdir "$WORK/AppDir" "$WORK/deb"
(cd "$WORK/deb" && ar x ../claude.deb)
tar -xf "$WORK"/deb/data.tar.* -C "$WORK/AppDir" --no-same-owner

say "Extracted to $WORK/AppDir (you can inspect it). Next: ./3-assemble.sh"
