#!/usr/bin/env bash
set -euo pipefail

# Use the Debian Buster runtime for both linking and the Cortex-A7 smoke test.
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
fetch() {
  curl -fsSL --retry 3 "https://archive.debian.org/debian/pool/main/$1" -o "$root/package.deb"
  echo "$2  $root/package.deb" | sha256sum -c -
  dpkg-deb -x "$root/package.deb" "$root"
}
fetch c/cross-toolchain-base/libc6-armhf-cross_2.28-7cross1_all.deb \
  97017bbefac6556df27f3416a66433e2ec58d5a81a7c9a183cbb0117a2ac2dff
fetch c/cross-toolchain-base/libc6-dev-armhf-cross_2.28-7cross1_all.deb \
  bafee4752190d38d500b7a95e55754e9592feaaf08f294582916360846eb0f65
fetch g/gcc-8-cross/libgcc1-armhf-cross_8.3.0-2cross1_all.deb \
  6ab8cb0e9014d077bb573bcf49bacbdd6521ae0ca09118a78c45dc0ca31de976

arm="$root/usr/arm-linux-gnueabihf"
export CARGO_TARGET_ARMV7_UNKNOWN_LINUX_GNUEABIHF_LINKER=arm-linux-gnueabihf-gcc
export CFLAGS_armv7_unknown_linux_gnueabihf="-isystem $arm/include"
cargo rustc --locked --profile ci --manifest-path cli/Cargo.toml \
  --target armv7-unknown-linux-gnueabihf --bin agent-browser -- \
  -C "link-arg=--sysroot=$root" -C "link-arg=-B$arm/lib/"

asset=agent-browser-linux-armv7
mkdir -p artifacts
cp cli/target/armv7-unknown-linux-gnueabihf/ci/agent-browser "artifacts/$asset"
timeout 120 bash scripts/smoke-armv7.sh "artifacts/$asset" "$arm"
cd artifacts
sha256sum "$asset" > "$asset.sha256"
