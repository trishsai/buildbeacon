import { keyFace } from '/keyface.js';

const headline = document.getElementById('headline');
const status = document.getElementById('status');
const keys = document.getElementById('keys');
const asks = document.getElementById('asks');

// The token arrives in the fragment, which is never sent to the server, and goes back as a header.
function token() {
  const fromLink = new URLSearchParams(location.hash.slice(1)).get('t');
  if (fromLink) localStorage.setItem('sleevetug.token', fromLink);
  return fromLink ?? localStorage.getItem('sleevetug.token');
}

let state = null;
let received = 0;
let confirmStop = null;

const image = (face) => `data:image/svg+xml;charset=utf-8,${encodeURIComponent(keyFace(face))}`;

async function act(action, id, confirm) {
  try {
    const reply = await fetch('/api/action', {
      method: 'POST',
      headers: { Authorization: `Bearer ${token()}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ action, id, confirm }),
    });
    const body = await reply.json().catch(() => null);
    say(body?.message ?? (reply.status === 429 ? 'Too many wrong tries. Wait a minute.' : `Refused (${reply.status})`));
  } catch {
    say('Sleevetug is not reachable');
  }
}

let sayTimer;
function say(message) {
  status.textContent = message;
  clearTimeout(sayTimer);
  sayTimer = setTimeout(() => { status.textContent = ''; }, 5000);
}

// Elements are kept between updates so focus and presses survive.
const cells = new Map();
function cell(parent, id) {
  let entry = cells.get(id);
  if (!entry) {
    const box = document.createElement('div');
    box.className = 'cell';
    const button = document.createElement('button');
    button.className = 'key';
    button.type = 'button';
    const picture = document.createElement('img');
    picture.alt = '';
    button.append(picture);
    box.append(button);
    entry = { box, button, picture, extra: null };
    cells.set(id, entry);
  }
  return entry;
}

function fill(entry, face, label, press) {
  const source = image(face);
  if (entry.picture.getAttribute('src') !== source) entry.picture.src = source;
  entry.button.setAttribute('aria-label', label);
  entry.button.onclick = press;
}

// An answer needs a hold, so brushing past a screen on the desk can't give one.
const HOLD = 700;
function holdTo(button, answer) {
  let timer = null;
  const start = () => {
    if (timer) return;
    button.classList.add('holding');
    timer = setTimeout(() => { stop(); navigator.vibrate?.(12); answer(); }, HOLD);
  };
  const stop = () => { clearTimeout(timer); timer = null; button.classList.remove('holding'); };
  const early = () => { if (timer) { stop(); say('Keep holding to answer'); } };
  button.classList.add('hold');
  button.onpointerdown = (e) => { if (e.button === 0) start(); };
  button.onpointerup = button.onpointerleave = button.onpointercancel = button.onblur = early;
  button.oncontextmenu = (e) => e.preventDefault();
  button.onkeydown = (e) => { if (e.key === ' ' || e.key === 'Enter') { e.preventDefault(); if (!e.repeat) start(); } };
  button.onkeyup = (e) => { if (e.key === ' ' || e.key === 'Enter') early(); };
}

function elapsedOf(item) {
  if (item.elapsed == null) return undefined;
  const ticking = item.active === true || item.running === true;
  return item.elapsed + (ticking ? (Date.now() - received) / 1000 : 0);
}

function place(parent, entries) {
  entries.forEach((entry, i) => { if (parent.children[i] !== entry.box) parent.insertBefore(entry.box, parent.children[i] ?? null); });
  while (parent.children.length > entries.length) parent.lastChild.remove();
}

function drawAsks() {
  const waiting = state.runs.filter((r) => r.answerID);
  const wanted = waiting.map((r) => r.answerID).join(' ');
  if (asks.dataset.ids === wanted) return;
  asks.dataset.ids = wanted;
  asks.replaceChildren(...waiting.map((r) => {
    const box = document.createElement('div');
    box.className = 'ask';
    const title = document.createElement('h2');
    title.textContent = `${r.project} asks`;
    const text = document.createElement('pre');
    text.textContent = r.request;
    const choices = document.createElement('div');
    choices.className = 'choices';
    for (const kind of r.canAllow ? ['allow', 'deny'] : ['deny']) {
      const entry = cell(choices, `${kind} ${r.answerID}`);
      const word = kind === 'allow' ? 'Allow once' : 'Deny';
      fill(entry, { kind, title: r.project, detail: 'hold' }, `${word}: ${r.request}. Press and hold`, null);
      holdTo(entry.button, () => act(kind, r.answerID));
      choices.append(entry.box);
    }
    if (!r.canAllow) {
      const note = document.createElement('p');
      note.textContent = 'To allow this, use your Mac.';
      choices.append(note);
    }
    box.append(title, text, choices);
    return box;
  }));
}

function draw() {
  if (!state) return;
  headline.textContent = state.headline.text;
  drawAsks();
  const list = [];

  const next = cell(keys, 'next');
  const h = state.headline;
  fill(next, { kind: 'next', state: h.kind, title: h.text, count: state.attention }, `Next: ${h.text}`, () => act('next'));
  list.push(next);

  const c = state.catchUp;
  if (c) {
    const entry = cell(keys, 'catchup');
    fill(entry, { kind: 'catchup', state: c.needsYou ? 'needsInput' : c.failed ? 'failed' : 'idle',
      title: `${c.failed} failed`, detail: `${c.finished} finished`, count: c.needsYou }, 'Catch me up', () => act('catchup'));
    list.push(entry);
  }

  for (const saved of state.saved) {
    const entry = cell(keys, `saved ${saved.id}`);
    fill(entry, { kind: 'saved', state: saved.state ?? 'idle', title: saved.name, detail: saved.project,
      elapsed: saved.running ? elapsedOf(saved) : undefined, typical: saved.typicalSeconds }, `Start ${saved.name}`,
      () => act('start', saved.id));
    list.push(entry);
  }

  for (const run of state.runs) {
    const entry = cell(keys, `run ${run.id}`);
    fill(entry, { kind: 'run', state: run.state, title: run.project, detail: run.request ?? run.title,
      elapsed: elapsedOf(run), typical: run.typicalSeconds }, `${run.project}, ${run.title}, ${run.stateLabel}. Open on your Mac`,
      () => act('open', run.id));
    if (run.canStop) {
      if (!entry.extra) {
        entry.extra = document.createElement('button');
        entry.extra.type = 'button';
        entry.extra.className = 'small';
        entry.box.append(entry.extra);
      }
      entry.extra.textContent = confirmStop === run.id ? 'Tap again to stop' : 'Stop';
      entry.extra.onclick = () => {
        if (confirmStop === run.id) { confirmStop = null; act('stop', run.id, true); }
        else { confirmStop = run.id; setTimeout(() => { if (confirmStop === run.id) confirmStop = null; }, 4000); }
        draw();
      };
    } else if (entry.extra) {
      entry.extra.remove();
      entry.extra = null;
    }
    list.push(entry);
  }
  place(keys, list);
}

// Server-sent events over fetch, because EventSource cannot send the token as a header.
async function listen() {
  let wait = 1000;
  for (;;) {
    if (!token()) { headline.textContent = 'Open this page from Sleevetug'; return; }
    try {
      const response = await fetch('/api/events', { headers: { Authorization: `Bearer ${token()}` } });
      if (response.status === 401) {
        headline.textContent = 'This link has expired';
        say('Open the deck again from Sleevetug.');
        await new Promise((done) => addEventListener('hashchange', done, { once: true }));
        continue;
      }
      if (!response.ok) throw new Error(String(response.status));
      wait = 1000;
      const reader = response.body.getReader();
      const decoder = new TextDecoder();
      let buffer = '';
      for (;;) {
        const { value, done } = await reader.read();
        if (done) break;
        buffer += decoder.decode(value, { stream: true });
        let end;
        while ((end = buffer.indexOf('\n\n')) >= 0) {
          const event = buffer.slice(0, end);
          buffer = buffer.slice(end + 2);
          if (event.startsWith('data: ')) { state = JSON.parse(event.slice(6)); received = Date.now(); draw(); }
        }
      }
    } catch { /* fall through to retry */ }
    headline.textContent = 'Sleevetug is not reachable';
    await new Promise((done) => setTimeout(done, wait));
    wait = Math.min(wait * 2, 10000);
  }
}

setInterval(() => { if (state && !document.hidden) draw(); }, 1000);
listen();
