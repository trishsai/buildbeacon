// The MacBook notch, measured in real display points: 179 wide and 32 high on a 1470-point screen.
// The black shape is the notch itself. It only ever grows down and out from there, and nothing is
// drawn beside the camera or over it.
import * as T from 'three';
import { Spring, card, clamp, ease, lerp, span } from './kit.js';
import { GLYPH } from '../keyface.js';

export const SCREEN = 1470, WIDE = 179, HIGH = 32;
export const INK = '#07040f';
const LIP = 10, SEG = 12;
const TONE = { failed: ['#ff5d80', '#2b0414'], needsInput: ['#ffa64d', '#3b1600'], yourTurn: ['#f08fc4', '#33093a'], succeeded: ['#ffffff', '#382da8'], running: ['#7846d2', '#ffffff'] };
const font = (w, s) => `${w} ${s}px "Sleeve Sans", system-ui`;

/** A drawing surface sized in points, three pixels to the point. */
function sheet(w, h, z) {
  const c = document.createElement('canvas'), q = 3;
  c.width = w * q; c.height = h * q;
  const x = c.getContext('2d'), t = new T.CanvasTexture(c);
  t.colorSpace = T.SRGBColorSpace; t.anisotropy = 8;
  const m = new T.Mesh(new T.PlaneGeometry(w, h), new T.MeshBasicMaterial({ map: t, transparent: true, toneMapped: false, depthWrite: false }));
  m.position.z = z;
  return Object.assign(m, { ink(f) { x.setTransform(q, 0, 0, q, 0, 0); x.clearRect(0, 0, w, h); x.textBaseline = 'alphabetic'; f(x); t.needsUpdate = true; } });
}
/** The state badge from the app, drawn from the same paths. */
function badge(x, state, a, b, s) {
  const [fill, ink] = TONE[state], g = GLYPH[state], k = s * .62 / 24;
  x.fillStyle = fill; x.beginPath(); x.roundRect(a, b, s, s, s * .29); x.fill();
  x.save(); x.translate(a + s * .19, b + s * .19); x.scale(k, k); x.fillStyle = x.strokeStyle = ink; x.lineCap = x.lineJoin = 'round';
  for (const [, tag, attrs] of g.matchAll(/<(\w+) ([^>]*)\/>/g)) {
    const at = n => attrs.match(new RegExp(`(?:^| )${n}="([^"]*)"`))?.[1], p = new Path2D(tag === 'path' ? at('d') : undefined);
    if (tag === 'circle') p.arc(+at('cx'), +at('cy'), +at('r'), 0, 7);
    if (at('fill') !== 'none') x.fill(p);
    if (at('stroke')) { x.lineWidth = +at('stroke-width'); x.stroke(p); }
  }
  x.restore();
}

export class Notch extends T.Group {
  /** `big` enlarges what it says, for views where the display is small on the page. */
  constructor({ big = 1, width = 340, runs = [] } = {}) {
    super();
    this.big = big; this.W = width * big; this.H = 60 * big; this.deepH = 0;
    const n = SEG * 4 + 5, g = this.geo = new T.BufferGeometry(), idx = [];
    g.setAttribute('position', new T.BufferAttribute(new Float32Array(n * 3), 3));
    for (let i = 1; i < n - 1; i++) idx.push(0, i, i + 1);
    g.setIndex(idx);
    this.body = new T.Mesh(g, new T.MeshBasicMaterial({ color: INK })); this.body.frustumCulled = false;
    this.add(this.body);
    // The camera never moves.
    const dot = (r, c, a, b, z) => { const m = new T.Mesh(new T.CircleGeometry(r, 24), new T.MeshBasicMaterial({ color: c })); m.position.set(a, b, z); this.add(m); };
    dot(5.4, '#17102c', 0, -HIGH / 2, 1); dot(3.1, '#2c2263', 0, -HIGH / 2, 1.2); dot(1.1, '#8f86d8', -1, -HIGH / 2 + 1.1, 1.4);
    this.face = sheet(this.W, this.H, 2); this.add(this.face);
    // While something runs, its thread shows along the bottom edge.
    this.lip = new T.Group(); this.add(this.lip);
    (runs.length ? ['#8377ff', '#b79bff', '#f6a2c2'] : ['#b79bff']).forEach((c, i, all) => { const m = new T.Mesh(card(1, 3, 1.5), new T.MeshBasicMaterial({ color: c, transparent: true })); m.userData.x = (i - (all.length - 1) / 2) * 42; m.position.z = 1.5; this.lip.add(m); });
    this.open = new Spring(0, 130, 14.5); this.deep = new Spring(0, 110, 17); this.busy = new Spring(0, 160, 20); this.jolt = new Spring(0, 260, 11);
    if (runs.length) {
      this.deepH = runs.length * 46 + 12; this.deepW = 420;
      this.rows = sheet(this.deepW, this.deepH, 2.2); this.rows.position.y = -(HIGH + this.H + this.deepH / 2); this.add(this.rows);
      this.rows.ink(x => runs.forEach((r, i) => {
        const y = i * 46 + 8;
        x.fillStyle = '#1c1632'; x.beginPath(); x.roundRect(12, y, this.deepW - 24, 40, 12); x.fill();
        badge(x, r.state, 20, y + 8, 24);
        x.fillStyle = '#fff'; x.font = font(600, 14); x.fillText(r.title, 54, y + 25);
        const w = x.measureText(r.title).width; x.fillStyle = '#b7a8d8'; x.font = font(400, 13.5); x.fillText(r.note, 64 + w, y + 25);
        x.textAlign = 'right'; x.fillText(r.time, this.deepW - 24, y + 25); x.textAlign = 'left';
      }));
    }
    this.shape(WIDE, HIGH, 10, 6);
  }
  say({ state, title, note }) {
    const k = this.big;
    if (this.said === title) return;
    // words that are already on screen fade before they change
    if (this.said && this.face.visible && (this.swap ?? 0) < 1) { this.next = { state, title, note }; return; }
    this.said = title; this.next = null;
    this.face.ink(x => {
      x.scale(k, k);
      badge(x, state, 18, 9, 38);
      x.fillStyle = '#fff'; x.font = font(620, 17); x.letterSpacing = '-.3px'; x.fillText(title, 68, 25);
      x.fillStyle = '#b7a8d8'; x.font = font(400, 14); x.letterSpacing = '0px'; x.fillText(note, 68, 44);
    });
  }
  /** The notch is part of the display's frame, so on the desktop it is always on top. */
  front() { this.children.concat(this.lip.children).forEach((m, i) => { if (m.material) { m.material.transparent = true; m.material.depthTest = false; m.renderOrder = 20 + i; } }); }
  /** The outline hangs from the top edge: concave where it meets the display edge, round below. */
  shape(w, h, r, f) {
    const p = this.geo.attributes.position, x = w / 2, Q = Math.PI / 2; let i = 0;
    const put = (a, b) => p.setXYZ(i++, a, b, 0), arc = (cx, cy, q, from, to) => { for (let s = 0; s <= SEG; s++) { const k = lerp(from, to, s / SEG); put(cx + Math.cos(k) * q, cy + Math.sin(k) * q); } };
    put(0, 0); arc(-x - f, -f, f, Q, 0); arc(-x + r, -h + r, r, Math.PI, Math.PI + Q); arc(x - r, -h + r, r, -Q, 0); arc(x + f, -f, f, Math.PI, Q);
    p.needsUpdate = true;
  }
  /** open: something to say. busy: something is running. deep: opened all the way. seen: 0 hides the words. */
  step(dt, time, { open = 0, busy = 0, deep = 0, seen = 1 } = {}) {
    const o = this.open.step(open, dt), d = this.deep.step(deep, dt), b = this.busy.step(busy, dt), j = this.jolt.step(0, dt), c = clamp(o), k = this.big;
    const w = lerp(lerp(WIDE, this.W, o), this.deepW ?? 0, clamp(d, 0, 1.1)), h = HIGH + LIP * b * (1 - c) + this.H * Math.max(0, o) + this.deepH * d;
    this.shape(w, h + Math.max(0, j) * 12, lerp(10, 26 * k, c), lerp(6, 14 * k, c));
    this.swap = clamp((this.swap ?? 0) + (this.next ? dt : -dt) / .11); if (this.next && this.swap === 1) this.say(this.next);
    const f = this.face, say = ease(span(o, .5, .95)) * seen * (1 - this.swap);
    f.visible = say > .01 || !!this.next; f.material.opacity = say; f.scale.setScalar(lerp(.86, 1, say)); f.position.set((this.W - w) / 2 * clamp(d), -(HIGH + this.H / 2) - Math.max(0, j) * 5, 2);
    if (this.rows) { const s = ease(span(d, .55, 1)) * seen; this.rows.visible = s > .01; this.rows.material.opacity = s; this.rows.position.y = -(HIGH + this.H + this.deepH / 2) + (1 - s) * 12; }
    this.lip.visible = b > .02 && c < .9;
    this.lip.children.forEach((m, i) => { const q = .5 + .5 * Math.sin(time * 3.1 + i * 2.1) * Math.sin(time * 1.3 + i); m.scale.x = 22 + 14 * q; m.position.set(m.userData.x, -(HIGH + LIP / 2 - 2), 1.5); m.material.opacity = clamp(b) * (1 - c) * (.65 + .35 * q); });
    return o;
  }
}
