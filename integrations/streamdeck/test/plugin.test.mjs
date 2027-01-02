// The plugin against a simulated Stream Deck and the real Sleevetug app. No hardware is involved.
//   ../../app/scripts/build-app.sh && ../build.sh && node --test plugin.test.mjs
// SLEEVETUG_APP overrides the app under test. It runs with a throwaway SLEEVETUG_HOME.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawn, execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { createServer } from 'node:http';
import { existsSync, mkdtempSync, mkdirSync, writeFileSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const app = process.env.SLEEVETUG_APP || join(homedir(), 'Library/Caches/SleevetugBuild/stage/Sleevetug.app');
const tug = join(app, 'Contents/Helpers/tug');
const plugin = join(dirname(fileURLToPath(import.meta.url)), '../com.sleevetug.deck.sdPlugin/bin/plugin.js');
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
const squash = (text) => text.replace(/\s/g, '').toLowerCase();

/** The Stream Deck side of the protocol: a WebSocket server, just enough of it. */
async function fakeStreamDeck() {
  const received = [];
  let socket;
  const server = createServer();
  server.on('upgrade', (request, connection) => {
    const accept = createHash('sha1').update(request.headers['sec-websocket-key'] + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
    connection.write(`HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`);
    socket = connection;
    let buffer = Buffer.alloc(0);
    connection.on('data', (chunk) => {
      buffer = Buffer.concat([buffer, chunk]);
      for (;;) {
        if (buffer.length < 2) return;
        let length = buffer[1] & 0x7f, at = 2;
        if (length === 126) { if (buffer.length < 4) return; length = buffer.readUInt16BE(2); at = 4; }
        else if (length === 127) { if (buffer.length < 10) return; length = Number(buffer.readBigUInt64BE(2)); at = 10; }
        if (buffer.length < at + 4 + length) return;
        const mask = buffer.subarray(at, at + 4), payload = Buffer.from(buffer.subarray(at + 4, at + 4 + length));
        for (let i = 0; i < payload.length; i++) payload[i] ^= mask[i % 4];
        if ((buffer[0] & 0x0f) === 1) received.push(JSON.parse(payload.toString()));
        buffer = buffer.subarray(at + 4 + length);
      }
    });
    connection.on('error', () => {});
  });
  await new Promise((done) => server.listen(0, '127.0.0.1', done));

  const send = (message) => {
    const body = Buffer.from(JSON.stringify(message));
    const head = body.length < 126 ? Buffer.from([0x81, body.length]) : Buffer.from([0x81, 126, body.length >> 8, body.length & 0xff]);
    socket.write(Buffer.concat([head, body]));
  };
  const until = async (what, check, ms = 12_000) => {
    const end = Date.now() + ms;
    for (;;) {
      const value = check();
      if (value) return value;
      if (Date.now() > end) assert.fail(`timed out waiting for ${what}`);
      await sleep(50);
    }
  };
  /** The words on a key right now, run together: how they are laid out is the designer's business. */
  const face = (context) => {
    const last = received.findLast((m) => m.event === 'setImage' && m.context === context);
    if (!last) return '';
    const prefix = 'data:image/svg+xml,';
    assert.ok(last.payload.image.startsWith(prefix), 'keys are SVG data URIs');
    const svg = decodeURIComponent(last.payload.image.slice(prefix.length));
    assert.ok(svg.startsWith('<svg '));
    return squash([...svg.matchAll(/<text[^>]*>([^<]*)<\/text>/g)].map((m) => m[1]).join(''));
  };
  let device = 0;
  return {
    port: server.address().port, received, until, face, send,
    /** Waits until every one of these is on the key. */
    async shows(context, ...words) {
      const there = () => words.every((word) => face(context).includes(squash(word)));
      try { await until(`${context} to show ${words}`, there, 20_000); }
      catch (error) { assert.fail(`${error.message}; it shows "${face(context)}"`); }
    },
    appear(context, action, { column = 0, row = 0, settings = {} } = {}) {
      send({ event: 'willAppear', action: `com.sleevetug.deck.${action}`, context, device: 'simulated', payload: { controller: 'Keypad', settings, coordinates: { column, row } } });
    },
    /** Press a key and return how the plugin answered. */
    async press(context) {
      const from = received.length;
      send({ event: 'keyDown', context, action: '', device, payload: {} });
      send({ event: 'keyUp', context, action: '', device, payload: {} });
      return until(`an answer to pressing ${context}`, () => received.slice(from).find((m) => m.event === 'openUrl' || (m.context === context && /^show/.test(m.event))));
    },
    /** Hold a key down until the plugin answers, then let go. */
    async hold(context) {
      const from = received.length;
      send({ event: 'keyDown', context, action: '', device, payload: {} });
      const answer = await until(`an answer to holding ${context}`, () => received.slice(from).find((m) => m.context === context && /^show/.test(m.event)));
      send({ event: 'keyUp', context, action: '', device, payload: {} });
      return { ...answer, drawn: received.slice(from).filter((m) => m.event === 'setImage' && m.context === context).length };
    },
    close() { socket?.destroy(); server.close(); },
  };
}

test('the plugin against a simulated Stream Deck and the real deck server', { timeout: 120_000 }, async (t) => {
  assert.ok(existsSync(tug), `build the app first: ${tug} is missing`);
  const root = mkdtempSync(join(tmpdir(), 'sleevetug-deck-'));
  const home = join(root, 'home'), project = join(root, 'shop');
  mkdirSync(home, { mode: 0o700 });
  mkdirSync(project);
  const env = { ...process.env, SLEEVETUG_HOME: home };
  writeFileSync(join(home, 'settings.json'), JSON.stringify({
    answerFromApp: true,
    claudeAnswerSeconds: 60,
    deck: { enabled: true, port: 0 },
    savedCommands: [{ id: 'build', name: 'Build', command: 'sleep 2', directory: project, onDeck: true }],
  }));
  execFileSync(tug, ['true'], { env, cwd: project, stdio: 'ignore' });

  const children = [];
  const launch = (command, args, options = {}) => {
    const child = spawn(command, args, { env, stdio: 'ignore', ...options });
    children.push(child);
    return child;
  };
  const startApp = () => launch(join(app, 'Contents/MacOS/Sleevetug'), ['-ui.welcomed', 'YES']);
  const host = await fakeStreamDeck();
  t.after(() => { children.forEach((c) => c.kill()); host.close(); });

  launch(process.execPath, [plugin, '-port', String(host.port), '-pluginUUID', 'UUID', '-registerEvent', 'registerPlugin', '-info', '{}'], { stdio: 'inherit' });
  await host.until('registration', () => host.received.find((m) => m.event === 'registerPlugin' && m.uuid === 'UUID'));

  host.appear('next', 'next');
  host.appear('run1', 'run', { column: 1 });
  host.appear('run2', 'run', { column: 2 });
  host.appear('saved', 'saved', { column: 3 });
  host.appear('allow', 'allow', { row: 1 });
  host.appear('deny', 'deny', { row: 1, column: 1 });
  host.appear('catchup', 'catchup', { row: 1, column: 2 });

  // The app is not running yet.
  await host.shows('next', 'Open Sleevetug');
  const offline = await host.press('next');
  assert.equal(offline.event, 'openUrl');
  assert.equal(offline.payload.url, 'sleevetug://panel');

  const first = startApp();
  await host.shows('run1', 'shop');
  await host.shows('next', 'shop succeeded');
  await host.shows('saved', 'Build', 'shop');
  await host.shows('allow', 'nothing waiting');
  await host.shows('catchup', 'Nothing new');
  assert.equal(host.face('run2'), '', 'there is only one run, so the second slot is blank');
  assert.equal((await host.press('next')).event, 'showOk');

  // Start a saved command from its key and watch it finish.
  assert.equal((await host.press('saved')).event, 'showOk');
  await host.shows('saved', 'Running');
  await host.shows('saved', 'Done');
  await host.shows('run2', 'shop');

  // A chosen slot number wins over position.
  host.send({ event: 'didReceiveSettings', context: 'run2', action: 'com.sleevetug.deck.run', device: 'simulated', payload: { settings: { slot: 1 } } });
  await host.until('both slots to match', () => host.face('run2') === host.face('run1'));

  host.send({ event: 'sendToPlugin', context: 'saved', action: 'com.sleevetug.deck.saved', payload: { ask: 'saved' } });
  const offered = await host.until('the command list', () => host.received.find((m) => m.event === 'sendToPropertyInspector'));
  assert.deepEqual(offered.payload.saved, [{ id: 'build', name: 'Build', project: 'shop' }]);

  /** A real `tug hook claude` waiting for permission, as Claude Code would run it. */
  const ask = (session, command) => {
    const hook = spawn(tug, ['hook', 'claude'], { env, cwd: project, stdio: ['pipe', 'pipe', 'inherit'] });
    children.push(hook);
    let output = '';
    hook.stdout.on('data', (d) => { output += d; });
    const answered = new Promise((done) => hook.on('close', () => done(output)));
    hook.stdin.end(JSON.stringify({ session_id: session, cwd: project, hook_event_name: 'PermissionRequest', tool_name: 'Bash', tool_input: { command } }));
    return answered;
  };
  const decision = (output) => JSON.parse(output).hookSpecificOutput.decision.behavior;

  // Short request: shown in full on the key, holding allows it, but not the instant it appears, and a tap never does.
  let answered = ask('s1', 'npm test');
  await host.shows('allow', 'Allow', 'Bash: npm test');
  assert.equal((await host.hold('allow')).event, 'showAlert', 'it only just appeared');
  await sleep(1000);
  assert.equal((await host.press('allow')).event, 'showAlert', 'a tap is not an answer');
  const held = await host.hold('allow');
  assert.equal(held.event, 'showOk');
  assert.ok(held.drawn >= 3, `the key fills while it is held, drawn ${held.drawn} times`);
  assert.equal(decision(await answered), 'allow');
  await host.shows('allow', 'nothing waiting');

  // Too long for a key: a press only shows it on the Mac.
  answered = ask('s2', 'git push --force-with-lease origin release/2026-12');
  await host.shows('allow', 'press to read');
  await sleep(1000);
  assert.equal((await host.press('allow')).event, 'showOk');
  await host.shows('allow', 'Now hold');
  await sleep(1000);
  assert.equal((await host.hold('allow')).event, 'showOk');
  assert.equal(decision(await answered), 'allow');

  answered = ask('s3', 'rm -rf build');
  await host.shows('deny', 'Deny', 'Bash: rm -rf build');
  await sleep(1000);
  assert.equal((await host.hold('deny')).event, 'showOk');
  assert.equal(decision(await answered), 'deny');

  assert.equal((await host.press('catchup')).event, 'showOk');

  // Quit and reopen: the port and token change, and the plugin picks them up.
  first.kill('SIGTERM');
  await host.shows('next', 'Open Sleevetug');
  startApp();
  await host.until('the keys to come back', () => !host.face('next').includes('sleevetug'), 20_000);
  host.send({ event: 'systemDidWakeUp' });
  await sleep(1500);
  await host.shows('run1', 'shop');

  // A key that left the page is not drawn again.
  host.send({ event: 'willDisappear', context: 'run1', action: 'com.sleevetug.deck.run', device: 'simulated', payload: {} });
  await sleep(200);
  const before = host.received.filter((m) => m.context === 'run1').length;
  assert.throws(() => execFileSync(tug, ['false'], { env, cwd: project, stdio: 'ignore' }));
  await host.shows('next', 'shop failed');
  assert.equal(host.received.filter((m) => m.context === 'run1').length, before);
});
