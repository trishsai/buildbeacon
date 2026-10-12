// Scroll is the only clock. The same scroll position always gives the same picture, forwards or backwards.
const WEIGHT = [1.5, 2.3, 1.5, 1.9, 1.7, 1.6, 1.6]; // screens of scrolling per chapter
const REST = [0, 1.45, 2.4, 3.1, 4.4, 5.72, 6.97]; // where a chapter is composed; rail links land here
const APPS = { t3: ['T3 Code', 'Its agents tug through their own hooks'], claude: ['Claude Code', 'Asks, waits, finishes. You’ll know which'], codex: ['Codex', 'Your turn. No rush'], grok: ['Grok', 'Has opinions about your build'], muse: ['Muse', 'Struck. Try again after lunch'], swaypad: ['Swaypad', 'Hold a key, the trackpad becomes controls'], clearstage: ['Clearstage', 'Tidies your Mac before you share it'], metricroot: ['Metricroot', 'Finds the rows behind a changed number'], yare: ['Yare', 'Cash or points?'], curlew: ['Curlew', 'Ask without saying a word'], kineframe: ['Kineframe', 'A movement atlas in 3D'], lamphouse: ['Lamphouse', 'Build your own movie server'] };

export async function tour(el) {
  const root = document.documentElement, canvas = el.querySelector('#world'), stage = el.querySelector('.stage'), tip = el.querySelector('#tip'), scrim = el.querySelector('.scrim'), rail = [...el.querySelectorAll('.rail a')], bead = el.querySelector('.rail i');
  const beats = [...el.querySelectorAll('.beat')].map(b => ({ b, r: b.dataset.show.split(',').map(Number) }));
  const total = WEIGHT.reduce((a, b) => a + b), starts = WEIGHT.map((_, i) => WEIGHT.slice(0, i).reduce((a, b) => a + b, 0));
  el.style.setProperty('--len', total + 1);
  const unit = () => stage.clientHeight;
  const toP = y => { const u = Math.max(0, y / unit()); let i = WEIGHT.length - 1; while (i && u < starts[i]) i--; return Math.min(6.9999, i + (u - starts[i]) / WEIGHT[i]); };
  const toY = p => { const i = Math.min(6, Math.floor(p)); return (starts[i] + (p - i) * WEIGHT[i]) * unit(); };
  const place = () => REST.forEach((p, i) => { el.querySelector('#b' + i).style.top = toY(p) + 'px'; });
  const words = p => {
    for (const { b, r } of beats) { const on = p > r[0] && p < r[1]; if (on !== b.classList.contains('on')) { b.classList.toggle('on', on); b.toggleAttribute('inert', !on); } }
    root.classList.toggle('dark', p > 1.86 && p < 2.17);
    root.classList.toggle('hush', p > (innerWidth < 1100 ? 1.33 : 1.47) && p < 1.9); // the open notch needs the top of the screen
    scrim.classList.toggle('on', innerWidth < 861 ? beats.some(x => x.b.classList.contains('on')) && p > .5 : p > 4.12 && p < 4.6);
    bead.style.setProperty('--bead', `${Math.min(6, p < 6.8 ? p : 6) * 30}px`);
  };
  place();
  let p = toP(scrollY - el.offsetTop);
  words(p);

  const { createJourney } = await import('./world.js');
  await document.fonts.load('600 60px "Sleeve Sans"');
  let dpr = Math.min(devicePixelRatio || 1, innerWidth < 861 ? 2 : 1.75);
  const world = createJourney(canvas, { dpr, samples: 4 });
  const size = () => { world.resize(stage.clientWidth, stage.clientHeight); place(); };
  size();
  new ResizeObserver(size).observe(stage);
  await world.warm(Math.floor(p));
  if (p >= 1) world.world(0).intro = 1;

  let visible = true, raf = 0, last = 0, slow = 0, n = 0, over = null, held = false, inside = false, press = null;
  const label = o => {
    const app = o?.kind === 'app' && APPS[o.id];
    tip.classList.toggle('on', !!app);
    if (app) { if (tip.dataset.id !== o.id) { tip.dataset.id = o.id; tip.replaceChildren(app[0], Object.assign(document.createElement('small'), { textContent: app[1] })); } tip.style.transform = `translate(${(o.x * .5 + .5) * stage.clientWidth}px, ${(-o.y * .5 + .5) * stage.clientHeight}px) translate(-50%, -100%)`; }
    canvas.style.cursor = !o ? '' : o.kind === 'held' ? 'grabbing' : o.kind === 'thread' ? 'grab' : 'pointer';
  };
  const frame = t => {
    raf = visible && !document.hidden ? requestAnimationFrame(frame) : 0;
    const dt = Math.min(.05, (t - last) / 1000 || .016);
    const goal = toP(scrollY - el.offsetTop), gap = Math.abs(goal - p);
    // Follow the wheel closely; after a jump, travel there rather than teleport, but not slowly.
    p += (goal - p) * (1 - Math.exp(-(gap > 1.2 ? 5 : 9) * dt));
    if (gap < .0004) p = goal;
    world.p = p; words(p);
    if (inside && !held) { over = world.probe(); label(over); }
    world.render(t);
    // If this Mac cannot keep up, draw fewer pixels instead of dropping frames.
    if (last && t - last < 200) { slow += t - last; if (++n === 45) { if (slow / n > 21 && dpr > .85) { dpr = Math.max(.85, dpr - .3); world.setDpr(dpr); } n = slow = 0; } }
    last = t;
  };
  const wake = () => { if (!raf && visible && !document.hidden) { last = 0; raf = requestAnimationFrame(frame); } };
  new IntersectionObserver(([e]) => { visible = e.isIntersecting; wake(); }).observe(stage);
  document.addEventListener('visibilitychange', wake);
  world.p = p; world.render(performance.now());
  root.classList.add('lit');
  wake();
  root.dataset.tour = 'ready';
  window.__tour = { world, at: () => p, set: v => { p = v; }, toY: v => toY(v) + el.offsetTop };

  // Build the next worlds while nothing is happening.
  const idle = window.requestIdleCallback ?? (f => setTimeout(f, 200));
  (async () => { for (let i = 0; i < 7; i++) { await new Promise(r => idle(r, { timeout: 1500 })); await world.warm(i); } root.dataset.tour = 'warm'; })();

  const at = e => { const r = canvas.getBoundingClientRect(); world.pointer(((e.clientX - r.left) / r.width) * 2 - 1, ((e.clientY - r.top) / r.height) * 2 - 1); };
  stage.addEventListener('pointermove', e => { if (e.pointerType === 'touch') return; inside = e.target === canvas; at(e); if (held) world.move(); if (!inside && !held) label(null); }, { passive: true });
  stage.addEventListener('pointerleave', () => { inside = false; if (!held) label(null); });
  canvas.addEventListener('pointerdown', e => { at(e); if (e.pointerType === 'touch') { press = [e.clientX, e.clientY]; return; } over = world.probe(); held = world.down(); if (held) { canvas.setPointerCapture(e.pointerId); label(over?.kind === 'thread' ? { kind: 'held' } : over); } });
  const drop = e => { if (press && e.type === 'pointerup' && Math.hypot(e.clientX - press[0], e.clientY - press[1]) < 10) { over = world.probe(); label(over); if (world.down()) setTimeout(() => world.up(), 120); setTimeout(() => label(null), 1800); } press = null; if (held) { held = false; world.up(); } };
  canvas.addEventListener('pointerup', drop); canvas.addEventListener('pointercancel', drop);
  addEventListener('tug', () => world.world(world.at).down?.({ ray: { origin: { x: 0, y: 0, z: 1 }, direction: { x: 0, y: 0, z: -1 } } }, null) && world.up());
}
