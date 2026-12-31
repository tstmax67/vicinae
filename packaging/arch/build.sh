#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
dist="$root/dist"

depends=(
  qt6-base qt6-declarative qt6-svg qt6-multimedia qt6-multimedia-ffmpeg
  qt6-shadertools qt6-wayland
  layer-shell-qt syntax-highlighting qtkeychain-qt6 libqalculate
  wayland libxkbcommon libxcb xcb-util-keysyms systemd-libs openssl
  vulkan-icd-loader hicolor-icon-theme nodejs libcap
)
makedepends=(
  cmake ninja git npm qt6-tools extra-cmake-modules wayland-protocols
  shaderc vulkan-headers spirv-headers
)

# The checkout may belong to another user inside a CI container.
repo_git() { git -c safe.directory="$root" -C "$root" "$@"; }

tag=$(sed -n 's/^ *tag: *"\(.*\)"/\1/p' "$root/manifest.yaml")
if [[ -z $tag ]]; then
  echo "error: no version tag found in manifest.yaml" >&2
  exit 1
fi
# Package version: <manifest version>.r<commit count>.g<short hash>,
# e.g. 0.31.3.r2736.g9dd2a4f.
if ! commit=$(repo_git rev-parse --short=7 HEAD); then
  echo "error: building the version needs a git checkout" >&2
  exit 1
fi
version=${tag#v}
pkgver="${version//-/}.r$(repo_git rev-list --count HEAD).g$commit"
pkgrel=1

if [[ ${GITHUB_ENV:-} ]]; then
  echo "RELEASE_TAG=v$pkgver-$pkgrel" >>"$GITHUB_ENV"
fi

# staging
work=$(mktemp -d "${TMPDIR:-/var/tmp}/vicinae-pkg.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/src-tree" "$work/out" "$dist"

# The build writes into the source tree (node_modules, generated files),
# so work on a copy.
tar -C "$root" --exclude=./.git --exclude=./build --exclude=./dist \
  --exclude=node_modules -cf - . | tar -C "$work/src-tree" -xf -

{
  printf 'pkgname=vicinae\npkgver=%q\npkgrel=%q\n' "$pkgver" "$pkgrel"
  printf '_tag=%q\n_commit=%q\n_srcdir=%q\n' "$tag" "$commit" "$work/src-tree"
  printf 'depends=(%s)\n' "${depends[*]}"
  printf 'makedepends=(%s)\n' "${makedepends[*]}"
  cat <<'PKGBUILD'
pkgdesc='A high-performance, native launcher for your desktop'
arch=('x86_64' 'aarch64')
url='https://github.com/vicinaehq/vicinae'
license=('GPL-3.0-or-later')
install=vicinae.install
# !debug: keep a second -debug package out of dist/
# !lto: LTO is controlled by the project's own CMake option
options=('!debug' '!lto')

build() {
  cmake -S "$_srcdir" -B build -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DVICINAE_PROVENANCE=arch \
    -DVICINAE_GIT_TAG="$_tag" \
    -DVICINAE_GIT_COMMIT_HASH="$_commit" \
    -DLTO=ON \
    -DUSE_SYSTEM_CMARK_GFM=OFF \
    -DLOCAL_AI=ON \
    -DUSE_SYSTEM_INFERENCE_ENGINES=OFF \
    -DGGML_VULKAN=ON
  cmake --build build
}

package() {
  DESTDIR="$pkgdir" cmake --install build

  # Static libraries and headers of bundled dependencies are not runtime files
  rm -rf "$pkgdir/usr/include" "$pkgdir/usr/lib/cmake" \
    "$pkgdir/usr/lib/pkgconfig" "$pkgdir/usr/share/cmake"
  find "$pkgdir" -name '*.a' -delete

  install -Dm644 "$_srcdir/LICENSE" "$pkgdir/usr/share/licenses/$pkgname/LICENSE"
}
PKGBUILD
} >"$work/PKGBUILD"

cat >"$work/vicinae.install" <<'EOF_INSTALL'
post_install() {
  setcap cap_dac_override=ep usr/libexec/vicinae/vicinae-input-server
}

post_upgrade() {
  post_install
}
EOF_INSTALL

# build
# CMakeLists.txt creates these under the install prefix at configure time,
# which an unprivileged build user cannot do.
prefix_dirs=(
  /usr/share/vicinae
  /usr/share/applications
  /usr/share/icons/hicolor/512x512/apps
  /usr/lib/systemd/user
)

jobs=${JOBS:-$(nproc)}
makepkg_env=(PKGDEST="$work/out" PKGEXT=.pkg.tar.zst CMAKE_BUILD_PARALLEL_LEVEL="$jobs")

if ((EUID == 0)); then
  pacman -Syu --needed --noconfirm base-devel "${depends[@]}" "${makedepends[@]}"
  mkdir -p "${prefix_dirs[@]}"

  builder=vicinae-builder
  id "$builder" &>/dev/null || useradd --create-home "$builder"
  chown -R "$builder:" "$work"

  cd "$work"
  runuser -u "$builder" -- env HOME="$(getent passwd "$builder" | cut -d: -f6)" \
    "${makepkg_env[@]}" makepkg --noconfirm
else
  sudo mkdir -p "${prefix_dirs[@]}"
  cd "$work"
  env "${makepkg_env[@]}" makepkg --syncdeps --noconfirm
fi

rm -f "$dist"/vicinae-*.pkg.tar.zst
cp "$work"/out/*.pkg.tar.zst "$dist/"
ls -lh "$dist"
