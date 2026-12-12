# agent-browser for Raspberry Pi (ARMv7)

Control headless Chromium from the shell or [PicoClaw](https://github.com/sipeed/picoclaw) on **32-bit Raspberry Pi OS**. This fork of [Vercel Labs' agent-browser](https://github.com/vercel-labs/agent-browser) publishes a prebuilt ARMv7 executable with a low-memory profile and a built-in MCP server. You don't need Node.js, Rust, or a local build on the Pi.

[Latest ARMv7 release](https://github.com/papersvells/agent-browser-armv7/releases/latest) · [Install](#install) · [Connect PicoClaw](#connect-picoclaw) · [Troubleshooting](#troubleshooting) · [Commands](#commands)

**Test coverage:** The ARMv7 executable has run under Cortex-A7 emulation with a 1 GiB memory limit and a browser on the host. PicoClaw 0.3.1 discovered 36 MCP tools in a separate Linux x64 test. Running PicoClaw and Chromium together on a physical Raspberry Pi 2B still needs verification.

## Install

Check the operating system first. You need an ARMv7-compatible CPU, `armhf` userspace, and glibc 2.28 or newer.

```bash
dpkg --print-architecture   # expect armhf
getconf GNU_LIBC_VERSION    # expect glibc 2.28 or later
```

If you see `arm64`, use the [upstream installation instructions](https://agent-browser.dev/installation). On ARMv7, skip `agent-browser install` because Chrome for Testing has no ARMv7 build. For a [remote browser](#use-a-remote-browser), install only `curl` on the Pi. For local browsing, install both packages:

```bash
sudo apt update
sudo apt install -y chromium curl
```

Run the following as the account that runs PicoClaw. For [automatic MCP registration](#mcp-server), add `--mcp` to the `bash` command. For the [workspace skill](#workspace-skill), use `--picoclaw` instead.

```bash
curl -fsSL https://github.com/papersvells/agent-browser-armv7/releases/latest/download/install-armv7.sh -o install-armv7.sh &&
  bash install-armv7.sh
export PATH="$HOME/.local/bin:$PATH"
agent-browser --version
```

The [installer](scripts/install-armv7.sh) verifies the [binary](https://github.com/papersvells/agent-browser-armv7/releases/latest/download/agent-browser-linux-armv7) against the published [SHA-256 checksum](https://github.com/papersvells/agent-browser-armv7/releases/latest/download/agent-browser-linux-armv7.sha256) and runs `--version` before replacing `~/.local/bin/agent-browser`. Add the `export` line to `~/.profile` if new shells can't find the command.

## Quick start

Run `bash install-armv7.sh --check` to see the architecture, glibc version, available RAM, free swap, and CLI version. It checks the browser version or reports a configured `AGENT_BROWSER_CDP` endpoint, then verifies MCP tool discovery. It doesn't connect to a remote browser or load a page.

For a local benchmark, close active sessions and run `bash install-armv7.sh --benchmark`. It times the offline interaction below in a separate session and samples system-wide available RAM before, during, and after the test. These samples include other processes and don't measure peak Chromium memory.

Test Chromium without an internet connection. This page contains one button that changes its label when clicked.

```bash
agent-browser open 'data:text/html,%3Cbutton%20onclick%3D%22this.textContent%3D%27Done%27%22%3EStart%3C/button%3E'
agent-browser snapshot -i
agent-browser click @e1
agent-browser snapshot -i
agent-browser close
```

The first snapshot should show `button "Start" [ref=e1]` and the second should show `button "Done"`. Use the ref from your snapshot if it differs. Take a new snapshot after navigation or a page change. Omit `-i` to include page text.

## Connect PicoClaw

Choose one integration. Use the built-in Model Context Protocol (MCP) server for structured tools, or the workspace skill if your agent runs shell commands. For public page text, ask PicoClaw to try `web_fetch` first when available. The ARMv7 skill includes this instruction so a successful fetch avoids starting Chromium.

### MCP server

If your PicoClaw version supports `picoclaw mcp add`, run the installer with `--mcp` once. It registers `agent-browser` using PicoClaw's own CLI and enables MCP. It declines to overwrite an existing entry. Check the connection with:

```bash
bash install-armv7.sh --mcp
picoclaw mcp test agent-browser
```

For manual setup instead, merge this example into PicoClaw's `~/.picoclaw/config.json`. Keep your existing tools and servers. Replace `/home/pi/.local/bin/agent-browser` with the output of `command -v agent-browser` for the service account.

```json
{
  "tools": {
    "mcp": {
      "enabled": true,
      "servers": {
        "agent-browser": {
          "enabled": true,
          "type": "stdio",
          "command": "/home/pi/.local/bin/agent-browser",
          "args": ["--low-memory", "mcp"]
        }
      }
    }
  }
}
```

Restart PicoClaw and ask it to open `https://example.com`, read the heading, and close the browser. Expect **Example Domain**. PicoClaw starts the server over standard input and output. It exposes tools such as `agent_browser_open` and `agent_browser_snapshot`, which have different names from Playwright MCP tools. See [PicoClaw's tool configuration](https://github.com/sipeed/picoclaw/blob/main/docs/reference/tools_configuration.md).

### Workspace skill

If you chose the skill, run the downloaded installer with `--picoclaw` once. Set `PICOCLAW_WORKSPACE` before installation if you use a custom workspace.

```bash
bash install-armv7.sh --picoclaw
cd "${PICOCLAW_WORKSPACE:-$HOME/.picoclaw/workspace}"
./skills/agent-browser-armv7/browser --version
```

Restart PicoClaw to load `skills/agent-browser-armv7/SKILL.md`. Its `exec` tool needs permission to run the launcher from the workspace. The launcher passes `--low-memory` on every call.

## Run on 1 GiB of RAM

On 32-bit ARM Linux with at most 1 GiB of RAM, the CLI enables `--low-memory` automatically. To keep the profile consistent on other machines, set `AGENT_BROWSER_LOW_MEMORY=1` in the agent's environment. Set it to `0` to opt out of automatic detection. Switching profiles restarts the daemon.

The profile defaults to one session per socket directory and closes it after 90 seconds of inactivity. It rejects `tab new`, `window new`, and `click --new-tab`. On Linux, it refuses to start local Chromium when `MemAvailable` is below 192 MiB. This check doesn't limit memory after launch. Prefer text snapshots and close the browser after each task.

### Use a remote browser

To keep Chromium off the Pi, use a dedicated browser on another computer. The installer downloads only the CLI. This example assumes a private tunnel already forwards port `9222` on the Pi to the browser's Chrome DevTools Protocol (CDP) endpoint. Keep the debugging port private because it grants control of the browser.

Start with a fresh session. Run these commands on the Pi, then repeat the [quick start](#quick-start) in the same shell:

```bash
agent-browser close
export AGENT_BROWSER_CDP=9222
```

For the workspace skill, set `AGENT_BROWSER_CDP` in the PicoClaw service environment. For MCP, add this field alongside `command` and `args` in the `agent-browser` server object:

```json
{ "env": { "AGENT_BROWSER_CDP": "9222" } }
```

Restart PicoClaw. The low-memory profile limits CLI sessions and explicit tab creation, but it can't change the launch flags of an already running browser.

## Update

Finish active tasks and close the browser first. If your version predates rollback support, download and run the latest installer from [Install](#install) once to back up your current binary. After that, use:

```bash
agent-browser close
agent-browser upgrade
agent-browser --version
bash install-armv7.sh --check
```

The installer checks the published digest first and skips the binary download when it matches. A replacement keeps one previous executable in the installation directory. `--version` includes the ARMv7 release suffix. To refresh the skill, download the latest installer again and run it with `--picoclaw`. Restart PicoClaw after updating.

### Roll back offline

Stop active tasks and close the session. Run `bash install-armv7.sh --rollback` as the original user with the same `INSTALL_DIR`. The installer verifies the backup checksum and runs `--version` before restoring it. This consumes the backup and leaves PicoClaw settings and skills in place. Restart PicoClaw.

### Uninstall

Close the browser. If you registered the server, run `picoclaw mcp remove agent-browser`. Remove `agent-browser`, `.agent-browser.previous`, and `.agent-browser.previous.sha256` from the installation directory (default `~/.local/bin`). If you installed the skill, remove only its `browser` and `SKILL.md` files from `skills/agent-browser-armv7` in the workspace. Restart PicoClaw.

## Troubleshooting

| Symptom | What to check |
|---|---|
| Chromium isn't found | Run `command -v chromium \|\| command -v chromium-browser`. Set `AGENT_BROWSER_EXECUTABLE_PATH` to the result in the shell or service environment. |
| PicoClaw can't start MCP | Run the absolute path from `command` with `--version` as the PicoClaw user. Check both `enabled` fields. |
| Session limit reached | Reuse the active session or run `agent-browser --session NAME close` with the session name from the error. |
| Low-memory mode refuses to launch | Run `bash install-armv7.sh --check`. Free RAM or [use a remote browser](#use-a-remote-browser). Free swap doesn't count toward the launch threshold. |
| `Skills directory not found` | The standalone binary doesn't include the upstream skill library. Use the [PicoClaw skill](#workspace-skill) or read the [core instructions](skill-data/core/SKILL.md). |

## Commands

Run `agent-browser --help` for the full list, or `agent-browser <command> --help` for one command.

| Group | Commands | Docs |
|---|---|---|
| Navigate and read | `open`, `back`, `forward`, `reload`, `read`, `snapshot`, `get`, `is` | [Core](https://agent-browser.dev/commands#core), [Snapshots](https://agent-browser.dev/snapshots) |
| Interact | `click`, `dblclick`, `fill`, `type`, `press`, `keyboard`, `hover`, `focus`, `select`, `check`, `uncheck`, `scroll`, `drag`, `upload`, `mouse`, `find` | [Core](https://agent-browser.dev/commands#core), [Find elements](https://agent-browser.dev/commands#find-elements) |
| Wait | `wait` | [Wait](https://agent-browser.dev/commands#wait) |
| Capture | `screenshot`, `pdf`, `record`, `download`, `diff` | [Recording](https://agent-browser.dev/recording), [Diffing](https://agent-browser.dev/diffing), [Files](https://agent-browser.dev/files) |
| Page and network state | `cookies`, `storage`, `network`, `set`, `clipboard`, `eval`, `pushstate` | [Network](https://agent-browser.dev/network), [Settings](https://agent-browser.dev/commands#settings) |
| Tabs, frames, and dialogs | `tab`, `frame`, `dialog` | [Tabs and frames](https://agent-browser.dev/commands#tabs-frames) |
| Debug and performance | `console`, `errors`, `highlight`, `inspect`, `trace`, `profiler`, `vitals`, `react`, `a11y` | [Debugging](https://agent-browser.dev/debugging), [Profiler](https://agent-browser.dev/profiler), [React](https://agent-browser.dev/react) |
| Sessions and auth | `session`, `state`, `auth`, `profiles`, `confirm`, `deny` | [Sessions](https://agent-browser.dev/sessions), [Security](https://agent-browser.dev/security) |
| Agents and integrations | `skills`, `mcp`, `webmcp`, `flow`, `chat`, `batch`, `plugin` | [Skills](https://agent-browser.dev/skills), [WebMCP](https://agent-browser.dev/webmcp), [Plugins](https://agent-browser.dev/plugins) |
| Observe | `stream`, `dashboard` | [Streaming](https://agent-browser.dev/streaming), [Dashboard](https://agent-browser.dev/dashboard) |
| Setup | `install`, `upgrade`, `doctor`, `connect`, `close` | [Installation](https://agent-browser.dev/installation) |

See [this fork's configuration guide](docs/content/docs/configuration.mdx) for flags, environment variables, and `agent-browser.json`.

## Platforms

This fork publishes Linux ARMv7 builds through GitHub Releases. For macOS, Windows, Linux x64, or Linux ARM64, see the [upstream packages and installation guide](https://agent-browser.dev/installation).

## Development

The [release workflow](.github/workflows/release.yml) runs [the ARMv7 cross-build script](scripts/build-armv7.sh) and checks compatibility with glibc 2.28. To build for a development machine with Chrome for Testing support, use Node.js 24 or later, pnpm 11 or later, and Rust:

```bash
pnpm install
pnpm build:source               # builds the dashboard and the native CLI
pnpm link --global
agent-browser install
```

Run the Rust checks from `cli/`:

```bash
cargo fmt -- --check
cargo clippy
cargo test
cargo test e2e -- --ignored --test-threads=1   # launches real headless Chrome
```

[AGENTS.md](AGENTS.md) lists the files to update with each change, the docs checks, and the release process.

## Documentation

- [agent-browser.dev](https://agent-browser.dev): introduction, guides, and reference
- [Commands](https://agent-browser.dev/commands) and [Configuration](https://agent-browser.dev/configuration)
- [Security](https://agent-browser.dev/security): the auth vault, domain allowlists, action policies, and content boundaries
- [Next.js and Vercel](https://agent-browser.dev/next) and [eve](https://agent-browser.dev/eve): running agent-browser in Vercel Sandbox and eve agents
- [ARMv7 releases](https://github.com/papersvells/agent-browser-armv7/releases) and [upstream changelog](CHANGELOG.md)

## License

[Apache-2.0](LICENSE)
