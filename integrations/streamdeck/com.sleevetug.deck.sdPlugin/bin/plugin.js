// Stream Deck plugin for Sleevetug, speaking the raw WebSocket protocol. No dependencies.
import { keyFace } from './keyface.js';
import { Sleevetug } from './sleevetug.js';

const PREFIX = 'com.sleevetug.deck.';
const WORDS = { needsInput: 'Needs you', failed: 'Failed', yourTurn: 'Your turn', running: 'Running', succeeded: 'Done', cancelled: 'Cancelled', ended: 'Ended', unknown: 'Unknown' };
/** A hold on a request that only just appeared does nothing, in case it was meant for the last one. */
const SETTLE = 800;
const CONFIRM = 8000;
/** Answers need a hold, so an elbow on the deck can't give one. */
const HOLD = 700;
/** A key only allows a short request that the drawn key really shows, every character of it. */
function fitsOnKey(face) {
  if (!/^[\x20-\x7e]{1,26}$/.test(face.title)) return false;
  const drawn = [...keyFace(face).matchAll(/<text[^>]*>([^<]*)<\/text>/g)].map((m) => m[1]).join('');
  const unescaped = drawn.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, '&');
  return unescaped.replace(/\s/g, '').includes(face.title.replace(/\s/g, ''));
}

const args = {};
for (let i = 2; i + 1 < process.argv.length; i += 2) args[process.argv[i].replace(/^-/, '')] = process.argv[i + 1];

/** context -> the key as it is on the device right now */
const keys = new Map();
const socket = new WebSocket(`ws://127.0.0.1:${args.port}`);
const send = (message) => { if (socket.readyState === WebSocket.OPEN) socket.send(JSON.stringify(message)); };
const deck = new Sleevetug(() => draw());

/** Which of the same action this key is, reading order, unless a number was chosen. */
function slot(key) {
  if (Number(key.settings.slot) > 0) return Number(key.settings.slot) - 1;
  const same = [...keys.values()]
    .filter((other) => other.action === key.action && other.device === key.device)
    .sort((a, b) => a.row - b.row || a.column - b.column);
  return same.indexOf(key);
}

function elapsedOf(item) {
  if (item.elapsed == null) return undefined;
  return item.elapsed + (item.active || item.running ? (Date.now() - deck.received) / 1000 : 0);
}

const openApp = () => { send({ event: 'openUrl', payload: { url: 'sleevetug://panel' } }); };

/** What a key shows, and what pressing it does. Built together so a press always means what was on screen. */
function describe(key) {
  const state = deck.state;
  if (!state) return { face: { kind: 'run', state: 'offline', title: 'Open Sleevetug', detail: 'or switch on its deck' }, press: openApp };
  const empty = { face: { kind: 'empty' } };

  switch (key.action) {
    case 'next': {
      const h = state.headline;
      return { face: { kind: 'next', state: h.kind, title: h.text, detail: h.detail, count: state.attention }, press: () => deck.act('next') };
    }
    case 'run': {
      const run = state.runs[slot(key)];
      if (!run) return empty;
      return {
        face: { kind: 'run', state: run.state, title: run.project, detail: run.request ?? run.title, elapsed: elapsedOf(run), typical: run.typicalSeconds },
        press: () => deck.act('open', run.id),
      };
    }
    case 'saved': {
      const saved = key.settings.id ? state.saved.find((s) => s.id === key.settings.id) : state.saved[slot(key)];
      if (!saved) return empty;
      return {
        face: {
          kind: 'saved', state: saved.state ?? 'idle', title: saved.name,
          detail: saved.state ? `${WORDS[saved.state] ?? saved.state}: ${saved.project}` : saved.project,
          elapsed: saved.running ? elapsedOf(saved) : undefined, typical: saved.typicalSeconds,
        },
        press: () => (saved.running ? deck.act('open', saved.runID) : deck.act('start', saved.id)),
      };
    }
    case 'catchup': {
      const c = state.catchUp;
      return {
        face: c
          ? { kind: 'catchup', state: c.needsYou ? 'needsInput' : c.failed ? 'failed' : 'succeeded', title: `${c.failed} failed`, detail: `${c.finished} finished`, count: c.needsYou }
          : { kind: 'catchup', state: 'idle', title: 'Nothing new' },
        press: () => deck.act('catchup'),
      };
    }
    case 'allow':
    case 'deny':
      return answer(key, state.runs.find((r) => r.answerID));
    default:
      return empty;
  }
}

function answer(key, run) {
  const allow = key.action === 'allow';
  if (!run) {
    key.asked = key.armed = null;
    return { face: { kind: 'run', state: 'idle', title: allow ? 'Allow' : 'Deny', detail: 'nothing waiting' } };
  }
  if (key.asked?.id !== run.answerID) { key.asked = { id: run.answerID, at: Date.now() }; key.armed = null; }
  const settled = () => Date.now() - key.asked.at >= SETTLE;
  const reply = () => deck.act(key.action, run.answerID);

  const hold = `hold, ${run.project}`;
  if (!allow) return { face: { kind: 'deny', title: run.request, detail: hold }, hold: settled, press: reply };
  if (!run.canAllow) return { face: { kind: 'run', state: 'needsInput', title: 'Allow on your Mac', detail: run.project }, press: () => deck.act('open', run.id) };
  const whole = { kind: 'allow', title: run.request, detail: hold };
  if (fitsOnKey(whole)) return { face: whole, hold: settled, press: reply };

  // Too long to read here: a press shows all of it on the Mac, then a hold allows it.
  if (key.armed && Date.now() - key.armed < CONFIRM) {
    return { face: { kind: 'allow', title: 'Now hold', detail: run.project }, hold: () => Date.now() - key.armed >= SETTLE, press: reply };
  }
  return {
    face: { kind: 'allow', title: run.request, detail: 'press to read' },
    press: async () => {
      key.armed = Date.now();
      setTimeout(draw, CONFIRM + 50);
      const opened = await deck.act('open', run.id);
      draw();
      return opened;
    },
  };
}

let ticker;
function draw() {
  let ticking = false;
  for (const [context, key] of keys) {
    const { face, press, hold } = describe(key);
    key.press = press;
    key.hold = hold;
    if (key.holding) face.held = (Date.now() - key.holding.at) / HOLD;
    ticking ||= face.elapsed != null && face.state === 'running';
    const svg = keyFace(face);
    if (svg === key.svg) continue;
    key.svg = svg;
    send({ event: 'setImage', context, payload: { image: `data:image/svg+xml,${encodeURIComponent(svg)}`, target: 0 } });
  }
  // Redraw once a second only while something on a key is counting.
  if (ticking && !ticker) ticker = setInterval(draw, 1000);
  else if (!ticking && ticker) { clearInterval(ticker); ticker = undefined; }
}

/** Fills the key while it is held. The answer goes to the request that was on it when the hold began. */
function down(context) {
  const key = keys.get(context);
  if (!key?.hold) return pressed(context, key?.press);
  if (key.holding) return;
  if (!key.hold()) return pressed(context, () => ({ ok: false, message: 'That request only just appeared' }));
  const press = key.press;
  key.holding = { at: Date.now(), fill: setInterval(draw, 100), done: setTimeout(() => { release(key); pressed(context, press); }, HOLD) };
}
function release(key) {
  if (!key?.holding) return false;
  clearInterval(key.holding.fill);
  clearTimeout(key.holding.done);
  key.holding = null;
  draw();
  return true;
}

async function pressed(context, press) {
  const result = await press?.();
  if (!result) return;
  send({ event: result.ok ? 'showOk' : 'showAlert', context });
  if (!result.ok) send({ event: 'logMessage', payload: { message: String(result.message ?? 'refused') } });
}

socket.addEventListener('open', () => {
  send({ event: args.registerEvent, uuid: args.pluginUUID });
  deck.run();
});
socket.addEventListener('close', () => process.exit(0));
socket.addEventListener('error', () => process.exit(1));

socket.addEventListener('message', ({ data }) => {
  const { event, action, context, device, payload } = JSON.parse(data);
  switch (event) {
    case 'willAppear':
      keys.set(context, {
        action: action.replace(PREFIX, ''), device, settings: payload.settings ?? {},
        row: payload.coordinates?.row ?? 0, column: payload.coordinates?.column ?? 0,
      });
      draw();
      break;
    case 'willDisappear':
      release(keys.get(context));
      keys.delete(context);
      draw();
      break;
    case 'didReceiveSettings': {
      const key = keys.get(context);
      if (key) key.settings = payload.settings ?? {};
      draw();
      break;
    }
    case 'keyDown':
      down(context);
      break;
    case 'keyUp':
      if (release(keys.get(context))) pressed(context, () => ({ ok: false, message: 'Let go too soon: hold the key to answer' }));
      break;
    case 'systemDidWakeUp':
      deck.reconnect();
      break;
    case 'sendToPlugin': // the settings panel asks which commands it can offer
      send({ event: 'sendToPropertyInspector', context, payload: { saved: (deck.state?.saved ?? []).map(({ id, name, project }) => ({ id, name, project })) } });
      break;
  }
});
