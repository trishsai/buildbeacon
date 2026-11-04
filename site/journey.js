// The signal journey. One small camera drives both the DOM workspaces (CSS 3D) and the lanes (canvas),
// so text stays crisp and there is no 3D library to download. Everything is a function of scroll
// progress, which is why it plays backwards exactly as it plays forwards.
const stage = document.querySelector('#journey');
const pin = stage.querySelector('.pin');
const canvas = stage.querySelector('canvas');
const world = stage.querySelector('.world');
const ctx = canvas.getContext('2d');
const $ = (s) => stage.querySelector(s);
const slabs = [...stage.querySelectorAll('.slab')];
const caps = [...stage.querySelectorAll('.cap')];
const bar = $('.surface'), barText = $('.surface-text'), lampUse = $('.lamp use'), record = $('.record'), veil = $('.veil');
const still = matchMedia('(prefers-reduced-motion: reduce)');

const U = 100; // css px per world unit
const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
const lerp = (a, b, t) => a + (b - a) * t;
const range = (v, a, b) => clamp((v - a) / (b - a));
const inOut = (t) => t * t * (3 - 2 * t);
const out = (t) => 1 - (1 - t) ** 3;

const INK = '23,28,33', MIST = '211,220,226', BLUE = '31,109,235', AMBER = '176,112,0', RED = '184,57,47', GREY = '120,136,147';
const END = 38; // depth of the status surface

// Beats, as windows of progress
const B = {
  travel: [0.05, 0.50],   // the camera follows the signals through the mist
  land: [0.50, 0.56, 0.62], // each signal reaches the surface
  open: [0.70, 0.84],     // the failure becomes a record
};
const LANES = [
  { state: 'succeeded', color: GREY, text: 'field-data finished' },
  { state: 'failed', color: RED, text: 'atlas-api failed' },
  { state: 'needsInput', color: AMBER, text: 'ledger needs you' },
];
let W = 0, H = 0, f = 0, small = false, layout, cam, lanes;

function setup() {
  W = pin.clientWidth; H = pin.clientHeight; small = W < 720;
  const dpr = Math.min(devicePixelRatio || 1, small ? 2 : 1.5);
  canvas.width = W * dpr; canvas.height = H * dpr; ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  f = small ? W * 1.75 : Math.max(W * 0.95, 900);
  layout = small
    ? [{ x: -0.7, z: 20, r: 0 }, { x: 0.75, z: 12.6, r: 0 }, { x: -0.25, z: 7, r: 0 }]
    : [{ x: -6.1, z: 12.6, r: 13 }, { x: 0.1, z: 9.6, r: 0 }, { x: 6.5, z: 13, r: -14 }];
  // camera keys: progress, x, height, depth, pitch
  cam = small
    ? [[0, 0, 7.6, -4.6, 0.235], [0.05, 0, 7.6, -4.6, 0.235], [0.24, 0, 7, 12, 0.24], [0.5, 0, 4.4, END - 9.5, 0.03], [1, 0, 4.4, END - 9.5, 0.03]]
    : [[0, -0.15, 4.5, -4, 0.055], [0.05, -0.15, 4.5, -4, 0.055], [0.24, 0.2, 5.4, 9, 0.2], [0.5, 0, 3.9, END - 10, 0.02], [1, 0, 3.9, END - 10, 0.02]];
  const lx = small ? 0.62 : 1.15;
  lanes = LANES.map((l, i) => {
    const s = layout[i], tx = (i - 1) * lx, z1 = 22 + i * 1.6, r = Math.min(1.4, Math.abs(tx - s.x) / 2 || 0), d = Math.sign(tx - s.x) || 0;
    const pts = [];
    const line = (a, b, n) => { for (let k = 0; k <= n; k++) pts.push(a.map((v, j) => lerp(v, b[j], k / n))); };
    line([s.x, 0, s.z], [s.x, 0, z1 - r], 24);
    if (d) {
      for (let k = 1; k <= 8; k++) { const a = (k / 8) * Math.PI / 2; pts.push([s.x + d * r * (1 - Math.cos(a)), 0, z1 - r + r * Math.sin(a)]); }
      line([s.x + d * r, 0, z1], [tx - d * r, 0, z1], 10);
      for (let k = 1; k <= 8; k++) { const a = (k / 8) * Math.PI / 2; pts.push([tx - d * r * (1 - Math.sin(a)), 0, z1 + r * (1 - Math.cos(a))]); }
    }
    line([tx, 0, z1 + r], [tx, 0, END], 28); line([tx, 0, END], [tx, 3.9, END], 14);
    let len = 0; const at = [0];
    for (let k = 1; k < pts.length; k++) { len += Math.hypot(...pts[k].map((v, j) => v - pts[k - 1][j])); at.push(len); }
    return { ...l, pts, at, len };
  });
  slabs.forEach((el, i) => { const s = layout[i]; el.style.transform = `translate(-50%,-100%) translate3d(${s.x * U}px,0,${-s.z * U}px) rotateY(${s.r}deg)`; });
  bar.style.transform = `translate(-50%,-100%) translate3d(0,${-3.9 * U}px,${-END * U}px)`;
  world.parentElement.style.perspective = `${f}px`;
  last = -1;
}

function camera(p) {
  let k = 0; while (k < cam.length - 2 && p > cam[k + 1][0]) k++;
  const a = cam[k], b = cam[k + 1], t = range(p, a[0], b[0]);
  // straight travel through the middle keys, eased only at the ends, so speed never stalls mid-flight
  const e = k === 1 ? t * t * (2 - t) : k === 2 ? 1 - (1 - t) ** 2 * (1 + t) : inOut(t);
  return { x: lerp(a[1], b[1], e), y: lerp(a[2], b[2], e), z: lerp(a[3], b[3], e), th: lerp(a[4], b[4], e) };
}
function project(P, c) {
  const X = P[0] - c.x, Y = P[1] - c.y, D = P[2] - c.z, s = Math.sin(c.th), k = Math.cos(c.th);
  const d = D * k - Y * s; if (d < 0.25) return null;
  return [W / 2 + (f * X) / d, H / 2 - (f * (Y * k + D * s)) / d, d];
}
const clear = (d) => Math.exp(-Math.max(0, d - 6) / 17); // 1 near, 0 lost in the mist

function strokePath(pts, c, rgb, width, alpha, dash) {
  let prev = null; ctx.lineCap = 'butt';
  for (const q of pts) {
    const s = project(q, c);
    if (s && prev) {
      ctx.strokeStyle = `rgba(${rgb},${alpha * clear((s[2] + prev[2]) / 2)})`; ctx.lineWidth = Math.max(0.7, (f * width) / s[2]);
      if (dash) ctx.setLineDash([ctx.lineWidth * 0.8, ctx.lineWidth * 1.7]);
      ctx.beginPath(); ctx.moveTo(prev[0], prev[1]); ctx.lineTo(s[0], s[1]); ctx.stroke();
    }
    prev = s;
  }
  ctx.setLineDash([]);
}
function cut(l, a, b) { // part of a lane between two distances
  const o = [];
  for (let k = 1; k < l.pts.length; k++) {
    const s0 = l.at[k - 1], s1 = l.at[k]; if (s1 < a || s0 > b) continue;
    const g = (d) => { const t = clamp((d - s0) / (s1 - s0 || 1)); return l.pts[k - 1].map((v, j) => lerp(v, l.pts[k][j], t)); };
    if (!o.length) o.push(g(Math.max(a, s0))); o.push(g(Math.min(b, s1)));
  }
  return o;
}
function glow(x, y, r, rgb, a) { const g = ctx.createRadialGradient(x, y, 0, x, y, r); g.addColorStop(0, `rgba(${rgb},${a})`); g.addColorStop(1, `rgba(${rgb},0)`); ctx.fillStyle = g; ctx.fillRect(x - r, y - r, r * 2, r * 2); }

function draw(p) {
  const c = camera(p);
  ctx.clearRect(0, 0, W, H);
  // the floor is a time ruler; crossing it is time passing
  const from = Math.floor(c.z / 2) * 2, half = small ? 4 : 13;
  for (let z = from; z < Math.min(from + 60, END + 14); z += 2) {
    const a = project([-half, 0, z], c), b = project([half, 0, z], c); if (!a || !b) continue;
    ctx.strokeStyle = `rgba(${INK},${(z % 10 === 0 ? 0.3 : 0.12) * clear(a[2])})`; ctx.lineWidth = z % 10 === 0 ? 1.4 : 1;
    ctx.beginPath(); ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]); ctx.stroke();
  }
  // light from the surface reaches you before its shape does
  const s0 = project([0, 4.2, END], c);
  if (s0) glow(s0[0], s0[1], (f * 5) / s0[2], BLUE, 0.2 * lerp(0.35, 1, range(p, 0.08, 0.3)) * (1 - 0.6 * range(p, 0.45, 0.6)));
  // contact shadows
  layout.forEach((s) => {
    const q = [[s.x - 2.7, 0, s.z], [s.x + 2.7, 0, s.z], [s.x + 3, 0, s.z + 2], [s.x - 2.4, 0, s.z + 2]].map((v) => project(v, c)); if (q.some((v) => !v)) return;
    const g = ctx.createLinearGradient(0, q[0][1], 0, q[2][1]); g.addColorStop(0, `rgba(${INK},${0.28 * clear(q[0][2])})`); g.addColorStop(1, `rgba(${INK},0)`);
    ctx.fillStyle = g; ctx.beginPath(); q.forEach((v, i) => (i ? ctx.lineTo(v[0], v[1]) : ctx.moveTo(v[0], v[1]))); ctx.fill();
  });
  lanes.forEach((l, i) => {
    const land = B.land[i], t = range(p, 0, land), head = l.len * (0.05 + 0.95 * lerp(t, inOut(t), 0.5)), done = p >= land;
    strokePath(l.pts, c, INK, 0.035, 0.16);
    strokePath(cut(l, 0, head), c, done ? l.color : BLUE, 0.085, done ? 0.95 : 1, done && l.state === 'needsInput');
    const h = project(cut(l, Math.max(0, head - 0.01), head).pop() ?? l.pts[0], c);
    if (h && !done) {
      const r = Math.max(2.5, (f * 0.16) / h[2]); glow(h[0], h[1], r * 4, BLUE, 0.34 * clear(h[2])); ctx.fillStyle = `rgba(${BLUE},${Math.max(0.35, clear(h[2]))})`;
      ctx.beginPath(); ctx.arc(h[0], h[1], r, 0, 7); ctx.fill();
    }
  });
  world.style.transform = `translateZ(${f}px) rotateX(${-c.th}rad) translate3d(${-c.x * U}px,${c.y * U}px,${c.z * U}px)`;
  slabs.forEach((el, i) => {
    const d = layout[i].z - c.z, a = range(d, 1.6, 4.2);
    el.style.opacity = a; el.style.visibility = a ? 'visible' : 'hidden';
    el.style.setProperty('--fog', (0.62 * (1 - clear(d - 5))).toFixed(3));
    const lines = el.querySelectorAll('.ln'), n = Math.ceil(lerp(3, lines.length, range(p, 0.0, 0.16)));
    lines.forEach((ln, k) => (ln.style.opacity = k < n ? 1 : 0));
  });
  const ds = END - c.z;
  bar.style.setProperty('--fog', (1 - Math.min(1, clear(ds - 4) * 1.05)).toFixed(3)); bar.style.opacity = range(p, 0.12, 0.3);

  let n = -1; B.land.forEach((v, i) => { if (p >= v) n = i; });
  setLanded(n);
  // the failure opens: its lamp grows into the record
  const o = inOut(range(p, ...B.open)), fade = range(p, B.open[0] - 0.015, B.open[0] + 0.03);
  veil.style.opacity = o * 0.94; bar.style.visibility = o > 0.6 ? 'hidden' : 'visible';
  record.style.opacity = fade; record.style.visibility = fade ? 'visible' : 'hidden';
  const l0 = project([(small ? 1.6 : 2.69), (small ? 4.28 : 4.38), END], c), rw = record.offsetWidth, rh = record.offsetHeight, rx = record.offsetLeft, ry = record.offsetTop;
  if (l0) {
    const sx = l0[0] - rx, sy = l0[1] - ry, e = o;
    const cx = lerp(sx, rw / 2, e), cy = lerp(sy, rh / 2, e), hw = lerp(12, rw / 2 , e), hh = lerp(12, rh / 2, e);
    record.style.clipPath = e >= 1 ? 'none' : `inset(${cy - hh}px ${rw - cx - hw}px ${rh - cy - hh}px ${cx - hw}px round ${lerp(4, 14, e)}px)`;
    record.style.setProperty('--flood', 1 - range(o, 0.25, 0.75));
  }
  // captions hold, then hand over
  const W2 = [[-1, 0.09], [0.13, 0.375], [0.48, 0.685], [0.78, 2]];
  caps.forEach((el, i) => {
    const a = range(p, W2[i][0], W2[i][0] + 0.03) * (1 - range(p, W2[i][1] - 0.03, W2[i][1]));
    el.style.opacity = a; el.style.visibility = a ? 'visible' : 'hidden'; el.style.transform = `translate3d(0,${(1 - out(a)) * 14}px,0)`;
  });
}
let landed = null;
function setLanded(n) {
  if (n === landed) return; landed = n;
  // attention keeps the surface: a later request outranks a failure, a success outranks nothing
  barText.textContent = n < 0 ? '3 running' : LANES[n].text;
  lampUse.setAttribute('href', `#g-${n < 0 ? 'running' : LANES[n].state}`);
  bar.dataset.state = n < 0 ? 'running' : LANES[n].state;
  bar.querySelectorAll('.tally li').forEach((li, i) => { li.dataset.on = i <= n ? '1' : '0'; });
}

let cur = -1, last = -1, raf = 0;
function progress() { const r = stage.getBoundingClientRect(); return clamp(-r.top / Math.max(1, r.height - innerHeight)); }
function tick() {
  const t = progress(); cur = cur < 0 ? t : cur + (t - cur) * 0.16; if (Math.abs(t - cur) < 0.0002) cur = t;
  if (cur !== last) { draw(cur); last = cur; raf = requestAnimationFrame(tick); } else raf = 0;
}
const wake = () => { if (!raf && !still.matches) raf = requestAnimationFrame(tick); };
function start() {
  document.documentElement.classList.toggle('still', still.matches);
  if (still.matches) { cancelAnimationFrame(raf); raf = 0; stage.querySelectorAll('[style]').forEach((e) => e.removeAttribute('style')); setLanded(1); return; }
  setup(); wake();
}
let rw = innerWidth, rh = innerHeight;
addEventListener('scroll', wake, { passive: true });
addEventListener('resize', () => { if (innerWidth === rw && Math.abs(innerHeight - rh) < 120 && small) return; rw = innerWidth; rh = innerHeight; start(); });
still.addEventListener('change', start);
start();
