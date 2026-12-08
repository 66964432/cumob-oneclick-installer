// Reuse the upstream media package. This installer never generates media.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import readline from 'node:readline';
import { spawn, spawnSync } from 'node:child_process';

const [target, source, destination] = process.argv.slice(2);
const nonce = () => `${Date.now()}-${process.pid}`;
const exists = (file) => { try { fs.lstatSync(file); return true; } catch (e) { if (e.code !== 'ENOENT') throw e; return false; } };
const isObject = (value) => value !== null && typeof value === 'object' && !Array.isArray(value);

function copy(sourceDir, dest, names) {
  for (const name of names) {
    const file = path.join(sourceDir, name);
    if (exists(file)) fs.cpSync(file, path.join(dest, name), { recursive: true });
  }
}

function installSkill() {
  for (const name of ['SKILL.md', 'scripts/generate.mjs', 'scripts/generate-antigravity.mjs',
    'scripts/generate-image.mjs', 'scripts/generate-video.mjs']) {
    if (!exists(path.join(source, name))) throw new Error('Media package lacks the Antigravity launcher; update the Skill source.');
  }
  if (target === 'check-antigravity') {
    for (const kind of ['image', 'video']) {
      const result = spawnSync(process.execPath, [path.join(source, 'scripts/generate.mjs'), '--antigravity', kind, '--help'], { timeout: 15000 });
      if (result.status !== 0) throw new Error(`The Antigravity ${kind} launcher did not start.`);
    }
    return;
  }
  const configDir = path.dirname(path.resolve(destination));
  const skills = path.join(configDir, 'skills');
  const installed = path.join(skills, 'cumob-media-generation');
  fs.mkdirSync(skills, { recursive: true });
  const stage = fs.mkdtempSync(path.join(configDir, '.cumob-skill-'));
  let backup = '';
  try {
    copy(source, stage, ['SKILL.md', 'scripts', 'vendor-skills', 'video-models.json', 'VERSION', 'LICENSE', 'README.md', 'README.en.md']);
    if (exists(installed)) {
      backup = path.join(configDir, `cumob-media-generation.backup-${nonce()}`);
      fs.renameSync(installed, backup);
    }
    try { fs.renameSync(stage, installed); }
    catch (error) { if (backup) fs.renameSync(backup, installed); throw error; }
    console.log(`Antigravity Skill: ${installed}`);
    if (backup) console.log(`Previous Antigravity Skill: ${backup}`);
  } finally {
    fs.rmSync(stage, { recursive: true, force: true });
  }
}

function writePrivate(file, bytes) {
  fs.closeSync(fs.openSync(file, 'wx', 0o600));
  try {
    if (process.platform === 'win32') {
      const sidOutput = spawnSync('whoami.exe', ['/user', '/fo', 'csv', '/nh'], { encoding: 'utf8', windowsHide: true });
      const sid = sidOutput.status === 0 && sidOutput.stdout.match(/\bS-1-(?:\d+-)+\d+\b/)?.[0];
      if (!sid || spawnSync('icacls.exe', [file, '/inheritance:r', '/grant:r', `*${sid}:(F)`], { windowsHide: true }).status !== 0) {
        throw new Error('Could not restrict access to the Claude Desktop configuration.');
      }
    }
    fs.writeFileSync(file, bytes);
  } catch (error) {
    fs.rmSync(file, { force: true });
    throw error;
  }
}

function verifyMcp(entry, cwd) {
  return new Promise((resolve, reject) => {
    const env = { ...process.env };
    delete env.CUMOB_INSTALL_API_KEY;
    const child = spawn(process.execPath, [entry], { cwd, env, stdio: ['pipe', 'pipe', 'ignore'], windowsHide: true });
    const lines = readline.createInterface({ input: child.stdout });
    let finished = false;
    const finish = (ok) => {
      if (finished) return;
      finished = true;
      clearTimeout(timer);
      lines.close();
      child.kill();
      if (ok) resolve();
      else reject(new Error('Claude Desktop media MCP did not advertise both tools. Existing config was not changed.'));
    };
    const timer = setTimeout(() => finish(false), 15000);
    const send = (message) => child.stdin.write(`${JSON.stringify({ jsonrpc: '2.0', ...message })}\n`);
    child.on('error', () => finish(false));
    child.on('exit', () => finish(false));
    child.stdin.on('error', () => finish(false));
    lines.on('line', (line) => {
      try {
        const message = JSON.parse(line);
        if (message.id === 1 && message.result?.protocolVersion) {
          send({ method: 'notifications/initialized' });
          send({ id: 2, method: 'tools/list', params: {} });
        } else if (message.id === 2) {
          const names = message.result?.tools?.map((item) => item.name);
          finish(names?.includes('generate_image') && names.includes('generate_video'));
        } else if (message.error) finish(false);
      } catch { finish(false); }
    });
    send({ id: 1, method: 'initialize', params: { protocolVersion: '2024-11-05', capabilities: {}, clientInfo: { name: 'cumob-installer', version: '1.0.0' } } });
  });
}

async function installDesktop() {
  const configPath = path.resolve(destination);
  if (exists(configPath) && !fs.lstatSync(configPath).isFile()) throw new Error('Claude Desktop config must be a regular file.');
  const original = exists(configPath) ? fs.readFileSync(configPath, 'utf8') : null;
  let config;
  try { config = original === null ? {} : JSON.parse(original.replace(/^\uFEFF/, '')); }
  catch { throw new Error('Invalid Claude Desktop JSON; existing config was not changed.'); }
  if (!isObject(config) || ('mcpServers' in config && !isObject(config.mcpServers))) throw new Error('Invalid Claude Desktop MCP settings.');
  config.mcpServers ??= {};
  const baseUrl = process.env.CUMOB_MEDIA_INSTALL_URL;
  if (!/^https:\/\/api\.cumob\.(com|cn)\/v1$/.test(baseUrl)) throw new Error('Invalid CUMOB media endpoint.');
  const old = config.mcpServers['cumob-media']?.env;
  const key = process.env.CUMOB_INSTALL_API_KEY || (old?.CUMOB_BASE_URL === baseUrl ? old.CUMOB_API_KEY : '');
  if (typeof key !== 'string' || !/^[!-~]+$/.test(key)) throw new Error('Provide a CUMOB API Key: https://api.cumob.com/token');
  const upstream = path.join(source, 'mcp-server');
  for (const file of ['index.mjs', 'package.json', 'package-lock.json']) {
    if (!exists(path.join(upstream, file))) throw new Error('Media package does not contain the Claude Desktop MCP server and lockfile.');
  }
  const managed = path.join(path.dirname(configPath), 'cumob-media');
  fs.mkdirSync(managed, { recursive: true });
  const release = fs.mkdtempSync(path.join(managed, 'server-'));
  const serverDir = path.join(release, 'mcp-server');
  let committed = false;
  try {
    fs.mkdirSync(serverDir);
    copy(source, release, ['scripts', 'video-models.json', 'vendor-skills']);
    copy(upstream, serverDir, ['index.mjs', 'package.json', 'package-lock.json']);
    // The upstream lockfile includes mirror hosts. Use the user's npm registry
    // for tarballs while retaining the lockfile's exact versions and integrity.
    const installArgs = ['ci', '--omit=dev', '--ignore-scripts', '--no-audit', '--no-fund', '--replace-registry-host=always'];
    const windows = process.platform === 'win32';
    const npmCli = [path.dirname(process.execPath), ...(process.env.PATH || '').split(path.delimiter)]
      .filter(Boolean).map((dir) => path.join(dir, 'node_modules', 'npm', 'bin', 'npm-cli.js')).find(exists);
    if (windows && !npmCli) throw new Error('npm is required. Install Node.js with npm included.');
    const env = { ...process.env };
    delete env.CUMOB_INSTALL_API_KEY;
    const dependencies = spawnSync(windows ? process.execPath : 'npm', windows ? [npmCli, ...installArgs] : installArgs,
      { cwd: serverDir, env, timeout: 180000, windowsHide: true });
    if (dependencies.status !== 0) throw new Error('Could not install locked MCP dependencies. Check Node.js/npm and registry access.');
    const entry = path.join(serverDir, 'index.mjs');
    await verifyMcp(entry, serverDir);
    config.mcpServers['cumob-media'] = {
      command: process.execPath, args: [entry],
      env: { CUMOB_API_KEY: key, CUMOB_BASE_URL: baseUrl },
    };
    const temp = `${configPath}.cumob-${nonce()}.tmp`;
    const current = exists(configPath) ? fs.readFileSync(configPath, 'utf8') : null;
    if (current !== original) throw new Error('Claude Desktop config changed during installation. Quit the app and retry.');
    const backup = original === null ? '' : `${configPath}.cumob-backup-${nonce()}`;
    if (backup) writePrivate(backup, original);
    writePrivate(temp, `${JSON.stringify(config, null, 2)}\n`);
    try { fs.renameSync(temp, configPath); }
    finally { fs.rmSync(temp, { force: true }); }
    committed = true;
    console.log(`Claude Desktop MCP: ${configPath}`);
    if (backup) console.log(`Claude Desktop backup: ${backup}`);
    console.log('Restart Claude Desktop to load the media tools.');
  } finally { if (!committed) fs.rmSync(release, { recursive: true, force: true }); }
}

try {
  if (!source || !destination || Number(process.versions.node.split('.')[0]) < 18) throw new Error('A media source, destination, and Node.js 18+ are required.');
  if (target === 'claude-desktop') await installDesktop();
  else if (target === 'antigravity' || target === 'check-antigravity') installSkill();
  else throw new Error('Unknown media installation target.');
} catch (error) {
  // Do not surface parser output, command stderr, or raw credentials.
  console.error(`CUMOB media installer: ${error.code ? 'could not access or update required files.' : error.message}`);
  process.exitCode = 1;
}
