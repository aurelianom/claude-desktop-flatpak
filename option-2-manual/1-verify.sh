#!/usr/bin/env bash
# STEP 1 - Check that the .deb is authentic. No internet needed.
#
#   ./1-verify.sh /path/claude-desktop.deb
#   ./1-verify.sh /path/claude-desktop.deb --no-verify   (at your own risk)
#
# Chain of trust: pinned fingerprint -> index signature -> package list
# checksum -> .deb checksum.
# Only for Claude Desktop: these scripts do not convert just any .deb.
set -euo pipefail
# shellcheck source=config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"

DEB="${1:-}"
[ -f "$DEB" ] || die "usage: ./1-verify.sh /path/claude-desktop.deb [--no-verify]"
case "${2:-}" in
  "") VERIFY=1 ;;
  --no-verify) VERIFY=0 ;;
  *) die "unknown option: $2" ;;
esac
need gpg ar tar xz zstd sha256sum awk
check_vendor

# Start from scratch and work on a copy of the .deb
rm -rf "${WORK:?}"
mkdir -p "$WORK/control"
cp -- "$DEB" "$WORK/claude.deb"

if [ "$VERIFY" = 1 ]; then
  say "Verifying Anthropic's signature"
  export GNUPGHOME="$WORK/gnupg"   # temporary keyring
  mkdir -m 700 "$GNUPGHOME"
  gpg --batch --quiet --import "$VENDOR/key.asc" 2>"$WORK/gpg.log" \
    || die "could not import the key (see $WORK/gpg.log)"
  gpg --batch --status-file "$WORK/status" \
    --verify "$VENDOR/Release.gpg" "$VENDOR/Release" 2>>"$WORK/gpg.log" || true
  [ -s "$WORK/status" ] || die "could not check the signature (see $WORK/gpg.log)"
  # No bad signatures and at least one good one made with the pinned key.
  awk -v f="$FPR" '
    $2=="BADSIG" {bad=1}
    $2=="GOODSIG" {good=1; next}
    $2=="VALIDSIG" && good && $NF==f {ok=1}
    $2=="ERRSIG" || $2=="EXPSIG" || $2=="EXPKEYSIG" || $2=="REVKEYSIG" {good=0}
    END {exit !(ok && !bad)}' "$WORK/status" \
    || die "the index has no valid signature from the expected key"

  # Offline, it is normal for the saved index to have expired: only warn.
  until="$(sed -n 's/^Valid-Until: //p' "$VENDOR/Release")"
  if [ -n "$until" ] && [ "$(date -d "$until" +%s)" -le "$(date +%s)" ]; then
    echo "WARNING: the saved index has expired; a newer version may exist." >&2
  fi

  # The package list must match what the signed index says
  want="$(awk -v p="main/binary-$DEB_ARCH/Packages" \
    '/^SHA256:/{s=1;next} /^[^ ]/{s=0} s && $3==p {print $1}' "$VENDOR/Release")"
  [ -n "$want" ] || die "the index does not include the package list"
  echo "$want  $VENDOR/Packages" | sha256sum -c --quiet - \
    || die "the package list does not match"

  # YOUR .deb's checksum must appear in the list (any version works)
  sha="$(sha256sum "$WORK/claude.deb" | awk '{print $1}')"
  awk -v s="$sha" '
    /^Package: /{p=$2} /^SHA256: /{h=$2}
    /^$/{if (p=="claude-desktop" && h==s) ok=1; p=h=""}
    END {if (p=="claude-desktop" && h==s) ok=1; exit !ok}' "$VENDOR/Packages" \
    || die "this .deb is not in the signed index (other version, other architecture, or modified file)"
else
  echo "WARNING: the .deb's authenticity is not being checked." >&2
fi

# Name, version, and architecture, read from the package itself
(cd "$WORK/control" && ar x ../claude.deb && tar -xf control.tar.*)
field() { awk -v k="$1:" '$1==k{print $2}' "$WORK/control/control"; }
VER="$(field Version)"
arch="$(field Architecture)"
[ "$(field Package)" = "claude-desktop" ] || die "this .deb is not Claude Desktop"
[[ "$VER" =~ ^[0-9A-Za-z.+~-]+$ ]] || die "invalid version in the package"
[ "$arch" = "$DEB_ARCH" ] || die "the .deb is '$arch' and this computer needs '$DEB_ARCH'"
echo "$VER" > "$WORK/version"

say "OK: Claude Desktop $VER ($arch). Next: ./2-extract.sh"
