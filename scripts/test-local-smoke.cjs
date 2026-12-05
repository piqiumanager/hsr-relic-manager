// Exercises the production service with an isolated data directory and no game input.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const net = require('node:net');
const path = require('node:path');
const readline = require('node:readline');
const { spawn } = require('node:child_process');

const root = path.resolve(process.argv[2] || path.join(__dirname, '..'));
const scratch = path.join(path.resolve(__dirname, '..'), 'work');
fs.mkdirSync(scratch, { recursive: true });
const data = fs.mkdtempSync(path.join(scratch, 'local-smoke-'));
const id = 'live-20261205-000000-c0ffee00';
const job = path.join(data, 'marker-runs', id);
fs.mkdirSync(job, { recursive: true });
function write(file, value) {
  fs.writeFileSync(file, JSON.stringify(value));
}
write(path.join(data, 'active-loadout.json'), { id, pid: -1, recoveryAttempt: 0 });
write(path.join(job, 'plan.json'), { loadout: true, upgrade: true, accountUid: '900000001', gameSession: '1:2:3' });
write(path.join(job, 'loadout.json'), { characters: [], relics: [] });
// The saved account-mismatch state prevents any attempt to open a real game worker.
write(path.join(job, 'status.json'), { state: 'failed', requiresBagRead: true, confirmedSteps: 1, marked: 2 });
fs.writeFileSync(path.join(job, 'enhancements.jsonl'), JSON.stringify({
  to: 15, action: 'keep', observation: { testId: 'confirmed' },
}) + '\n');

function start(extra = []) {
  const child = spawn('powershell.exe', [
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(root, 'server.ps1'),
    '-NoBrowser', '-DataRoot', data, ...extra,
  ], { windowsHide: true });
  const ended = new Promise(resolve => child.once('exit', resolve));
  child.stderr.on('data', bytes => process.stderr.write(bytes));
  const url = new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(Error('Local service startup timed out')), 12000);
    child.once('error', error => { clearTimeout(timer); reject(error); });
    child.once('exit', () => { clearTimeout(timer); reject(Error('Local service exited before startup')); });
    const lines = readline.createInterface({ input: child.stdout });
    lines.on('line', line => {
      if (!line.startsWith('RELIC_URL=')) return;
      clearTimeout(timer);
      resolve(new URL(line.slice(10)));
    });
  });
  return { child, ended, url };
}

function startOwner() {
  const child = spawn('powershell.exe', ['-NoProfile', '-Command',
    '[Console]::WriteLine([Diagnostics.Process]::GetCurrentProcess().StartTime.ToUniversalTime().Ticks); [Threading.Thread]::Sleep(60000)',
  ], { windowsHide: true });
  const ticks = new Promise((resolve, reject) => {
    const lines = readline.createInterface({ input: child.stdout });
    lines.once('line', line => resolve(line.trim()));
    child.once('error', reject);
    child.once('exit', () => reject(Error('Isolated parent process exited before startup')));
  });
  return { child, ticks };
}

async function smokeBrowser(url) {
  if (!process.env.HSR_PLAYWRIGHT_MODULE) return;
  const { chromium } = require(process.env.HSR_PLAYWRIGHT_MODULE);
  const browser = await chromium.launch({
    headless: true,
    ...(process.env.HSR_CHROME ? { executablePath: process.env.HSR_CHROME } : {}),
  });
  try {
    const page = await browser.newPage();
    await page.route('**/*', route =>
      new URL(route.request().url()).origin === url.origin ? route.continue() : route.abort());
    await page.goto(url.href, { timeout: 12000 });
    await page.waitForFunction(() =>
      window.RelicDesk && document.getElementById('phase')?.textContent === '正在恢复' &&
      document.getElementById('mode').value === 'loadout', null, { timeout: 12000 });
    console.log('Real local page smoke passed: browser rendered and attached to the recovered loadout.');
  } finally {
    await browser.close();
  }
}

(async () => {
  const sockets = [];
  let server = start(), owner, standby;
  try {
    let url = await server.url;
    // Browsers can preconnect several sockets before sending a document request.
    for (let i = 0; i < 4; i++) {
      const socket = net.createConnection({ host: url.hostname, port: Number(url.port) });
      sockets.push(socket);
      await new Promise((resolve, reject) => { socket.once('connect', resolve); socket.once('error', reject); });
    }
    let response = await fetch(url, { signal: AbortSignal.timeout(2500) });
    assert.equal(response.status, 200);
    let token = (await response.text()).match(/token:"([a-f0-9]{32})"/)?.[1];
    assert.ok(token, 'Desktop document includes local session token');
    const request = async (route, body) => {
      const res = await fetch(new URL('api/' + route, url), {
        method: body === undefined ? 'GET' : 'POST',
        headers: { 'X-Relic-Token': token, 'Content-Type': 'application/json' },
        body: body === undefined ? undefined : JSON.stringify(body),
        signal: AbortSignal.timeout(5000),
      });
      assert.equal(res.status, 200, route);
      return res.json();
    };
    assert.equal((await request('health')).state, 'ok');
    assert.equal((await request('marker/status')).state, 'recovering');
    assert.equal((await request('loadout/run')).enhanced[0].testId, 'confirmed');
    await smokeBrowser(url);
    await request('exit', {});
    await server.ended;
    assert.ok(fs.existsSync(path.join(job, 'pause')), 'Closing the service pauses the loadout for reopening');
    assert.equal(fs.existsSync(path.join(job, 'stop')), false, 'Closing and explicit Stop have different meanings');
    owner = startOwner();
    server = start(['-ParentProcessId', String(owner.child.pid), '-ParentStartTicks', await owner.ticks]);
    url = await server.url;
    response = await fetch(url, { signal: AbortSignal.timeout(5000) });
    token = (await response.text()).match(/token:"([a-f0-9]{32})"/)?.[1];
    assert.ok(token);
    assert.equal((await request('marker/status')).confirmedSteps, 1);
    assert.equal((await request('loadout/run')).enhanced[0].testId, 'confirmed');
    standby = start();
    const joined = await Promise.race([standby.url.then(() => true), new Promise(resolve => setTimeout(() => resolve(false), 1500))]);
    assert.equal(joined, false, 'A second service waits for the original owner of this data directory');
    owner.child.kill();
    await server.ended;
    server = standby;
    url = await server.url;
    response = await fetch(url, { signal: AbortSignal.timeout(5000) });
    token = (await response.text()).match(/token:"([a-f0-9]{32})"/)?.[1];
    assert.ok(token);
    assert.equal((await request('marker/status')).confirmedSteps, 1);
    await request('marker/stop', {});
    assert.equal((await request('marker/status')).state, 'stopped');
    await request('exit', {});
    await server.ended;
    console.log('Production service smoke passed: idle preconnections, pause/reopen, desktop crash handoff, confirmed report, explicit stop; game input: 0.');
  } finally {
    for (const socket of sockets) socket.destroy();
    if (server.child.exitCode === null) server.child.kill();
    if (owner?.child.exitCode === null) owner.child.kill();
    if (standby !== server && standby?.child.exitCode === null) standby.child.kill();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
