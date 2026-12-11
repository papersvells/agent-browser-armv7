#!/usr/bin/env bash
set -euo pipefail

readonly repository="${AGENT_BROWSER_REPOSITORY:-papersvells/agent-browser-armv7}"
readonly asset="agent-browser-linux-armv7"
readonly install_dir="${INSTALL_DIR:-${HOME:?HOME must be set}/.local/bin}"

if [[ "$(uname -s)" != "Linux" ]]; then
  echo "agent-browser ARMv7 installer supports Linux only." >&2
  exit 1
fi

machine="$(uname -m)"
if [[ "$machine" != "armv7l" && "$machine" != "armv7" ]]; then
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

glibc_version="$(getconf GNU_LIBC_VERSION 2>/dev/null | awk '{print $2}')"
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
trap 'rm -f "$temporary_file"' EXIT

if command -v curl >/dev/null 2>&1; then
  curl --fail --location --silent --show-error "$download_url" --output "$temporary_file"
elif command -v wget >/dev/null 2>&1; then
  wget -q -O "$temporary_file" "$download_url"
else
  echo "Install curl or wget to download agent-browser." >&2
  exit 1
fi

if [[ ! -s "$temporary_file" ]]; then
  echo "The ARMv7 binary download was empty." >&2
  exit 1
fi

chmod 755 "$temporary_file"
mv "$temporary_file" "${install_dir}/agent-browser"
trap - EXIT

echo "Installed agent-browser to ${install_dir}/agent-browser"
if [[ ":$PATH:" != *":${install_dir}:"* ]]; then
  echo "Add ${install_dir} to PATH to run agent-browser."
fi
