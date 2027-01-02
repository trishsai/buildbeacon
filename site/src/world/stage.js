// One canvas, several small worlds. A world can hold a portal: a surface that shows the next world live.
// When the camera reaches the surface the two pictures are identical, so the swap has no cut.
import * as T from 'three';
import { clamp, lerp, ease, span, NOISE } from './kit.js';

const D = Math.PI / 180;

export class World {
  constructor({ fov = 30 } = {}) { this.scene = new T.Scene(); this.cam = new T.PerspectiveCamera(fov, 1, .02, 900); this.fov = fov; this.look = new T.Vector3(); this.entry = null; this.exit = null; }
  /** Camera helper: position, target and roll, with extra distance on narrow screens. */
  aim(pos, look, roll = 0) { this.cam.position.copy(pos); this.cam.up.set(Math.sin(roll), Math.cos(roll), 0); this.cam.lookAt(look); }
  resize(aspect) { this.aspect = aspect; this.cam.aspect = aspect; this.cam.updateProjectionMatrix(); }
  update() {}
}

/** A surface that shows another world. w/h are its size in local units. */
export function portal(geometry, w, h, { fill = 1, round = false, tint = '#ffffff' } = {}) {
  const m = new T.Mesh(geometry, new T.ShaderMaterial({ transparent: round, uniforms: { map: { value: null }, uOn: { value: 0 }, uRest: { value: null }, uHasRest: { value: 0 }, uTint: { value: new T.Color(tint) }, uRect: { value: new T.Vector4(0, 0, 1, 1) }, uRound: { value: round ? 1 : 0 }, uFade: { value: 1 } },
    vertexShader: `varying vec2 vUv; void main(){ vUv=uv; gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.); }`,
    fragmentShader: `varying vec2 vUv; uniform sampler2D map,uRest; uniform float uOn,uHasRest,uRound,uFade; uniform vec3 uTint; uniform vec4 uRect; void main(){ vec3 a=texture2D(map,vUv).rgb; vec3 b=uHasRest>.5?texture2D(uRest,uRect.xy+vUv*uRect.zw).rgb:uTint; float al=uFade; if(uRound>.5){ float d=length(vUv-.5); al*=1.-smoothstep(.488,.5,d); } gl_FragColor=vec4(mix(b,a,uOn),al); }` }));
  m.userData.size = [w, h]; m.userData.fill = fill; return m;
}

const _n = new T.Vector3(), _c = new T.Vector3(), _q = new T.Quaternion(), _s = new T.Vector3(), _u = new T.Vector3();
/** Camera pose at which a portal exactly fills the view. */
export function facing(mesh, fov, aspect, out = {}) {
  mesh.updateWorldMatrix(true, false); mesh.matrixWorld.decompose(_c, _q, _s);
  const [w, h] = mesh.userData.size, k = mesh.userData.fill, W = w * _s.x * k, H = h * _s.y * k, tan = Math.tan(fov * D / 2);
  const d = aspect >= W / H ? (W / 2) / (tan * aspect) : (H / 2) / tan;
  _n.set(0, 0, 1).applyQuaternion(_q); _u.set(0, 1, 0).applyQuaternion(_q);
  out.pos = (out.pos ?? new T.Vector3()).copy(_c).addScaledVector(_n, d); out.look = (out.look ?? new T.Vector3()).copy(_c); out.up = (out.up ?? new T.Vector3()).copy(_u); out.d = d; return out;
}

export class Stage {
  constructor(canvas, { dpr = 1.5, samples = 4 } = {}) {
    const r = this.r = new T.WebGLRenderer({ canvas, antialias: false, alpha: false, powerPreference: 'high-performance', stencil: false });
    r.toneMapping = T.NoToneMapping; r.setClearColor('#fbf6f7'); r.info.autoReset = false; this.dpr = dpr; this.samples = samples;
    const o = { type: T.HalfFloatType, samples, depthBuffer: true, generateMipmaps: false };
    this.main = new T.WebGLRenderTarget(4, 4, o); this.sub = new T.WebGLRenderTarget(4, 4, { ...o, minFilter: T.LinearFilter });
    this.pcam = new T.PerspectiveCamera(30, 1, .02, 900);
    this.fs = new T.Mesh(new T.PlaneGeometry(2, 2), new T.ShaderMaterial({ depthTest: false, depthWrite: false, uniforms: { map: { value: this.main.texture }, uRes: { value: new T.Vector2() }, uPix: { value: 0 }, uCell: { value: 12 }, uC: { value: new T.Vector2(.5, .5) }, uTime: { value: 0 }, uTintA: { value: new T.Color('#f6a2c2') }, uTintB: { value: new T.Color('#7846d2') }, uTintC: { value: new T.Color('#382da8') }, uVeil: { value: 0 }, uVeilC: { value: new T.Color('#fbf6f7') } },
      vertexShader: `varying vec2 vUv; void main(){ vUv=uv; gl_Position=vec4(position.xy,0.,1.); }`,
      fragmentShader: `${NOISE} varying vec2 vUv; uniform sampler2D map; uniform vec2 uRes,uC; uniform float uPix,uCell,uTime,uVeil; uniform vec3 uTintA,uTintB,uTintC,uVeilC;
      vec3 look(vec2 uv){ return min(texture2D(map,uv).rgb,vec3(1.)); }
      void main(){
        vec3 c=look(vUv);
        if(uPix>.001){
          // the picture breaks into display pixels, spreading from where the camera is heading
          float cs=uCell; vec2 id=floor(gl_FragCoord.xy/cs); vec2 f=fract(gl_FragCoord.xy/cs)-.5;
          float big=vnoise(id*.11+uTime*.25); float n=hash(id+.5);
          float r=distance((id+.5)*cs/uRes*vec2(uRes.x/uRes.y,1.),uC*vec2(uRes.x/uRes.y,1.));
          float on=smoothstep(0.,.16,uPix*1.75-(n*.38+big*.34+(1.-smoothstep(0.,1.1,r))*.0+r*.42));
          vec3 p=look((id+.5)*cs/uRes); float l=dot(p,vec3(.3,.55,.15)); l=pow(clamp(l,0.,1.),.7)+(n-.5)*.22;
          vec3 g=mix(uTintC,uTintB,smoothstep(.05,.4,l)); g=mix(g,uTintA,smoothstep(.38,.72,l)); g=mix(g,vec3(1.,.97,.98),smoothstep(.74,1.,l));
          float body=1.-smoothstep(.40,.47,max(abs(f.x),abs(f.y)));
          vec3 cell=mix(p,g,.72*uPix); cell=mix(cell*mix(.82,1.,1.-uPix*.5),cell,body);
          c=mix(c,cell,on);
        }
        c=mix(c,uVeilC,uVeil);
        c+=(hash(gl_FragCoord.xy+fract(uTime)*71.)-.5)/200.;
        gl_FragColor=vec4(c,1.);
        #include <colorspace_fragment>
      }` })); this.fs.frustumCulled = false; this.fsScene = new T.Scene(); this.fsScene.add(this.fs); this.fsCam = new T.Camera();
  }
  resize(w, h, worlds) {
    this.w = w; this.h = h; this.r.setPixelRatio(this.dpr); this.r.setSize(w, h, false);
    const pw = Math.round(w * this.dpr), ph = Math.round(h * this.dpr); this.main.setSize(pw, ph); this.fs.material.uniforms.uRes.value.set(pw, ph); this.aspect = w / h;
    worlds.forEach(x => x.resize(this.aspect));
  }
  /** Render world `b` as it will look once the camera reaches the portal, slightly wider so the whole surface is covered. */
  through(b, mesh, near = 1) {
    const [w, h] = mesh.userData.size, aq = w / h, tan = Math.tan(b.cam.fov * D / 2), t2 = (this.aspect >= aq ? tan * this.aspect / aq : tan) / mesh.userData.fill;
    const c = this.pcam; c.fov = Math.atan(t2) * 2 / D; c.aspect = aq; c.near = b.cam.near; c.far = b.cam.far; c.updateProjectionMatrix(); b.cam.updateMatrixWorld(); c.matrixAutoUpdate = false; c.matrix.copy(b.cam.matrixWorld); c.matrixWorld.copy(b.cam.matrixWorld); c.matrixWorldInverse.copy(c.matrixWorld).invert(); c.matrixWorldAutoUpdate = false;
    let ph = this.h * this.dpr * (t2 / tan), pw = ph * aq; const k = Math.min(near, 2300 / Math.max(pw, ph)); pw = Math.round(pw * k); ph = Math.round(ph * k);
    if (Math.abs(this.sub.width - pw) > 2 || Math.abs(this.sub.height - ph) > 2) this.sub.setSize(pw, ph);
    this.r.setRenderTarget(this.sub); this.r.clear(); this.r.render(b.scene, c); mesh.material.uniforms.map.value = this.sub.texture;
  }
  draw(world, fx = {}, time = 0) {
    const u = this.fs.material.uniforms; u.uPix.value = fx.pix ?? 0; u.uCell.value = Math.max(2, (fx.cell ?? 12) * this.dpr); u.uTime.value = time; u.uVeil.value = fx.veil ?? 0; if (fx.c) u.uC.value.set(fx.c[0], fx.c[1]);
    this.r.setRenderTarget(this.main); this.r.clear(); this.r.render(world.scene, world.cam); this.r.setRenderTarget(null); this.r.render(this.fsScene, this.fsCam);
  }
}

const A = {}, tmpP = new T.Vector3(), tmpL = new T.Vector3(), tmpU = new T.Vector3();
/** Blend a camera from where it is now to the pose that fills a portal. */
export function flyInto(world, mesh, t) {
  if (t <= 0) return; facing(mesh, world.cam.fov, world.aspect, A); const e = ease(t);
  const dist = tmpP.copy(world.cam.position).sub(A.pos).length();
  // approach logarithmically: constant perceived speed when the scale changes a lot
  tmpL.set(0, 0, -1).applyQuaternion(world.cam.quaternion).multiplyScalar(dist + A.d).add(world.cam.position).lerp(A.look, ease(span(t, 0, .7)));
  const startD = world.cam.position.distanceTo(A.look), d = Math.exp(lerp(Math.log(startD), Math.log(A.d), e));
  tmpP.copy(world.cam.position).sub(A.look).normalize(); tmpU.copy(A.pos).sub(A.look).normalize(); tmpP.lerp(tmpU, ease(span(t, 0, .85))).normalize();
  const up = world.cam.up.clone().lerp(A.up, ease(t)).normalize(); world.cam.position.copy(A.look).addScaledVector(tmpP, d); world.cam.up.copy(up); world.cam.lookAt(tmpL.lerp(A.look, ease(span(t, .4, .95))));
}
export { clamp };
