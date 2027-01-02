// Shared maths, palette and materials for every set in the journey.
import * as T from 'three';

export const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
export const lerp = (a, b, t) => a + (b - a) * t;
export const span = (v, a, b) => clamp((v - a) / (b - a));
export const ease = t => t * t * (3 - 2 * t);
export const easeIn = t => t * t * t;
export const easeOut = t => 1 - (1 - t) ** 3;
export const inOut = t => (t < .5 ? 4 * t * t * t : 1 - (-2 * t + 2) ** 3 / 2);
export const damp = (a, b, k, dt) => lerp(a, b, 1 - Math.exp(-k * dt));
export const v3 = (x = 0, y = 0, z = 0) => new T.Vector3(x, y, z);
export const col = h => new T.Color(h);
export const bump = (v, a, b) => { const t = span(v, a, b); return Math.sin(t * Math.PI); };

export const PAL = { paper: '#fbf6f7', blush: '#f7f2f2', pink: '#f6a2c2', orchid: '#cd6fc7', violet: '#7846d2', indigo: '#382da8', ink: '#1a1140', coral: '#ff4f6d', amber: '#ff9a3d' };

export class Spring {
  constructor(v = 0, k = 170, c = 16) { this.v = v; this.x = v; this.d = 0; this.k = k; this.c = c; }
  step(to, dt) { const n = Math.max(1, Math.ceil(dt / .008)), h = dt / n; for (let i = 0; i < n; i++) { this.d += (-(this.x - to) * this.k - this.d * this.c) * h; this.x += this.d * h; } return this.x; }
}

export const NOISE = /* glsl */`
float hash(vec2 p){ p=fract(p*vec2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
float vnoise(vec2 p){ vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f); return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y); }
float fbm(vec2 p){ float a=.5,s=0.; for(int i=0;i<4;i++){ s+=a*vnoise(p); p=p*2.03+17.1; a*=.5; } return s; }`;

// Studio lighting written as a function of direction, so gloss is art-directed instead of depending on an HDR file.
export const STUDIO = /* glsl */`
uniform vec3 uSky,uFloor,uRim;
float box(vec3 r,vec3 d,vec3 u,vec2 s,float b){ vec3 n=normalize(d); float z=dot(r,n); if(z<=0.) return 0.; vec3 a=normalize(cross(u,n)),c=cross(n,a); vec2 p=vec2(dot(r,a),dot(r,c))/z; vec2 q=abs(p)-s; return 1.-smoothstep(-b,b,max(q.x,q.y)); }
vec3 studio(vec3 r){
  float h=r.y*.5+.5;
  vec3 c=mix(uFloor,uSky,smoothstep(.15,.95,h));
  c+=vec3(1.)*box(r,vec3(-.35,1.,.55),vec3(0,0,1),vec2(.62,.26),.05)*1.25;
  c+=vec3(1.,.97,1.)*box(r,vec3(1.1,.35,.5),vec3(0,1,0),vec2(.13,.72),.05)*.85;
  c+=uRim*box(r,vec3(-1.,-.15,-.35),vec3(0,1,0),vec2(.3,.9),.25)*.9;
  c+=uRim*smoothstep(-.35,-1.,r.y)*.35;
  return c;
}`;

/** The backdrop: light rising off a curved horizon. A function of view direction, so it is identical inside a portal and outside it. */
export function flareDome(o = {}) {
  const u = { uTime: { value: 0 }, uBase: { value: col(o.base ?? PAL.paper) }, uA: { value: col(o.a ?? PAL.pink) }, uB: { value: col(o.b ?? PAL.orchid) }, uC: { value: col(o.c ?? PAL.violet) }, uD: { value: col(o.d ?? PAL.indigo) },
    uLow: { value: col(o.low ?? PAL.paper) }, uHorizon: { value: o.horizon ?? -.18 }, uCurve: { value: o.curve ?? .32 }, uPower: { value: o.power ?? 1 }, uReach: { value: o.reach ?? .5 }, uLean: { value: o.lean ?? .0 } };
  const m = new T.Mesh(new T.SphereGeometry(400, 48, 32), new T.ShaderMaterial({
    side: T.BackSide, depthWrite: false, depthTest: false, uniforms: u,
    vertexShader: `varying vec3 vD; void main(){ vD=position; vec4 p=projectionMatrix*mat4(mat3(viewMatrix))*vec4(position,1.); gl_Position=p.xyww; }`,
    fragmentShader: `${NOISE} varying vec3 vD; uniform float uTime,uHorizon,uCurve,uPower,uReach,uLean; uniform vec3 uBase,uA,uB,uC,uD,uLow;
    void main(){
      vec3 d=normalize(vD); float az=atan(d.x,-d.z), el=asin(clamp(d.y,-1.,1.));
      float arc=uHorizon-uCurve*az*az+uLean*az;
      float h=el-arc;
      // streaks fan out from the horizon and drift slowly
      float fan=az*(1.-h*.55)+h*.22;
      float s=fbm(vec2(fan*9.+uTime*.012,h*.7-uTime*.02)); float fine=vnoise(vec2(fan*90.,h*1.4-uTime*.03))*.5+vnoise(vec2(fan*210.,h*2.))*.5;
      float len=uReach*(.35+1.15*s)*(1.-.35*az*az);
      float t=clamp(h/max(len,.02),0.,1.5);
      float glow=exp(-t*2.6)*(.86+.28*fine);
      glow*=uPower*smoothstep(1.9,.2,abs(az));
      vec3 c=uBase;
      c=mix(c,uA,smoothstep(.02,.34,glow)*.92);
      c=mix(c,uB,smoothstep(.26,.58,glow));
      c=mix(c,uC,smoothstep(.46,.78,glow));
      c=mix(c,uD,smoothstep(.70,1.02,glow));
      // below the horizon: a thin hot rim, then paper again
      float under=smoothstep(0.,-.012,h);
      float rim=exp(h*34.)*uPower*smoothstep(1.7,.3,abs(az));
      vec3 lo=mix(uLow,uA,clamp(rim*1.15,0.,1.)); lo=mix(lo,uD,clamp(rim*1.6-.75,0.,1.));
      c=mix(c,lo,under);
      gl_FragColor=vec4(c,1.);
      #include <colorspace_fragment>
    }` }));
  m.renderOrder = -100; m.frustumCulled = false; m.userData.u = u;
  return m;
}

/** A soft round shadow. Cheaper and calmer than a shadow map for objects that float. */
let shadowTex;
export function softShadow(w, d, o = .35, tint = '#3a2468') {
  if (!shadowTex) { const c = document.createElement('canvas'); c.width = c.height = 128; const g = c.getContext('2d'), r = g.createRadialGradient(64, 64, 0, 64, 64, 64); for (let i = 0; i <= 8; i++) { const t = i / 8; r.addColorStop(t, `rgba(255,255,255,${(1 - t) ** 2.2})`); } g.fillStyle = r; g.fillRect(0, 0, 128, 128); shadowTex = new T.CanvasTexture(c); }
  const m = new T.Mesh(new T.PlaneGeometry(w, d), new T.MeshBasicMaterial({ map: shadowTex, color: tint, transparent: true, opacity: o, depthWrite: false }));
  m.rotation.x = -Math.PI / 2; m.renderOrder = -5; return m;
}

export function roundedShape(w, h, r) { const s = new T.Shape(), x = -w / 2, y = -h / 2; r = Math.min(r, w / 2, h / 2); s.moveTo(x + r, y); s.lineTo(x + w - r, y); s.quadraticCurveTo(x + w, y, x + w, y + r); s.lineTo(x + w, y + h - r); s.quadraticCurveTo(x + w, y + h, x + w - r, y + h); s.lineTo(x + r, y + h); s.quadraticCurveTo(x, y + h, x, y + h - r); s.lineTo(x, y + r); s.quadraticCurveTo(x, y, x + r, y); return s; }

/** Rounded slab lying in XY with thickness along Z, centred. */
export function slab(w, h, d, r = .1, bevel = .02, seg = 3) {
  const g = new T.ExtrudeGeometry(roundedShape(w - bevel * 2, h - bevel * 2, Math.max(.001, r - bevel)), { depth: Math.max(.0001, d - bevel * 2), bevelEnabled: bevel > 0, bevelSize: bevel, bevelThickness: bevel, bevelSegments: seg, curveSegments: 10 });
  g.translate(0, 0, -(d - bevel * 2) / 2); return g;
}
/** Flat rounded rectangle with 0..1 UVs. */
export function card(w, h, r) { const g = new T.ShapeGeometry(roundedShape(w, h, r), 10), p = g.attributes.position, uv = g.attributes.uv; for (let i = 0; i < p.count; i++) uv.setXY(i, p.getX(i) / w + .5, p.getY(i) / h + .5); return g; }

const loader = new T.TextureLoader();
export const pending = [];
export function tex(src, { flip = true, aniso = 8 } = {}) {
  const t = loader.load(src, () => {}, undefined, () => {}); t.colorSpace = T.SRGBColorSpace; t.anisotropy = aniso; t.flipY = flip; t.generateMipmaps = true; t.minFilter = T.LinearMipmapLinearFilter;
  return t;
}
