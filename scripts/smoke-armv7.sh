#!/usr/bin/env bash
# Exercise the distribution binary with an ARM daemon and host Chrome.
set -euo pipefail
binary="$(realpath "${1:?pass the ARMv7 executable}")"
sysroot="${2:?pass the ARM runtime root}"
scratch="$(mktemp -d)"
cleanup() {
  if [[ -n "${daemon:-}" ]]; then
    kill "$daemon" 2>/dev/null || true
    wait "$daemon" || true
  fi
  rm -rf -- "$scratch"
}
trap cleanup EXIT
export HOME="$scratch" AGENT_BROWSER_SOCKET_DIR="$scratch" AGENT_BROWSER_SESSION=smoke
export AGENT_BROWSER_LOW_MEMORY=1 AGENT_BROWSER_NO_VERSION_CHECK=1
export AGENT_BROWSER_MAX_SESSIONS=1 AGENT_BROWSER_IDLE_TIMEOUT_MS=90000
export AGENT_BROWSER_EXECUTABLE_PATH="${AGENT_BROWSER_EXECUTABLE_PATH:-$(command -v google-chrome)}"
unset AGENT_BROWSER_CDP AGENT_BROWSER_AUTO_CONNECT AGENT_BROWSER_PROVIDER
cd "$scratch"
arm=(qemu-arm -cpu cortex-a7 -L "$sysroot" "$binary")
version="$("${arm[@]}" --version)"
echo "$version"
if [[ -n "${AGENT_BROWSER_ARMV7_RELEASE:-}" ]]; then
  [[ "$version" == "agent-browser $AGENT_BROWSER_ARMV7_RELEASE" ]]
fi
tools="$("${arm[@]}" mcp <<'JSON'
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}
{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}
JSON
)"
[[ "$tools" == *"\"version\":\"${version#agent-browser }\""* ]]
for tool in open snapshot click close; do
  [[ "$tools" == *"\"agent_browser_$tool\""* ]]
done

# No host binfmt registration is needed when QEMU starts both processes.
echo '{"debug":false,"low_memory":true}' > smoke.config
AGENT_BROWSER_DAEMON=1 "${arm[@]}" > daemon.log 2>&1 &
daemon=$!
for ((i=0; i<150; i++)); do
  [[ -S smoke.sock ]] && break
  sleep 0.1
done
if [[ ! -S smoke.sock ]]; then
  cat daemon.log >&2
  exit 1
fi
page="$(printf '%s' '<button onclick="this.textContent=&quot;Done&quot;">Start</button>' | base64 -w0)"
"${arm[@]}" open "data:text/html;base64,$page"
snapshot="$("${arm[@]}" snapshot -i)"
[[ "$snapshot" =~ Start.*ref=(e[0-9]+) ]]
"${arm[@]}" click "@${BASH_REMATCH[1]}"
"${arm[@]}" snapshot -i | grep -F 'button "Done"'
if "${arm[@]}" tab new > tab.log 2>&1; then
  exit 1
fi
grep -F 'Low-memory mode blocks' tab.log
"${arm[@]}" close
wait "$daemon"
daemon=
