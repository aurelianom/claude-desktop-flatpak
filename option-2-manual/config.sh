# Shared configuration and functions for option 2.
# Not run on its own: the other scripts load it with "source".
# shellcheck shell=bash disable=SC2034

BASE="https://downloads.claude.ai/claude-desktop"
# Anthropic key fingerprint: https://code.claude.com/docs/en/desktop-linux
FPR="31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE"
FLATHUB="https://dl.flathub.org/repo/flathub.flatpakrepo"
APP_ID="local.personal.ClaudeDesktop"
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

# Folders, always relative to this file
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENDOR="$DIR/vendor"   # files downloaded by prepare-offline.sh
WORK="$DIR/work"       # intermediate files (safe to delete)

die() { echo "ERROR: $*" >&2; exit 1; }
say() { echo "==> $*"; }

# need CMD...: check that the tools exist
need() {
  local c
  for c in "$@"; do
    command -v "$c" >/dev/null || die "'$c' is missing. Run ./check-dependencies.sh"
  done
}

[ "$(id -u)" -ne 0 ] || die "run it as your regular user, without sudo"

case "$(uname -m)" in
  x86_64)  DEB_ARCH=amd64; FP_ARCH=x86_64 ;;
  aarch64) DEB_ARCH=arm64; FP_ARCH=aarch64 ;;
  *) die "unsupported architecture: $(uname -m)" ;;
esac

# The downloaded files must exist, match this architecture and version, and be intact.
check_vendor() {
  [ -f "$VENDOR/SHA256SUMS" ] || die "offline files are missing: run ./prepare-offline.sh with internet"
  grep -qx "ARCH=$FP_ARCH" "$VENDOR/info.txt" || die "the offline files are for another architecture"
  grep -qx "RT=$RT" "$VENDOR/info.txt" || die "the offline files are for another runtime version"
  # Detects incomplete or damaged copies (not a substitute for a signature).
  (cd "$VENDOR" && sha256sum -c --quiet SHA256SUMS) || die "the offline files are damaged or incomplete"
}
