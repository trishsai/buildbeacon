// Owns the canvas. `p` is the story position: chapter number plus how far through it you are.
import * as T from 'three';
import { Stage, facing } from './stage.js';
import { environment } from './props.js';
import { Hero, Desk, Record, Past, Chip, Deck, Out } from './worlds.js';
import { clamp, span, ease } from './kit.js';

const KINDS = [Hero, Desk, Record, Past, Chip, Deck, Out];
export const CHAPTERS = KINDS.length;
const fit = {}, none = { x: 0, y: 0 };

export function createJourney(canvas, { still = false, dpr = 1.5, samples = 4 } = {}) {
  const stage = new Stage(canvas, { dpr, samples });
  environment(stage.r);
  const worlds = [], ready = new Set(), eye = { x: 0, y: 0 }, aim = { x: 0, y: 0 }, ray = new T.Raycaster(), ndc = new T.Vector2();
  let last = 0, over = null;

  /** Worlds are built the first time they are needed, or earlier when the page is idle. */
  const world = i => {
    if (worlds[i]) return worlds[i];
    const w = (worlds[i] = new KINDS[i]());
    w.still = still;
    if (stage.aspect) w.resize(stage.aspect);
    return w;
  };
  const cast = () => { ray.setFromCamera(ndc, world(api.at).cam); return ray; };

  const api = {
    stage, worlds, world, p: 0, at: 0,
    resize(w, h) { stage.resize(w, h, worlds.filter(Boolean)); },
    setDpr(v) { stage.dpr = v; stage.resize(stage.w, stage.h, []); },
    /** Compile shaders and upload pictures ahead of time, so entering a world never stutters. */
    async warm(i) {
      if (ready.has(i) || i >= CHAPTERS) return;
      ready.add(i);
      const w = world(i);
      w.update(0, 0, .016, none);
      stage.r.setRenderTarget(stage.main);
      await stage.r.compileAsync(w.scene, w.cam);
      w.scene.traverse(o => { const m = o.material?.map; if (m?.image?.width) stage.r.initTexture(m); });
    },
    pointer(x, y) { aim.x = x; aim.y = y; ndc.set(x, -y); },
    /** What the pointer is over, so the page can set a cursor and a label. */
    probe() { const w = world(api.at); over = w.hover?.(cast()) ?? null; return over; },
    down() { return world(api.at).down?.(cast(), over) ?? false; },
    move() { world(api.at).drag?.(cast()); },
    up() { world(api.at).up?.(); },
    render(ms) {
      const time = ms / 1000, dt = clamp(time - last, .001, .05);
      last = time;
      const p = clamp(api.p, 0, CHAPTERS - .0001), i = Math.floor(p), t = p - i, w = world(i);
      if (i !== api.at) { worlds[api.at]?.up?.(); api.at = i; }
      const k = Math.min(1, dt * 4);
      eye.x += (aim.x - eye.x) * k; eye.y += (aim.y - eye.y) * k;
      stage.r.info.reset();
      w.update(t, time, dt, eye);
      w.cam.updateMatrixWorld();
      // The surface we are heading into shows the next world, live.
      if (w.exit?.visible && i + 1 < CHAPTERS && w.exit.material.uniforms.uOn.value > .002) {
        const next = world(i + 1);
        next.update(0, time, dt, none);
        next.cam.updateMatrixWorld();
        // Far away the picture is small, so draw it small, in a few fixed sizes.
        const f = facing(w.exit, w.cam.fov, w.aspect, fit), near = f.d / Math.max(.001, w.cam.position.distanceTo(f.look));
        stage.through(next, w.exit, near > .8 ? 1 : near > .5 ? .8 : near > .3 ? .55 : .4);
      }
      // Coming out of the laptop, the display still shows where we were.
      if (w.entry && i > 0 && w.entry.material.uniforms.uOn.value > .002) {
        const prev = world(i - 1);
        prev.update(1, time, dt, none);
        prev.cam.updateMatrixWorld();
        stage.through(prev, w.entry, t < .12 ? 1 : .55);
      }
      let pix = 0;
      if (!still) {
        if (w.pix) pix = w.pix * ease(span(t, .82, 1));
        if (i > 0 && world(i - 1).pix) pix = Math.max(pix, world(i - 1).pix * (1 - ease(span(t, 0, .1))));
      }
      stage.draw(w, { pix, cell: 13 }, time);
      return stage.r.info.render;
    },
    dispose() { stage.r.dispose(); },
  };
  return api;
}
