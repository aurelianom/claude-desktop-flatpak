#!/usr/bin/env bash
# Check that the required tools are installed (options 1 and 2).
# Installs nothing: if something is missing, shows the command for your distro.
set -euo pipefail

missing=0
for c in flatpak curl gpg ar tar xz zstd sha256sum awk file; do
  if command -v "$c" >/dev/null; then
    echo "  ok       $c"
  else
    echo "  MISSING  $c"; missing=1
  fi
done

if [ "$missing" = 0 ]; then
  echo "All set. $(flatpak --version)"
  exit 0
fi

echo
echo "Install what is missing with:"
ID=""; ID_LIKE=""
# shellcheck disable=SC1091
[ -r /etc/os-release ] && . /etc/os-release
case " $ID $ID_LIKE " in
  *" fedora "*|*" rhel "*) echo "  sudo dnf install flatpak curl gnupg2 binutils tar xz zstd file" ;;
  *" debian "*|*" ubuntu "*) echo "  sudo apt install flatpak curl gnupg binutils tar xz-utils zstd file" ;;
  *" arch "*) echo "  sudo pacman -S --needed flatpak curl gnupg binutils tar xz zstd file" ;;
  *suse*) echo "  sudo zypper install flatpak curl gpg2 binutils tar xz zstd file" ;;
  *) echo "  (use your package manager: flatpak curl gnupg binutils tar xz zstd file)" ;;
esac
exit 1
