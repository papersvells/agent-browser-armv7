import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import {
  chmod,
  mkdir,
  mkdtemp,
  readFile,
  rm,
  stat,
  writeFile,
} from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const installer = fileURLToPath(new URL('../scripts/install-armv7.sh', import.meta.url));

async function setup(t) {
  const directory = await mkdtemp(join(tmpdir(), 'agent-browser-armv7-installer-'));
  t.after(() => rm(directory, { recursive: true, force: true }));
  const commands = join(directory, 'commands');
  await mkdir(commands);
  return { directory, commands };
}

async function fakeCommand(directory, name, body) {
  const path = join(directory, name);
  await writeFile(path, `#!/bin/sh\n${body}\n`);
  await chmod(path, 0o755);
  return path;
}

test('ARMv7 installer downloads the latest binary to INSTALL_DIR without compiling it', async (t) => {
  const { directory, commands } = await setup(t);
  const fixture = join(directory, 'binary');
  const urlLog = join(directory, 'download-url');
  const installDir = join(directory, 'install');
  const contents = '#!/bin/sh\nprintf "%s\\n" "$@"\n';
  await writeFile(fixture, contents);
  await fakeCommand(commands, 'uname', 'case "$1" in -s) echo Linux ;; -m) echo armv7l ;; *) exit 1 ;; esac');
  await fakeCommand(commands, 'dpkg', 'echo armhf');
  await fakeCommand(commands, 'getconf', 'echo "glibc 2.31"');
  await fakeCommand(commands, 'curl', `
while [ "$#" -gt 0 ]; do
  case "$1" in https://*) url="$1" ;; esac
  if [ "$1" = "--output" ]; then output="$2"; shift 2
  else shift
  fi
done
case "$url" in
  *.sha256) sha256sum "$FIXTURE" > "$output" ;;
  *) cp "$FIXTURE" "$output"; printf "%s" "$url" > "$URL_LOG" ;;
esac
`);

  const install = (...args) => spawnSync('bash', [installer, ...args], {
    encoding: 'utf8',
    env: {
      ...process.env,
      PATH: `${commands}:${process.env.PATH}`,
      HOME: directory,
      INSTALL_DIR: installDir,
      AGENT_BROWSER_CDP: '9222',
      FIXTURE: fixture,
      URL_LOG: urlLog,
    },
  });

  const result = install();
  assert.equal(result.status, 0, result.stderr);
  const installed = join(installDir, 'agent-browser');
  assert.equal(await readFile(installed, 'utf8'), contents);
  assert.equal((await stat(installed)).mode & 0o777, 0o755);
  assert.equal(
    await readFile(urlLog, 'utf8'),
    'https://github.com/papersvells/agent-browser-armv7/releases/latest/download/agent-browser-linux-armv7',
  );
  await writeFile(urlLog, '');
  await fakeCommand(commands, 'picoclaw', 'printf "%s\\n" "$@" > "$HOME/mcp-args"');
  const mcp = install('--mcp');
  assert.equal(mcp.status, 0, mcp.stderr);
  assert.equal(await readFile(urlLog, 'utf8'), '', 'unchanged binary must not download again');
  assert.equal(await readFile(join(directory, 'mcp-args'), 'utf8'),
    `mcp\nadd\nagent-browser\n--\n${installed}\n--low-memory\nmcp\n`);
  const updated = '#!/bin/sh\necho upgraded\n';
  await writeFile(fixture, updated);
  assert.equal(install().status, 0);
  assert.equal(await readFile(installed, 'utf8'), updated);
  const backup = join(installDir, '.agent-browser.previous');
  await writeFile(backup, 'corrupted');
  assert.match(install('--rollback').stderr, /Backup SHA-256 mismatch/);
  assert.equal(await readFile(installed, 'utf8'), updated);
  await writeFile(backup, contents);
  await fakeCommand(commands, 'curl', 'exit 42');
  assert.equal(install('--rollback').status, 0);
  assert.equal(await readFile(installed, 'utf8'), contents);
  assert.match(install('--rollback').stderr, /No previous/);
  assert.match(install('--check').stderr, /Missing MCP tool/);
  await writeFile(installed, `#!/bin/sh
if [ "$1" = "--version" ]; then echo test; exit; fi
read -r request
case "$request" in
  *tools/list*) echo '["agent_browser_open","agent_browser_snapshot","agent_browser_click","agent_browser_close"]' ;;
esac
`);
  assert.match(install('--check').stdout, /MCP tool discovery passed/);
});

test('PicoClaw launcher preserves paths and does not store remote endpoint credentials', async (t) => {
  const { directory, commands } = await setup(t);
  const workspace = join(directory, 'custom workspace');
  const fixture = await fakeCommand(directory, 'binary', 'printf "%s\\n" "$@"');
  await fakeCommand(commands, 'uname', 'if [ "$1" = -s ]; then echo Linux; else echo armv7l; fi');
  await fakeCommand(commands, 'dpkg', 'echo armhf');
  await fakeCommand(commands, 'getconf', 'echo "glibc 2.36"');
  await fakeCommand(commands, 'curl', `
while [ "$1" != "--output" ]; do url="$1"; shift; done
case "$url" in
  *.sha256) sha256sum "$FIXTURE" > "$2" ;;
  *) cp "$FIXTURE" "$2" ;;
esac
`);
  const pico = spawnSync('bash', [installer, '--picoclaw'], {
    encoding: 'utf8',
    env: {
      ...process.env,
      PATH: `${commands}:${process.env.PATH}`,
      HOME: directory,
      PICOCLAW_WORKSPACE: workspace,
      AGENT_BROWSER_CDP: 'https://private-endpoint.invalid',
      INSTALL_DIR: join(directory, 'bin with spaces'),
      FIXTURE: fixture,
    },
  });
  assert.equal(pico.status, 0, pico.stderr);
  assert.match(pico.stdout, /AGENT_BROWSER_CDP/);
  const skill = join(workspace, 'skills/agent-browser-armv7');
  for (const file of ['browser', 'SKILL.md']) {
    assert.doesNotMatch(await readFile(join(skill, file), 'utf8'), /private-endpoint/);
  }
  assert.doesNotMatch(pico.stdout + pico.stderr, /private-endpoint/);
  assert.match(await readFile(join(skill, 'SKILL.md'), 'utf8'), /name: agent-browser-armv7/);
  const run = spawnSync('./skills/agent-browser-armv7/browser', ['fill', '@e1', 'two words'], {
    cwd: workspace,
    encoding: 'utf8',
  });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(run.stdout, '--low-memory\nfill\n@e1\ntwo words\n');
});

test('a checksum mismatch preserves the installed binary on armhf with a 64-bit kernel', async (t) => {
  const { directory, commands } = await setup(t);
  const installed = join(directory, 'agent-browser');
  await writeFile(installed, 'previous version');
  await fakeCommand(commands, 'uname', 'if [ "$1" = -s ]; then echo Linux; else echo aarch64; fi');
  await fakeCommand(commands, 'dpkg', 'echo armhf');
  await fakeCommand(commands, 'getconf', 'echo "glibc 2.28"');
  await fakeCommand(commands, 'curl', `
while [ "$1" != "--output" ]; do shift; done
printf '%064d\\n' 0 > "$2"
`);
  const result = spawnSync('bash', [installer], {
    encoding: 'utf8',
    env: { ...process.env, PATH: `${commands}:${process.env.PATH}`, INSTALL_DIR: directory },
  });
  assert.equal(result.status, 1);
  assert.match(result.stderr, /SHA-256 mismatch/);
  assert.equal(await readFile(installed, 'utf8'), 'previous version');
});

test('ARMv7 installer rejects a non-ARMv7 host before downloading', async (t) => {
  const { directory, commands } = await setup(t);
  await fakeCommand(commands, 'uname', 'case "$1" in -s) echo Linux ;; -m) echo x86_64 ;; *) exit 1 ;; esac');

  const result = spawnSync('bash', [installer], {
    encoding: 'utf8',
    env: { ...process.env, PATH: `${commands}:${process.env.PATH}`, HOME: directory },
  });

  assert.equal(result.status, 1);
  assert.match(result.stderr, /requires ARMv7, detected x86_64/);
});

test('ARMv7 installer rejects glibc older than 2.28', async (t) => {
  const { directory, commands } = await setup(t);
  await fakeCommand(commands, 'uname', 'case "$1" in -s) echo Linux ;; -m) echo armv7l ;; *) exit 1 ;; esac');
  await fakeCommand(commands, 'dpkg', 'echo armhf');
  await fakeCommand(commands, 'getconf', 'echo "glibc 2.27"');

  const result = spawnSync('bash', [installer], {
    encoding: 'utf8',
    env: { ...process.env, PATH: `${commands}:${process.env.PATH}`, HOME: directory },
  });

  assert.equal(result.status, 1);
  assert.match(result.stderr, /requires glibc 2\.28 or newer/);
});

test('ARMv7 installer does not install an empty download', async (t) => {
  const { directory, commands } = await setup(t);
  const installDir = join(directory, 'install');
  await fakeCommand(commands, 'uname', 'case "$1" in -s) echo Linux ;; -m) echo armv7l ;; *) exit 1 ;; esac');
  await fakeCommand(commands, 'dpkg', 'echo armhf');
  await fakeCommand(commands, 'getconf', 'echo "glibc 2.31"');
  await fakeCommand(commands, 'curl', `
while [ "$#" -gt 0 ]; do
  if [ "$1" = "--output" ]; then output="$2"; shift 2; else shift; fi
done
: > "$output"
`);

  const result = spawnSync('bash', [installer], {
    encoding: 'utf8',
    env: { ...process.env, PATH: `${commands}:${process.env.PATH}`, HOME: directory, INSTALL_DIR: installDir },
  });

  assert.equal(result.status, 1);
  assert.match(result.stderr, /download was empty/);
  await assert.rejects(readFile(join(installDir, 'agent-browser')));
});
