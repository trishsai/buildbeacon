// The hardware: a 15-key pad, a tablet, a phone, a handheld and a macropad. The key pictures are live SVG from keyface.js.
import * as T from 'three';
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import { slab, card, v3, softShadow } from './kit.js';
import { metal, plastic, glass, picture } from './props.js';
import { keyFace } from '../keyface.js';

/** Draws key faces into one shared texture. */
export class Faces {
  constructor(cols, rows, px = 288) { this.c = document.createElement('canvas'); this.c.width = cols * px; this.c.height = rows * px; this.x = this.c.getContext('2d'); this.px = px; this.cols = cols; this.rows = rows; this.x.fillStyle = '#1a1140'; this.x.fillRect(0, 0, this.c.width, this.c.height); this.t = new T.CanvasTexture(this.c); this.t.colorSpace = T.SRGBColorSpace; this.t.anisotropy = 8; this.keys = []; }
  set(i, face) { const s = JSON.stringify(face); if (this.keys[i] === s) return; this.keys[i] = s; const img = new Image(), px = this.px; img.onload = () => { if (this.keys[i] !== s) return; this.x.drawImage(img, (i % this.cols) * px, Math.floor(i / this.cols) * px, px, px); this.t.needsUpdate = true; }; img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(keyFace({ ...face, size: px })); }
  uv(g, i) { const u = g.attributes.uv, c = i % this.cols, r = Math.floor(i / this.cols); for (let k = 0; k < u.count; k++) u.setXY(k, (c + u.getX(k)) / this.cols, 1 - (r + 1 - u.getY(k)) / this.rows); return g; }
}

/** Flat pad in the XY plane, facing +z. */
export function keyPad(faces, { cols = 5, rows = 3, key = .62, gap = .2, body = '#fbe3ed', edge = .3 } = {}) {
  const g = new T.Group(), W = cols * key + (cols - 1) * gap + edge * 2, H = rows * key + (rows - 1) * gap + edge * 2; g.keys = [];
  const shell = new T.Mesh(slab(W, H, .26, .3, .06, 5), plastic(body, .32)); shell.position.z = -.13; g.add(shell);
  const inset = new T.Mesh(slab(W - .2, H - .2, .02, .22, .008), plastic('#eec6d8', .5)); inset.position.z = .0; g.add(inset);
  const wellG = [], sheen = sheenMat();
  for (let i = 0; i < cols * rows; i++) { const x = (i % cols - (cols - 1) / 2) * (key + gap), y = ((rows - 1) / 2 - Math.floor(i / cols)) * (key + gap), k = new T.Group(); k.position.set(x, y, 0);
    const w = slab(key + .07, key + .07, .02, .15, .006); w.translate(x, y, .008); wellG.push(w);
    const b = new T.Mesh(slab(key, key, .12, .13, .03, 4), plastic('#241650', .35)); b.position.z = .05; const f = new T.Mesh(faces.uv(card(key * .93, key * .93, .1), i), picture(faces.t)); f.position.z = .1125; const c = new T.Mesh(card(key * .97, key * .97, .115), sheen); c.position.z = .1165; k.add(b, f, c); k.userData = { i, down: 0 }; b.userData.key = f.userData.key = c.userData.key = k; g.add(k); g.keys.push(k); }
  g.add(new T.Mesh(mergeGeometries(wellG), plastic('#c9a3bd', .7))); return Object.assign(g, { W, H });
}

let _sheen; function sheenMat() { if (_sheen) return _sheen; const c = document.createElement('canvas'); c.width = c.height = 128; const x = c.getContext('2d'), g = x.createLinearGradient(0, 0, 70, 128); g.addColorStop(0, 'rgba(255,255,255,.55)'); g.addColorStop(.42, 'rgba(255,255,255,.12)'); g.addColorStop(.43, 'rgba(255,255,255,0)'); x.fillStyle = g; x.fillRect(0, 0, 128, 128); return _sheen = new T.MeshBasicMaterial({ map: new T.CanvasTexture(c), transparent: true, opacity: .32, depthWrite: false }); }
export function tablet(faces, W = 2.7, H = 1.9) { const g = new T.Group(); g.add(new T.Mesh(slab(W, H, .09, .17, .03, 4), metal('#efe0ee', .3, .5))); const f = new T.Mesh(slab(W - .04, H - .04, .01, .15, .003), glass('#0d0718')); f.position.z = .045; g.add(f);
  const bg = new T.Mesh(card(W - .2, H - .2, .06), new T.MeshBasicMaterial({ color: '#fbf1f6' })); bg.position.z = .0515; g.add(bg); const n = 8, cs = (W - .44) / 4 - .06; for (let i = 0; i < n; i++) { const m = new T.Mesh(faces.uv(card(cs, cs, .09), i), picture(faces.t)); m.position.set((i % 4 - 1.5) * (cs + .07), (.5 - Math.floor(i / 4)) * (cs + .07), .053); g.add(m); } return g; }
export function phone(faces) { const W = .78, H = 1.6, g = new T.Group(); g.add(new T.Mesh(slab(W, H, .085, .13, .03, 4), metal('#cdbbf2', .28, .55))); const f = new T.Mesh(slab(W - .03, H - .03, .01, .12, .003), glass('#0d0718')); f.position.z = .043; g.add(f); const bg = new T.Mesh(card(W - .07, H - .07, .1), new T.MeshBasicMaterial({ color: '#fbf1f6' })); bg.position.z = .0495; g.add(bg);
  const cs = .29; for (let i = 0; i < 8; i++) { const m = new T.Mesh(faces.uv(card(cs, cs, .06), [0, 5, 1, 2, 3, 6, 7, 10][i]), picture(faces.t)); m.position.set((i % 2 - .5) * (cs + .035), .47 - Math.floor(i / 2) * (cs + .035), .051); g.add(m); } const isl = new T.Mesh(card(.2, .055, .027), new T.MeshBasicMaterial({ color: '#07040f' })); isl.position.set(0, .71, .0515); g.add(isl); return g; }
export function handheld(faces) { const g = new T.Group(), M = plastic('#3b2a78', .42), D = plastic('#241650', .5); const mid = new T.Mesh(slab(2.7, 1.05, .16, .3, .06, 5), M); g.add(mid); for (const s of [-1, 1]) { const grip = new T.Mesh(slab(.62, 1.12, .24, .28, .09, 5), M); grip.position.set(s * 1.1, -.02, -.02); g.add(grip); const st = new T.Mesh(new T.CylinderGeometry(.115, .125, .12, 32), D); st.rotation.x = Math.PI / 2; st.position.set(s * 1.08, .24, .13); g.add(st); const cap = new T.Mesh(new T.TorusGeometry(.095, .02, 10, 32), plastic('#5b43a8', .4)); cap.position.set(s * 1.08, .24, .19); g.add(cap); const pad = new T.Mesh(slab(.3, .3, .02, .05, .006), D); pad.position.set(s * 1.08, -.17, .11); g.add(pad); }
  const scr = new T.Mesh(slab(1.56, .95, .012, .04, .003), glass('#0d0718')); scr.position.z = .084; g.add(scr); const bg = new T.Mesh(card(1.48, .87, .02), new T.MeshBasicMaterial({ color: '#fbf1f6' })); bg.position.z = .0915; g.add(bg); const cs = .32; for (let i = 0; i < 8; i++) { const m = new T.Mesh(faces.uv(card(cs, cs, .05), [0, 5, 1, 2, 10, 6, 7, 3][i]), picture(faces.t)); m.position.set((i % 4 - 1.5) * (cs + .035), (.5 - Math.floor(i / 4)) * (cs + .035), .093); g.add(m); } return g; }
export function macropad() { const g = new T.Group(); g.add(new T.Mesh(slab(1.25, 1.25, .2, .2, .05, 5), plastic('#ffd9e6', .4))); const cs = ['#ff5d80', '#fff6fa', '#fff6fa', '#fff6fa', '#8f63ea', '#fff6fa', '#fff6fa', '#fff6fa']; let n = 0; for (let y = 0; y < 3; y++) for (let x = 0; x < 3; x++) { if (x === 2 && y === 0) { const k = new T.Mesh(new T.CylinderGeometry(.13, .145, .2, 40), metal('#e8d6ff', .25, .7)); k.rotation.x = Math.PI / 2; k.position.set(.36, .36, .2); g.add(k); const d = new T.Mesh(slab(.02, .09, .01, .009, .002), plastic('#5b3fd0')); d.position.set(.36, .41, .303); g.add(d); continue; } const k = new T.Mesh(slab(.3, .3, .16, .07, .035, 4), plastic(cs[n++], .5)); k.position.set((x - 1) * .36, (1 - y) * .36, .17); g.add(k); } return g; }
/** Stand a flat object on the ground, leaning back. */
export function stand(obj, { x = 0, z = 0, lean = .5, turn = 0, h = 1, lift = 0, shadow = [2, 1.4] } = {}) { const p = new T.Group(); p.position.set(x, 0, z); p.rotation.y = turn; obj.rotation.x = -lean; obj.position.y = Math.cos(lean) * h / 2 + .06 + lift; p.add(obj); const s = softShadow(shadow[0], shadow[1], .42); s.position.set(0, .004, 0); p.add(s); p.userData.obj = obj; return p; }
export { v3 };
