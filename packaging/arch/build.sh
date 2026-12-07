#!/usr/bin/env bash
# Build the Arch package for the current checkout.
#
#   packaging/arch/build.sh                 build as the current user (deps must be installed)
#   packaging/arch/build.sh --syncdeps      same, but let makepkg install missing deps (needs sudo)
#   (as root, e.g. in a container/CI)       installs deps, then builds as an unprivileged user
#
# Environment:
#   PKGDEST   where the finished .pkg.tar.zst is written (default: <repo>/dist)
#   BUILDDIR  scratch directory for the build (default: /tmp/vicinae-arch-build)
#   PKGVER    override the computed version
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"

export SRC_DIR="$repo"
export PKGDEST="${PKGDEST:-$repo/dist}"
export BUILDDIR="${BUILDDIR:-/tmp/vicinae-arch-build}"

if [[ $EUID -eq 0 ]]; then
  # makepkg refuses to run as root: install dependencies, then re-run as a build user.
  # The PKGBUILD stays the single source of truth for the dependency lists.
  # shellcheck source=/dev/null
  (source "$here/PKGBUILD" && pacman -Syu --needed --noconfirm "${depends[@]}" "${makedepends[@]}")

  id builder &>/dev/null || useradd -m builder
  mkdir -p "$PKGDEST" "$BUILDDIR"
  chown -R builder:builder "$repo" "$PKGDEST" "$BUILDDIR"
  exec runuser -u builder -- env \
    SRC_DIR="$SRC_DIR" PKGDEST="$PKGDEST" BUILDDIR="$BUILDDIR" PKGVER="${PKGVER:-}" \
    "$0" "$@"
fi

git config --global --add safe.directory "$repo"

version() {
  local desc
  if desc="$(git -C "$repo" describe --tags --abbrev=7 2>/dev/null)"; then
    # v1.2.3 -> 1.2.3, v1.2.3-45-gabcdef0 -> 1.2.3.r45.gabcdef0
    echo "${desc#v}" | sed -E 's/-([0-9]+)-g/.r\1.g/; s/-/./g'
  else
    echo "0.0.0.r$(git -C "$repo" rev-list --count HEAD).g$(git -C "$repo" rev-parse --short=7 HEAD)"
  fi
}

export PKGVER="${PKGVER:-$(version)}"
echo "Building vicinae-fork $PKGVER"

mkdir -p "$PKGDEST" "$BUILDDIR"
cd "$here"
makepkg --noconfirm --cleanbuild --force "$@"

echo "Packages written to $PKGDEST:"
ls -1 "$PKGDEST"/*.pkg.tar.zst
