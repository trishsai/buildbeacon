// One key face, as SVG. Shared by the deck page, the Stream Deck plugin (copied there by its build script) and the website.
// It has no dependencies and loads no fonts, because Stream Deck renders the picture on its own.
//
// Keep the signature: keyFace({kind, state, title, detail, elapsed, typical, count, size}) -> string.
// Keep this promise: a title of up to 26 ASCII characters is shown in full. The plugin allows on one press only then.
// kind: next | run | saved | allow | deny | catchup | empty
// state: needsInput | failed | yourTurn | unknown | running | succeeded | cancelled | ended | idle | offline

/** a and b are the gradient, ink is the title and picture, soft is the quieter line. */
const quiet = { a: '#efe6ee', b: '#ddd0df', ink: '#1a1140', soft: '#6a5a8d' };
const paper = { a: '#ffffff', b: '#f4e6ee', ink: '#1a1140', soft: '#6a5a8d' };
const SKIN = {
  running: { a: '#8257e2', b: '#5438c6', ink: '#fff', soft: '#e6dcff' },
  needsInput: { a: '#ffb95e', b: '#ff8f42', ink: '#3b1600', soft: '#5c2700' },
  failed: { a: '#e23a62', b: '#bd1744', ink: '#fff', soft: '#ffe3ea' },
  yourTurn: { a: '#f7a9cc', b: '#e288cb', ink: '#33093a', soft: '#4f1656' },
  succeeded: paper, idle: paper, cancelled: quiet, ended: quiet,
  unknown: { a: '#d9cfe6', b: '#c3b7d6', ink: '#1a1140', soft: '#4a3c70' },
  allow: { a: '#4b34c4', b: '#2c1f8f', ink: '#fff', soft: '#d6ceff' },
  deny: { a: '#ffffff', b: '#f9dfe7', ink: '#a31240', soft: '#a31240' },
  catchup: { a: '#c264cb', b: '#7846d2', ink: '#fff', soft: '#fbe9ff' },
  offline: { a: '#3a2b6b', b: '#1f1449', ink: '#fff', soft: '#c3b6e6' },
  empty: { a: '#2a1c55', b: '#1a1140', ink: '#fff', soft: '#8d7fb8' },
};

/** Every state has its own silhouette, so colour is never the only signal. Drawn in a 24 box. */
export const GLYPH = {
  running: '<circle cx="12" cy="12" r="8" fill="currentColor"/>',
  needsInput: '<path d="M12 5.4 19.6 18.6H4.4Z" fill="currentColor" stroke="currentColor" stroke-width="3" stroke-linejoin="round"/>',
  failed: '<path d="M6.5 6.5l11 11m0-11l-11 11" stroke="currentColor" stroke-width="4.4" stroke-linecap="round" fill="none"/>',
  yourTurn: '<path d="M8 5l8 7-8 7" stroke="currentColor" stroke-width="4" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
  succeeded: '<path d="M5 12.8l4.6 4.6L19.2 7" stroke="currentColor" stroke-width="4" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
  cancelled: '<circle cx="12" cy="12" r="7.4" stroke="currentColor" stroke-width="3" fill="none"/><path d="M7 17 17 7" stroke="currentColor" stroke-width="3"/>',
  ended: '<path d="M5 12h14" stroke="currentColor" stroke-width="4" stroke-linecap="round"/>',
  unknown: '<circle cx="12" cy="12" r="7.6" stroke="currentColor" stroke-width="3" stroke-dasharray="4 4" fill="none"/>',
  idle: '<circle cx="12" cy="12" r="3.6" fill="currentColor"/>',
  offline: '<path d="M4.4 15.6l4.4-2.4M15.2 10.8l4.4-2.4" stroke="currentColor" stroke-width="4" stroke-linecap="round"/>',
  saved: '<path d="M8 5.6v12.8L18.6 12Z" fill="currentColor" stroke="currentColor" stroke-width="2.4" stroke-linejoin="round"/>',
  catchup: '<path d="M4 12a8 8 0 1 0 2.6-5.9M4 4.6V8.4h3.8M12 8v4.4l3 1.8" stroke="currentColor" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round" fill="none"/>',
};
GLYPH.allow = GLYPH.succeeded;
GLYPH.deny = GLYPH.failed;

const FONT = `-apple-system,BlinkMacSystemFont,'SF Pro Text','Segoe UI',Roboto,sans-serif`;
const INSET = 13, WIDTH = 118;

function escapeText(value) {
  return String(value ?? '')
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\uD800-\uDFFF\uFFFE\uFFFF]/g, '')
    .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;');
}

/** Width of bold system text in ems, on the wide side, because the picture is drawn where nothing can measure it. */
function ems(text) {
  let sum = 0;
  for (const c of text) sum += /[ijl|!.,:;'`]/.test(c) ? 0.31 : /[ frtI()[\]{}/\\-]/.test(c) ? 0.42 : /[MW@%]/.test(c) ? 0.97 : /[mw—…]/.test(c) ? 0.91 : /[A-Z&#~+=<>]/.test(c) ? 0.73 : c > '\u2e7f' ? 1.02 : 0.62;
  return sum;
}

/** Breaks at spaces and after punctuation, and inside a word only when `anywhere` is set. Returns null if a piece is too wide. */
function wrap(text, width, anywhere) {
  const out = [''];
  for (const piece of text.split(/(?<=[\s/_.:=,]|[^\s-]-)/)) {
    const last = out.length - 1;
    if (ems((out[last] + piece).trimEnd()) <= width) { out[last] += piece; continue; }
    if (ems(piece.trimEnd()) <= width) { out.push(piece); continue; }
    if (!anywhere) return null;
    for (const c of piece) {
      if (ems(out[out.length - 1] + c) <= width) out[out.length - 1] += c; else out.push(c);
    }
  }
  return out.map((line) => line.trim()).filter(Boolean);
}

/** The largest size at which the whole title fits, or the smallest size cut short with an ellipsis. */
function fit(title) {
  const text = String(title ?? '').replace(/\s+/g, ' ').trim();
  for (const [size, most] of [[23, 1], [21, 1], [19, 1], [21, 2], [19, 2], [17.5, 3], [15.5, 3], [13.5, 4]]) {
    const lines = wrap(text, WIDTH / size, size < 16);
    if (lines && lines.length <= most) return { size, lines };
  }
  const size = 13.5, lines = wrap(text, WIDTH / size, true).slice(0, 4);
  while (ems(`${lines[3]}…`) > WIDTH / size) lines[3] = lines[3].slice(0, -1);
  lines[3] = `${lines[3].trimEnd()}…`;
  return { size, lines };
}

function clip(value, size, width = WIDTH) {
  const text = String(value ?? '').replace(/\s+/g, ' ').trim();
  if (ems(text) * 0.94 <= width / size) return text;
  let cut = text;
  while (cut && ems(`${cut}…`) * 0.94 > width / size) cut = cut.slice(0, -1);
  return `${cut.trimEnd()}…`;
}

export function span(seconds) {
  const s = Math.max(0, Math.floor(seconds));
  if (s < 60) return s ? `${s}s` : '<1s';
  if (s < 3600) return `${Math.floor(s / 60)}m ${s % 60}s`;
  return `${Math.floor(s / 3600)}h ${Math.floor((s % 3600) / 60)}m`;
}

function picture(kind, state) {
  if (kind === 'empty') return '';
  if (kind === 'allow' || kind === 'deny' || kind === 'catchup') return GLYPH[kind];
  if (state === 'idle') return kind === 'saved' ? GLYPH.saved : kind === 'next' ? GLYPH.succeeded : GLYPH.idle;
  return GLYPH[state] ?? GLYPH.unknown;
}

export function keyFace({ kind = 'run', state = 'idle', title = '', detail = '', elapsed, typical, count, held, size = 144 } = {}) {
  const look = ['allow', 'deny', 'catchup', 'empty'].includes(kind) ? kind : SKIN[state] ? state : 'idle';
  const { a, b, ink, soft } = SKIN[look];
  const text = (x, y, value, px, weight, colour, anchor = 'start') =>
    `<text x="${x}" y="${y.toFixed(1)}" font-size="${px}" font-weight="${weight}" fill="${colour}" text-anchor="${anchor}">${escapeText(value)}</text>`;
  let body = '';

  if (kind !== 'empty') {
    // A thin line fills toward the usual duration. It is history, not progress, so it stops at "usual" and never claims done.
    const measured = elapsed != null && typical > 0 && state === 'running';
    const { size: px, lines } = title ? fit(title) : { size: 21, lines: [] };
    const foot = measured ? 116 : 125;
    const under = detail || (elapsed != null ? span(elapsed) : '');
    const last = under ? foot - 22 : foot - 4;
    const box = lines.length > 2 ? (measured ? 25 : 32) : lines.length > 1 ? 40 : 48;
    const glyph = picture(kind, state);
    if (glyph) body += `<svg x="${INSET - box / 12}" y="${15 - box / 10}" width="${box}" height="${box}" viewBox="0 0 24 24" color="${ink}">${glyph}</svg>`;
    const word = { allow: 'Allow', deny: 'Deny' }[kind];
    if (word) body += text(INSET + box - 2, 21 + box * 0.36, word, 18, 700, ink);
    else if (count > 0) {
      const many = count > 99 ? '99+' : String(count), wide = 22 + many.length * 8;
      body += `<rect x="${132 - wide}" y="13" width="${wide}" height="28" rx="14" fill="${ink}"/>` + text(132 - wide / 2, 33, many, 17, 700, b, 'middle');
    } else if (detail && elapsed != null) body += text(131, 32, span(elapsed), 16, 600, soft, 'end');
    lines.forEach((line, i) => { body += text(INSET, last - (lines.length - 1 - i) * px * 1.12, line, px, 700, ink); });
    if (under) body += text(INSET, foot, clip(under, 15.5), 15.5, 500, soft);
    if (measured) {
      body += `<rect x="${INSET}" y="126" width="${WIDTH}" height="5" rx="2.5" fill="${ink}" opacity=".25"/>`
        + `<rect x="${INSET}" y="126" width="${(WIDTH * Math.min(1, elapsed / typical)).toFixed(1)}" height="5" rx="2.5" fill="${ink}"/>`;
    }
  }
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${Number(size)}" height="${Number(size)}" viewBox="0 0 144 144">`
    + `<defs><linearGradient id="${look}" x1="0" y1="0" x2=".35" y2="1"><stop stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient></defs>`
    + `<rect width="144" height="144" fill="url(#${look})"/>${held > 0 ? `<rect y="${(144 * (1 - Math.min(1, held))).toFixed(1)}" width="144" height="144" fill="${ink}" opacity=".24"/>` : ''}<g font-family="${FONT}">${body}</g></svg>`;
}
