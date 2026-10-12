// Six small working models of real features, hanging from a thread.
const $ = (r, s) => r.querySelector(s), time = s => (s < 60 ? `${s}s` : `${Math.floor(s / 60)}m ${String(s % 60).padStart(2, '0')}s`), calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
const use = id => `<svg aria-hidden="true"><use href="#g-${id}"/></svg>`;

export function tags(el) {
  usual(el); flaky(el); quiet(el); hold(el); signal(el); find(el);
  strings(el); new ResizeObserver(() => strings(el)).observe(el);
  if (!calm) swing(el);
}

/** The cords are pictures; this is the curve they were drawn along, so each string can end on its cord. */
const SAG = [x => .035 * Math.sin(x * 5.2 + .4) + .012 * Math.sin(x * 11), x => .034 * Math.sin(x * 4.6 + 3.3) + .011 * Math.sin(x * 9 + 1)];
function strings(el) {
  el.querySelectorAll('.line').forEach((line, i) => {
    const w = innerWidth, left = line.getBoundingClientRect().left, wide = w > 960;
    line.querySelectorAll('.tag').forEach((t, k) => { const x = (left + t.offsetLeft + t.offsetWidth / 2) / w, y = w * (420 / 2880 / 2 + SAG[i](x)); t.style.setProperty('--string', `${Math.max(0, wide || (k === 0 && i === 0) ? t.offsetTop - y : 46)}px`); });
  });
}

/** Scrolling and passing pointers set the tags swinging. The loop stops when they are still. */
function swing(el) {
  const T = [...el.querySelectorAll('.tag')].map((e, i) => ({ e, a: 0, v: 0, k: 34 + i * 5 })); let y = scrollY, raf = 0, last = 0, live = false;
  const step = t => {
    const dt = Math.min(.032, (t - last) / 1000 || .016); last = t; let busy = false;
    for (const s of T) { const held = s.e.matches(':focus-within') || s.quiet; s.v += (-s.k * s.a - (held ? 14 : 2.6) * s.v) * dt; s.a += s.v * dt; if (Math.abs(s.a) + Math.abs(s.v) > .02) { busy = true; s.e.style.setProperty('--swing', `${s.a.toFixed(3)}deg`); } }
    raf = busy && live ? requestAnimationFrame(step) : 0;
  };
  const go = () => { if (!raf && live) { last = 0; raf = requestAnimationFrame(step); } };
  new IntersectionObserver(([e]) => { live = e.isIntersecting; }).observe(el);
  addEventListener('scroll', () => { const d = scrollY - y; y = scrollY; if (!live || innerWidth < 961) return; T.forEach((s, i) => { s.v += Math.max(-5, Math.min(5, d * .05)) * (i % 2 ? 1 : -1); }); go(); }, { passive: true });
  for (const s of T) { s.e.addEventListener('pointerenter', e => { if (e.pointerType !== 'mouse') return; s.v += Math.max(-9, Math.min(9, e.movementX * .7)); s.quiet = true; go(); }); s.e.addEventListener('pointerleave', () => { s.quiet = false; }); }
  addEventListener('tug', () => { T.forEach((s, i) => { s.v += i % 2 ? 26 : -26; }); go(); });
}

function usual(el) {
  const past = [58, 66, 61, 72, 63, 65, 59, 70, 64], g = $(el, '#ubars'), out = $(el, '#uout'), r = $(el, '#urange'), H = s => s / 120 * 90;
  g.innerHTML = past.map((s, i) => `<rect x="${i * 28}" y="${96 - H(s)}" width="18" height="${H(s)}" rx="6"/>`).join('') + '<rect class="me" x="252" width="18" rx="6"/>';
  $(el, '#uline').setAttribute('y1', 96 - H(65)); $(el, '#uline').setAttribute('y2', 96 - H(65));
  const me = $(g, '.me'), set = () => { const s = +r.value; me.style.height = `${H(s)}px`; me.style.y = `${96 - H(s)}px`; me.classList.toggle('long', s > 78); out.textContent = s > 78 ? `${time(s)}, longer than usual` : `${time(s)}, usually 1m 05s`; };
  r.addEventListener('input', set); set();
}
function flaky(el) {
  const d = $(el, '#fdots'), say = $(el, '#fsay'), b = $(el, '#frun'), script = 'fpfppffp'; let runs = '';
  const add = c => { runs += c; d.insertAdjacentHTML('beforeend', `<i class="${c}">${use(c === 'f' ? 'failed' : 'succeeded')}</i>`); };
  add('f');
  b.addEventListener('click', () => { if (runs.length >= 8) { runs = ''; d.replaceChildren(); } add(script[runs.length]); const f = runs.includes('f'), p = runs.includes('p'); say.textContent = f && p ? 'Flaky. The same code has passed and failed.' : f ? 'Failed. Run it again and see.' : 'Passed.'; b.textContent = runs.length >= 8 ? 'Start over' : 'Run it again'; });
}
function quiet(el) {
  const q = $(el, '#quiet'), r = $(el, '#qrange'), out = $(el, '#qout');
  const set = () => { const v = +r.value, h = Math.floor(v / 2), night = v >= 44 || v < 16, day = Math.sin(Math.max(0, Math.min(1, (v - 12) / 28)) * Math.PI); q.style.setProperty('--x', v / 47); q.style.setProperty('--y', night ? .72 : .15 + day * .85); q.style.setProperty('--night', v >= 42 || v < 12 ? 1 : v >= 38 ? (v - 38) / 4 : v < 16 ? (16 - v) / 4 : 0); out.textContent = `${String(h).padStart(2, '0')}:${v % 2 ? '30' : '00'}, ${night ? 'held until 08:00' : 'tugs come through'}`; };
  r.addEventListener('input', set); set();
}
function hold(el) {
  const b = $(el, '#hold'), label = $(b, 'span'), say = $(el, '#hsay'); let x = 0, on = false, raf = 0, last = 0, done = false;
  const step = t => { const dt = Math.min(.05, (t - last) / 1000 || .016); last = t; x = Math.max(0, Math.min(1, x + (on ? dt / .9 : -dt * 4.5))); b.style.setProperty('--fill', x); if (x >= 1 && !done) { done = true; on = false; b.classList.remove('down'); label.textContent = 'Allowed'; say.textContent = 'Claude Code is carrying on.'; setTimeout(() => { done = false; label.textContent = 'Hold to allow'; say.textContent = 'ledger, Claude Code'; go(); }, 2400); return void (raf = 0); } raf = on || x > 0 ? requestAnimationFrame(step) : 0; };
  const go = () => { if (!raf) { last = 0; raf = requestAnimationFrame(step); } };
  const down = () => { if (done) return; on = true; b.classList.add('down'); go(); }, up = () => { if (on && x < .98) say.textContent = 'Let go too soon. Nothing happened.'; on = false; b.classList.remove('down'); if (!done) go(); };
  b.addEventListener('pointerdown', e => { b.setPointerCapture(e.pointerId); down(); }); for (const n of ['pointerup', 'pointercancel', 'blur']) b.addEventListener(n, up);
  b.addEventListener('keydown', e => { if ((e.key === ' ' || e.key === 'Enter') && !e.repeat) { e.preventDefault(); down(); } }); b.addEventListener('keyup', up); b.addEventListener('contextmenu', e => e.preventDefault());
}
function signal(el) {
  const line = $(el, '#sline'), mini = $(el, '#smini'), G = { done: 'succeeded', needs: 'needsInput', fail: 'failed' };
  el.querySelectorAll('[data-sig]').forEach(b => b.addEventListener('click', () => { const [k, tool, msg] = b.dataset.sig.split('|'); line.textContent = `tug signal ${k} --tool "${tool}"${k === 'done' ? '' : ` "${msg}"`}`; mini.className = `mini ${k}`; mini.innerHTML = `${use(G[k])}<span></span>`; mini.lastChild.textContent = msg; void mini.offsetWidth; mini.classList.add('go'); }));
}
function find(el) {
  const L = ['> node --test', '✓ multiplies price by quantity', '✓ adds every line', '✗ rounds tax to the nearest cent', '  2163 !== 2164', '  at test/invoice.test.js:16', '✓ formats the invoice date', 'pass 3  fail 1'], i = $(el, '#find'), o = $(el, '#flog');
  const set = () => { const q = i.value.trim().toLowerCase(), hit = L.filter(l => l.toLowerCase().includes(q)); o.replaceChildren(...(hit.length ? hit : ['No line has that.']).slice(0, 5).map(l => { const li = document.createElement('li'), k = q ? l.toLowerCase().indexOf(q) : -1; if (k < 0) li.textContent = l; else li.append(l.slice(0, k), Object.assign(document.createElement('mark'), { textContent: l.slice(k, k + q.length) }), l.slice(k + q.length)); return li; })); };
  i.addEventListener('input', set); set();
}
