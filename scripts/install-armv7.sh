#!/usr/bin/env bash
set -euo pipefail

readonly repository="papersvells/agent-browser-armv7"
readonly asset="agent-browser-linux-armv7"
readonly install_dir="${INSTALL_DIR:-${HOME:?HOME must be set}/.local/bin}"

if [[ "$(uname -s)" != "Linux" ]]; then
  echo "agent-browser ARMv7 installer supports Linux only." >&2
  exit 1
fi

machine="$(uname -m)"
if [[ "$machine" != "armv7l" && "$machine" != "armv7" && "$machine" != "armv8l" && "$machine" != "aarch64" ]]; then
  echo "agent-browser ARMv7 installer requires ARMv7, detected $machine." >&2
  exit 1
fi

if command -v dpkg >/dev/null 2>&1; then
  debian_arch="$(dpkg --print-architecture)"
  if [[ "$debian_arch" != "armhf" ]]; then
    echo "agent-browser ARMv7 binary requires the Linux hard-float ABI (armhf); detected $debian_arch." >&2
    exit 1
  fi
elif [[ ! -e /lib/ld-linux-armhf.so.3 && ! -e /lib/arm-linux-gnueabihf/ld-linux-armhf.so.3 ]]; then
  echo "agent-browser ARMv7 binary requires Linux hard-float ABI (armhf)." >&2
  exit 1
fi

glibc_version="$(getconf GNU_LIBC_VERSION 2>/dev/null || true)"
glibc_version="${glibc_version#glibc }"
if [[ ! "$glibc_version" =~ ^[0-9]+\.[0-9]+$ ]]; then
  echo "Could not detect the system glibc version." >&2
  exit 1
fi
glibc_major="${glibc_version%%.*}"
glibc_minor="${glibc_version#*.}"
if ((glibc_major < 2 || (glibc_major == 2 && glibc_minor < 28))); then
  echo "agent-browser ARMv7 requires glibc 2.28 or newer; detected $glibc_version." >&2
  exit 1
fi

download_url="https://github.com/${repository}/releases/latest/download/${asset}"
mkdir -p "$install_dir"
temporary_file="$(mktemp "${install_dir}/.agent-browser.XXXXXX")"
trap 'rm -f "$temporary_file" "$temporary_file.sha256"' EXIT

download() {
  if command -v curl >/dev/null 2>&1; then
    curl --fail --location --silent --show-error "$1" --output "$2"
  elif command -v wget >/dev/null 2>&1; then
    wget -O "$2" "$1"
  else
    echo "Install curl or wget to download agent-browser." >&2
    exit 1
  fi
}

download "$download_url" "$temporary_file"
if [[ ! -s "$temporary_file" ]]; then
  echo "The ARMv7 binary download was empty." >&2
  exit 1
fi

download "$download_url.sha256" "$temporary_file.sha256"
read -r expected _ < "$temporary_file.sha256"
actual="$(sha256sum < "$temporary_file")"
if [[ ! "$expected" =~ ^[0-9a-f]{64}$ || "$expected" != "${actual%% *}" ]]; then
  echo "ARMv7 SHA-256 mismatch. Installation aborted." >&2
  exit 1
fi

chmod 755 "$temporary_file"
"$temporary_file" --version
mv -fT "$temporary_file" "${install_dir}/agent-browser"

echo "Installed agent-browser to ${install_dir}/agent-browser"
if [[ ":$PATH:" != *":${install_dir}:"* ]]; then
  echo "Add ${install_dir} to PATH to run agent-browser."
fi
