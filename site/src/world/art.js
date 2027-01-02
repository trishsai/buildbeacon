// Dev only: renders still artwork (icon, cords) from the same thread the site uses. Built with --serve.
import * as T from 'three';
import { makeThread, relax } from './thread.js';
import { flareDome } from './kit.js';

/** The curve the page's cords follow, 0..1 across, in units of the cord's width. Shared with tags.js. */
export const sag = [x => .035 * Math.sin(x * 5.2 + .4) + .012 * Math.sin(x * 11), x => .034 * Math.sin(x * 4.6 + 3.3) + .011 * Math.sin(x * 9 + 1)];

function shoot(w, h, build, back) {
  const c = document.createElement('canvas'), r = new T.WebGLRenderer({ canvas: c, alpha: true, antialias: true, preserveDrawingBuffer: true });
  r.setSize(w, h, false); r.setClearColor(0, back ? 1 : 0);
  const s = new T.Scene(), cam = new T.OrthographicCamera(-w / h, w / h, 1, -1, -50, 50); cam.position.z = 8;
  build(s, cam); r.render(s, cam); const u = c.toDataURL('image/png'); r.dispose(); return u;
}
export const cord = (i, w = 2880, h = 420) => shoot(w, h, (s, cam) => {
  const W = w / h, pts = []; for (let k = -2; k <= 62; k++) { const x = k / 60; pts.push([(x * 2 - 1) * W, -sag[i](x) * W * 2, 0]); }
  s.add(makeThread(relax(pts, 300, 2), { r: .082, seg: 900, rad: 40, ramp: i ? [[0, '#4a38c8'], [.45, '#8450dd'], [.75, '#d36fce'], [1, '#ff9cc2']] : [[0, '#ff9cc2'], [.35, '#d36fce'], [.7, '#8450dd'], [1, '#4a38c8']] }));
});
export const mark = (size, { back = true, z = 1 } = {}) => shoot(size, size, (s, cam) => {
  if (back) { const d = flareDome({ horizon: -.5, curve: .42, reach: .6, power: .98, base: '#fff6fa', low: '#ffe3ee' }); d.material.vertexShader = 'varying vec3 vD; void main(){ vD=normalize(vec3((uv.x*2.-1.)*.62,(uv.y*2.-1.)*.62,-1.)); gl_Position=vec4(uv*2.-1.,.999,1.); }'; d.geometry = new T.PlaneGeometry(2, 2); d.material.side = T.DoubleSide; d.userData.u.uTime.value = 3; s.add(d); }
  const g = new T.Group();
  g.add(makeThread(relax([[-.1, .72, 0], [-.1, .3, 0], [-.1, -.1, 0], [-.04, -.42, 0], [.16, -.62, 0], [.44, -.6, 0]], 200, 6), { r: .165, seg: 300, rad: 60, ramp: [[0, '#ff8fb8'], [.45, '#cd6fc7'], [1, '#4a34c8']] }));
  g.add(makeThread(relax([[-.62, .2, .3], [-.3, .3, .34], [.06, .27, .34], [.38, .38, .3], [.58, .66, .2], [.68, 1.1, .1], [.72, 1.5, 0]], 200, 6), { r: .15, seg: 300, rad: 60, taper: [.42, .72, .34], ramp: [[0, '#ff9cc2'], [.35, '#ff7fae'], [.75, '#ff5d90'], [1, '#ff7fae']] }));
  g.scale.setScalar(z); s.add(g);
}, back);
/** "404" in one stroke, for the page that isn't there. The end is frayed loose rather than plugged in. */
const four = (x, z = 0) => [[x + .16, 1.95, z], [x + .02, 1.35, z], [x - .06, .84, z], [x + .2, .6, z], [x + .72, .62, z - .05], [x + 1.28, .74, z - .12], [x + 1.62, 1.08, z - .1], [x + 1.56, 1.6, z + .06], [x + 1.24, 1.8, z + .24], [x + 1.02, 1.4, z + .34], [x + .98, .7, z + .34], [x + .98, .0, z + .2]];
export const lost = (w = 1800, h = 760) => shoot(w, h, (s, cam) => {
  const pts = [[-6.2, .7, 0], [-5.2, 1.3, 0], [-4.4, 2.0, 0], [-3.7, 2.42, 0], [-3.24, 2.3, 0], ...four(-3.3).slice(1), [-2.2, -.52, .1], [-1.7, -.72, 0], [-1.05, -.42, -.05], [-.95, .4, -.05], [-.75, 1.4, -.05], [-.05, 1.92, -.05], [.68, 1.5, -.02], [.9, .7, .02], [.6, -.15, .08], [-.1, -.42, .16], [-.72, 0, .26], [-.98, .8, .3], [-.7, 1.72, .28], [.1, 2.3, .1], [1.2, 2.45, 0], [1.72, 2.3, 0], ...four(1.75), [3, -.5, .1], [3.5, -.9, 0], [4.3, -.82, -.1], [5.4, -.3, -.1]];
  const g = new T.Group(); g.add(makeThread(relax(pts, 700, 8), { r: .17, seg: 1100, rad: 36, taper: [.93, .995, .55] })); g.scale.setScalar(.5); g.position.set(-.16, -.37, 0); s.add(g);
});
window.art = { cord, mark, lost };
