// The thread: one glossy tube that can be drawn, pulled and tugged entirely on the GPU.
import * as T from 'three';
import { STUDIO, col, PAL, Spring, v3 } from './kit.js';

const ramp = stops => { const c = document.createElement('canvas'); c.width = 256; c.height = 1; const g = c.getContext('2d'), l = g.createLinearGradient(0, 0, 256, 0); stops.forEach(([p, h]) => l.addColorStop(p, h)); g.fillStyle = l; g.fillRect(0, 0, 256, 1); const t = new T.CanvasTexture(c); t.colorSpace = T.SRGBColorSpace; t.minFilter = t.magFilter = T.LinearFilter; return t; };
export const FLARE = [[0, '#ffb3cd'], [.18, '#f78fbd'], [.42, '#d36fce'], [.68, '#8450dd'], [1, '#4334c0']];

export function threadGeometry(curve, seg, rad) {
  const n = seg + 1, m = rad + 1, pos = new Float32Array(n * m * 3), nor = pos.slice(), cen = pos.slice(), aS = new Float32Array(n * m), idx = [];
  const f = curve.computeFrenetFrames(seg, false), p = v3(), q = v3();
  for (let i = 0; i < n; i++) { curve.getPointAt(i / seg, p); for (let j = 0; j < m; j++) { const a = j / rad * Math.PI * 2, k = i * m + j; q.copy(f.normals[i]).multiplyScalar(-Math.cos(a)).addScaledVector(f.binormals[i], Math.sin(a)); nor.set([q.x, q.y, q.z], k * 3); cen.set([p.x, p.y, p.z], k * 3); pos.set([p.x + q.x * .1, p.y + q.y * .1, p.z + q.z * .1], k * 3); aS[k] = i / seg; if (i < seg && j < rad) { const b = k + m; idx.push(k, b, k + 1, b, b + 1, k + 1); } } }
  const g = new T.BufferGeometry(); g.setAttribute('position', new T.BufferAttribute(pos, 3)); g.setAttribute('normal', new T.BufferAttribute(nor, 3)); g.setAttribute('aC', new T.BufferAttribute(cen, 3)); g.setAttribute('aS', new T.BufferAttribute(aS, 1)); g.setIndex(idx); g.computeBoundingSphere(); g.boundingSphere.radius *= 1.6;
  return g;
}

export function makeThread(points, o = {}) {
  const curve = points.getPointAt ? points : new T.CatmullRomCurve3(points.map(p => Array.isArray(p) ? v3(...p) : p), false, 'centripetal');
  curve.arcLengthDivisions = Math.max(400, (o.seg ?? 400));
  const len = curve.getLength();
  const u = { uR: { value: o.r ?? .1 }, uLen: { value: len }, uDraw: { value: 1 }, uTail: { value: 0 }, uTime: { value: 0 }, uRamp: { value: ramp(o.ramp ?? FLARE) }, uShift: { value: 0 }, uScale: { value: o.rampScale ?? 1 },
    uPullP: { value: v3() }, uPullD: { value: v3() }, uPullR: { value: o.pullR ?? .9 }, uWaveS: { value: -1 }, uWaveA: { value: 0 }, uWaveDir: { value: v3(0, 1, 0) }, uSway: { value: o.sway ?? 0 }, uAlarm: { value: 0 }, uAlarmC: { value: col(PAL.coral) },
    uSky: { value: col(o.sky ?? '#ffeaf3') }, uFloor: { value: col(o.floor ?? '#5a34b8') }, uRim: { value: col(o.rim ?? '#ff8fc0') }, uTaper: { value: new T.Vector3(...(o.taper ?? [2, 3, 1])) }, uGloss: { value: o.gloss ?? 1 }, uDeep: { value: o.deep ?? .5 }, uFade: { value: 1 } };
  const mat = new T.ShaderMaterial({ uniforms: u, transparent: !!o.transparent, vertexShader: `
    attribute vec3 aC; attribute float aS; varying vec3 vN,vV; varying float vS,vK; uniform float uR,uLen,uDraw,uTail,uTime,uPullR,uWaveS,uWaveA,uSway; uniform vec3 uPullP,uPullD,uWaveDir,uTaper;
    void main(){
      float r=uR*mix(1.,uTaper.z,smoothstep(uTaper.x,uTaper.y,aS)); float cap=max(uR/uLen,1e-5);
      // round the two live ends
      float e1=clamp((uDraw-aS)/cap,0.,1.), e0=clamp((aS-uTail)/cap,0.,1.);
      r*=sqrt(max(0.,1.-(1.-e1)*(1.-e1)))*sqrt(max(0.,1.-(1.-e0)*(1.-e0)));
      vec3 c=aC;
      float d=distance(c,uPullP); float w=exp(-d*d/(uPullR*uPullR)); c+=uPullD*w; r*=1.-.22*w*min(1.,length(uPullD));
      float ds=(aS-uWaveS)*uLen; float g=exp(-ds*ds*2.4)*uWaveA; c+=uWaveDir*g*r*3.2; r*=1.+.35*g;
      c.y+=sin(aS*uLen*1.7+uTime*1.1)*uSway; c.z+=cos(aS*uLen*1.3+uTime*.8)*uSway;
      vec4 mv=modelViewMatrix*vec4(c+normal*r,1.); vN=normalize(mat3(modelMatrix)*normal); vec4 wp=modelMatrix*vec4(c+normal*r,1.); vV=normalize(cameraPosition-wp.xyz); vS=aS; vK=g; gl_Position=projectionMatrix*mv;
    }`, fragmentShader: `${STUDIO} varying vec3 vN,vV; varying float vS,vK; uniform sampler2D uRamp; uniform float uShift,uScale,uDraw,uTail,uAlarm,uGloss,uDeep,uFade; uniform vec3 uAlarmC;
    void main(){
      if(vS>uDraw||vS<uTail) discard;
      vec3 n=normalize(vN),v=normalize(vV); float nv=max(dot(n,v),0.);
      vec3 base=texture2D(uRamp,vec2(fract(clamp(vS*uScale+uShift,0.,.999)),.5)).rgb;
      base=mix(base,uAlarmC,uAlarm);
      vec3 l=normalize(vec3(-.4,1.,.6)); float wrap=clamp(dot(n,l)*.5+.5,0.,1.);
      // gel: saturated at the core, light leaking through the lower edge
      vec3 deep=base*base*mix(1.,.55,uDeep);
      vec3 c=mix(deep,base,smoothstep(.05,.85,wrap));
      c+=base*pow(1.-nv,2.2)*.42*smoothstep(-.9,.4,-n.y+.2);
      c=mix(c,vec3(1.),smoothstep(.72,1.,wrap)*.10);
      float f=.045+.955*pow(1.-nv,5.);
      vec3 r=reflect(-v,n); vec3 e=studio(r);
      float key=box(r,vec3(-.35,1.,.55),vec3(0,0,1),vec2(.55,.17),.035)+.55*box(r,vec3(1.1,.35,.5),vec3(0,1,0),vec2(.07,.62),.04);
      c+=e*f*.62*uGloss; c=mix(c,vec3(1.),clamp(key*.72*uGloss,0.,.94));
      c+=vK*.25*base;
      gl_FragColor=vec4(c,uFade);
      #include <colorspace_fragment>
    }` });
  const mesh = new T.Mesh(threadGeometry(curve, o.seg ?? 400, o.rad ?? 18), mat); mesh.frustumCulled = false;
  const px = new Spring(0, 190, 9), py = new Spring(0, 190, 9), pz = new Spring(0, 190, 9);
  let tugT = -1, tugFrom = 0, tugTo = 1, tugDur = .9, tugAmp = 1;
  return Object.assign(mesh, { u, curve, len,
    target: v3(),
    tug(from = 0, to = 1, dur = .9, amp = 1) { tugT = 0; tugFrom = from; tugTo = to; tugDur = dur; tugAmp = amp; },
    tick(dt, time) { u.uTime.value = time; u.uPullD.value.set(px.step(this.target.x, dt), py.step(this.target.y, dt), pz.step(this.target.z, dt));
      if (tugT >= 0) { tugT += dt / tugDur; const t = Math.min(1, tugT); u.uWaveS.value = tugFrom + (tugTo - tugFrom) * t; u.uWaveA.value = Math.sin(Math.min(1, t * 1.02) * Math.PI) * tugAmp; if (tugT >= 1) { tugT = -1; u.uWaveA.value = 0; } } } });
}

// "tug", written in one stroke. Units: x-height 1. z separates the crossings.
export const TUG = [
  [.02, 1.95, .02], [.0, 1.5, .0], [-.02, .9, -.02], [.03, .38, 0], [.26, .04, 0], [.6, .0, 0], [.92, .24, 0], [1.1, .66, 0], [1.2, .98, 0], [1.34, 1.1, 0], [1.47, .96, 0], [1.5, .62, 0],
  [1.55, .28, 0], [1.78, .02, 0], [2.1, .0, 0], [2.38, .24, 0], [2.52, .66, 0], [2.6, .98, 0], [2.74, 1.1, 0], [2.87, .95, -.01], [2.9, .6, -.03], [2.96, .24, -.08], [3.2, .02, -.16], [3.52, .16, -.24], [3.96, .62, -.28],
  [4.36, 1.02, -.24], [4.44, 1.24, -.08], [4.2, 1.3, .1], [3.82, 1.08, .16], [3.56, .62, .16], [3.62, .14, .16], [3.96, -.02, .16], [4.28, .2, .16], [4.42, .62, .14], [4.5, .94, .12], [4.64, 1.04, .1], [4.77, .88, .06], [4.8, .4, .02], [4.8, -.45, -.02], [4.62, -1.08, -.05], [4.18, -1.3, -.04], [3.82, -1.02, .04], [4.0, -.66, .16], [4.7, -.36, .22], [5.5, .02, .1], [6.2, .5, 0],
];
export const TUG_BAR = [[-.52, 1.12, .2], [-.12, 1.2, .24], [.3, 1.2, .24], [.7, 1.3, .2]];
/** Relaxes a hand-placed path so no turn is tighter than the tube. */
export function relax(points, n = 420, passes = 14) { const c = new T.CatmullRomCurve3(points.map(p => Array.isArray(p) ? v3(...p) : p), false, 'centripetal'); let a = c.getSpacedPoints(n); for (let k = 0; k < passes; k++) a = a.map((p, i) => i === 0 || i === n ? p : p.clone().multiplyScalar(2).add(a[i - 1]).add(a[i + 1]).multiplyScalar(.25)); return new T.CatmullRomCurve3(a, false, 'centripetal'); }
