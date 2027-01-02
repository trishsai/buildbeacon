// Modelled objects: laptop, chip, key deck and friends. Everything is built from rounded slabs so edges catch light.
import * as T from 'three';
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import { slab, card, col, v3, softShadow, roundedShape, tex } from './kit.js';
import { portal } from './stage.js';
import { Notch, SCREEN } from './notch.js';

let envTex;
export function environment(renderer) {
  const s = new T.Scene(), g = new T.SphereGeometry(10, 32, 16);
  s.add(new T.Mesh(g, new T.ShaderMaterial({ side: T.BackSide, vertexShader: 'varying vec3 d; void main(){ d=normalize(position); gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.); }', fragmentShader: `varying vec3 d; void main(){ float h=normalize(d).y; vec3 c=mix(vec3(.30,.16,.46),vec3(.56,.47,.56),smoothstep(-.7,.25,h)); c=mix(c,vec3(.66,.62,.68),smoothstep(.2,1.,h)); gl_FragColor=vec4(c,1.); }` })));
  const strip = (x, y, z, w, h, i, c = '#fff') => { const m = new T.Mesh(new T.PlaneGeometry(w, h), new T.MeshBasicMaterial({ color: col(c).multiplyScalar(i), side: T.DoubleSide })); m.position.set(x, y, z); m.lookAt(0, 0, 0); s.add(m); };
  strip(-3, 7, 3, 5, 1.8, 3.4); strip(7, 2, 3, 1.1, 6, 2.6); strip(-7, .5, 1, 1.2, 5, 1.6, '#ffb3d1'); strip(0, 3, -8, 9, 1.2, 1.8, '#c9b5ff');
  const p = new T.PMREMGenerator(renderer); envTex = p.fromScene(s, .03).texture; p.dispose(); return envTex;
}
export const metal = (c, r = .34, m = .55) => new T.MeshStandardMaterial({ color: c, roughness: r, metalness: m, envMap: envTex, envMapIntensity: 1 });
export const plastic = (c, r = .4) => new T.MeshStandardMaterial({ color: c, roughness: r, metalness: 0, envMap: envTex, envMapIntensity: .9 });
export const glass = (c = '#0b0716', r = .06) => new T.MeshPhysicalMaterial({ color: c, roughness: r, metalness: 0, clearcoat: 1, clearcoatRoughness: .04, envMap: envTex, envMapIntensity: .8 });
export const picture = (map, o = {}) => new T.MeshBasicMaterial({ map, transparent: true, toneMapped: false, ...o });
export const lights = s => { const k = new T.DirectionalLight('#fff6fa', 1.15); k.position.set(-4, 7, 5); s.add(k); };

const ROWS = [[['esc', 1.55], 'F1', 'F2', 'F3', 'F4', 'F5', 'F6', 'F7', 'F8', 'F9', 'F10', 'F11', 'F12', ['', 1]], ['`', '1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '-', '=', ['delete', 1.55]], [['tab', 1.55], ...'QWERTYUIOP[]', '\\'], [['caps', 1.82], ...'ASDFGHJKL;\'', ['return', 1.82]], [['shift', 2.36], ...'ZXCVBNM,./', ['shift', 2.36]], ['fn', '⌃', '⌥', ['⌘', 1.28], ['', 5.35], ['⌘', 1.28], '⌥', '◂', '▴▾', '▸']];
function keyboard(W, D, tint, ink) {
  const g = new T.Group(), geos = [], c = document.createElement('canvas'); c.width = 2048; c.height = Math.round(2048 * D / W); const x = c.getContext('2d'); x.fillStyle = ink; x.textAlign = 'center'; x.textBaseline = 'middle';
  const gap = .028, rowH = (D - gap * 5) / 5.62;
  let y = D / 2;
  ROWS.forEach((row, ri) => { const h = ri === 0 ? rowH * .62 : rowH, units = row.reduce((a, k) => a + (Array.isArray(k) ? k[1] : 1), 0), u = (W - gap * (row.length - 1)) / units; let px = -W / 2;
    row.forEach(k => { const [t, n] = Array.isArray(k) ? k : [k, 1], w = u * n, geo = slab(w, h, .05, .035, .012, 2); geo.translate(px + w / 2, y - h / 2, 0); geos.push(geo);
      const cx = (px + w / 2 + W / 2) / W * c.width, cy = (D / 2 - y + h / 2) / D * c.height, s = t.length > 2 ? 19 : ri === 0 ? 17 : 30; x.font = `500 ${s}px "Sleeve Sans", system-ui`; x.fillText(t.length > 2 ? t : t.toUpperCase(), cx, cy); px += w + gap; }); y -= h + gap; });
  const keys = new T.Mesh(mergeGeometries(geos), plastic(tint, .55)); g.add(keys); const t = new T.CanvasTexture(c); t.colorSpace = T.SRGBColorSpace; t.anisotropy = 8;
  const legend = new T.Mesh(new T.PlaneGeometry(W, D), new T.MeshBasicMaterial({ map: t, transparent: true, depthWrite: false })); legend.position.z = .028; g.add(legend); geos.forEach(q => q.dispose()); return g;
}

/** Laptop. Origin at the hinge line, base extends toward +z. 1 unit = 10 cm. */
export function laptop({ body = '#efb4cf', keys = '#fdeef5', ink = '#8a4f9e', rest } = {}) {
  const g = new T.Group(), W = 3.04, D = 2.12, B = .085, M = metal(body, .27, .5), dark = new T.MeshStandardMaterial({ color: '#120b22', roughness: .5 });
  const base = new T.Mesh(slab(W, D, B, .13, .03, 4), M); base.rotation.x = -Math.PI / 2; base.position.set(0, 0, D / 2); g.add(base);
  const well = new T.Mesh(slab(2.74, 1.02, .01, .05, 0), metal('#cf8fb4', .6, .2)); well.rotation.x = -Math.PI / 2; well.position.set(0, B / 2 - .002, .72); g.add(well);
  const kb = keyboard(2.68, .96, keys, ink); kb.rotation.x = -Math.PI / 2; kb.position.set(0, B / 2 + .012, .72); g.add(kb);
  const pad = new T.Mesh(slab(1.24, .78, .01, .05, .003), metal('#f6cadd', .32, .3)); pad.rotation.x = -Math.PI / 2; pad.position.set(0, B / 2 + .001, 1.68); g.add(pad);
  const rim = new T.Mesh(new T.ShapeGeometry(roundedShape(1.262, .802, .06)), metal('#c98bb0', .5, .2)); rim.rotation.x = -Math.PI / 2; rim.position.set(0, B / 2 + .0005, 1.68); g.add(rim);
  for (const s of [-1, 1]) { const hole = new T.InstancedMesh(new T.CircleGeometry(.0065, 6), dark, 160), m = new T.Matrix4(), q = new T.Quaternion().setFromEuler(new T.Euler(-Math.PI / 2, 0, 0)); for (let i = 0; i < 160; i++) m.compose(v3(s * (1.425 + (i % 4) * .018), B / 2 + .002, .28 + Math.floor(i / 4) * .0225), q, v3(1, 1, 1)), hole.setMatrixAt(i, m); g.add(hole); }
  const lip = new T.Mesh(slab(.44, .05, .02, .025, .004), metal('#c98bb0', .5, .2)); lip.position.set(0, B / 2 - .004, D - .012); lip.rotation.x = -Math.PI / 2; g.add(lip);
  const lid = new T.Group(); lid.position.set(0, B / 2 + .01, .03); g.add(lid);
  const LH = 2.06, back = new T.Mesh(slab(W, LH, .05, .13, .02, 4), M); back.position.set(0, LH / 2, -.03); lid.add(back);
  const bez = new T.Mesh(slab(W - .035, LH - .035, .012, .115, .004), new T.MeshBasicMaterial({ color: '#0a0616' })); bez.position.set(0, LH / 2, -.002); lid.add(bez);
  const sw = 2.9, sh = 1.88, scr = portal(card(sw, sh, .055), sw, sh); scr.position.set(0, LH / 2 + .012, .006); lid.add(scr);
  if (rest) { scr.material.uniforms.uRest.value = rest; scr.material.uniforms.uHasRest.value = 1; }
  // one unit inside the notch is one display point
  const notch = new Notch({ big: 2 }); notch.scale.setScalar(sw / SCREEN); notch.position.set(0, LH / 2 + .012 + sh / 2, .0072); lid.add(notch);
  const foot = softShadow(W * 1.5, D * 1.7, .5); foot.position.set(0, -B / 2 - .02, D / 2 + .05); g.add(foot);
  return Object.assign(g, { lid, screen: scr, notch, back, open(a) { lid.rotation.x = Math.PI / 2 - a; }, W, D, LH });
}
