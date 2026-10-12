// A simulation of the notch, using the app's wording. Nothing here runs a command.
const RUN = {
  test: { title: 'atlas-api', name: 'npm test', lines: [['p', 'tug npm test'], ['', ''], ['d', '> node --test'], ['', ''], ['ok', '✓ multiplies price by quantity'], ['ok', '✓ adds every line'], ['bad', '✗ rounds tax to the nearest cent'], ['bad', '  2163 !== 2164'], ['d', '  at test/invoice.test.js:16'], ['', ''], ['d', 'pass 2  fail 1']], pace: 260, scale: 1,
    end: { state: 'failed', a: 'atlas-api failed', b: 'rounds tax to the nearest cent' } },
  build: { title: 'storefront', name: 'npm run build', lines: [['p', 'tug npm run build'], ['', ''], ['d', 'compiling 214 modules'], ['d', 'compiling 480 modules'], ['d', 'writing pages'], ['ok', '✓ built 38 pages'], ['', ''], ['d', 'dist/ 1.2 MB']], pace: 420, scale: 18,
    end: { state: 'succeeded', a: 'storefront finished', b: 'npm run build: 1m 3s, usually 1m 5s' } },
  claude: { title: 'ledger', name: 'claude', lines: [['p', 'claude'], ['', ''], ['', 'Add the December total to the ledger.'], ['', ''], ['d', 'Reading totals.csv'], ['', 'The row is ready. It changes one file.'], ['', ''], ['ok', 'Waiting for your OK']], pace: 380, scale: 6,
    end: { state: 'needsInput', a: 'ledger needs you', b: 'Claude Code is waiting for an answer' } },
};
const clock = s => (s < 60 ? `${s}s` : `${Math.floor(s / 60)}m ${s % 60}s`);
const icon = state => `<span class="badge ${state}"><svg aria-hidden="true"><use href="#g-${state}"/></svg></span>`;

export function playground(mac) {
  const $ = q => mac.querySelector(q), isle = $('#isle'), inner = $('#islein'), out = $('#tout'), title = $('#ttitle'), peek = $('#peek'), thread = $('.lip path'), jobs = [...mac.querySelectorAll('[data-job]')];
  const still = matchMedia('(prefers-reduced-motion: reduce)').matches, NOTCH = 168, CAM = 32;
  let turn = 0, started = false, mode = 'rest', now = null, amp = 0, raf = 0, shut = 0;
  const wait = ms => new Promise(r => setTimeout(r, ms));

  // The thread along the bottom of the notch. It moves when the command prints, and only then.
  const draw = t => { let d = ''; for (let x = 3; x <= 109; x += 4) { const k = Math.sin((x - 3) / 106 * Math.PI); d += `${d ? 'L' : 'M'}${x} ${(5 + Math.sin(x * .17 + t * .021) * 3.6 * k * amp).toFixed(2)}`; } thread.setAttribute('d', d); amp *= .93; raf = amp > .02 ? requestAnimationFrame(draw) : 0; };
  const pluck = (a = 1) => { if (still) return; amp = Math.min(1.2, amp + a); if (!raf) raf = requestAnimationFrame(draw); };
  draw(0);

  const line = (kind, text) => { const e = document.createElement('span'); if (kind === 'p') { e.innerHTML = '<span class="p">❯</span> '; e.append(text); } else { e.className = kind; e.textContent = text; } out.append(e, '\n'); out.scrollTop = 1e6; if (mode === 'busy' && text) pluck(.8); return e; };
  const size = (w, h, r, f) => { for (const [k, v] of Object.entries({ w, h, r, f })) isle.style.setProperty('--' + k, v + 'px'); };
  /** Grow to fit what there is to say. The card always hangs below the camera. */
  const show = html => { const d = document.createElement('div'); d.innerHTML = html; inner.replaceChildren(d); fit(d); mode = 'card'; isle.classList.remove('busy'); return d; };
  const fit = d => size(Math.max(NOTCH, Math.min(d.offsetWidth, mac.clientWidth - 24)), d.offsetHeight, 26, 13);
  const rest = () => { mode = 'rest'; inner.replaceChildren(); isle.classList.remove('busy'); size(NOTCH, CAM, 10, 6); peek.setAttribute('aria-expanded', false); };
  const busy = () => { mode = 'busy'; inner.replaceChildren(); isle.classList.add('busy'); size(NOTCH, CAM + 13, 12, 6); peek.setAttribute('aria-expanded', false); };
  const jolt = () => { if (!still) isle.animate([{ transform: 'scaleY(1)' }, { transform: 'scaleY(1.09)' }, { transform: 'scaleY(.985)' }, { transform: 'none' }], { duration: 440, easing: 'cubic-bezier(.23,1,.32,1)' }); };

  // Point at the notch, or press it, to see what is going on in there.
  const look = () => {
    if (mode === 'card' || mode === 'look') return;
    const d = show(now ? `<div class="row">${icon('running')}<span><b>${now.title}</b><small><i id="t">${clock(now.s)}</i>, ${now.name}</small></span></div>` : `<div class="row">${icon('succeeded')}<span><b>Nothing is running</b><small>Pick a job below</small></span></div>`);
    d.classList.add('look'); mode = 'look'; peek.setAttribute('aria-expanded', true);
  };
  const leave = () => { if (mode === 'look') now ? busy() : rest(); };
  isle.addEventListener('pointerenter', e => { if (e.pointerType !== 'touch') { clearTimeout(shut); look(); } });
  isle.addEventListener('pointerleave', e => { if (e.pointerType !== 'touch') shut = setTimeout(leave, 160); });
  peek.addEventListener('click', e => { if (mode === 'look' && e.detail === 0 || mode === 'look' && matchMedia('(hover: none)').matches) leave(); else look(); });
  peek.addEventListener('keydown', e => { if (e.key === 'Escape') leave(); });

  const after = {
    test(card) {
      card.insertAdjacentHTML('beforeend', '<div class="acts"><button class="main">What changed?</button><button>Mark seen</button></div>');
      const [a, b] = card.querySelectorAll('button');
      b.onclick = rest;
      a.onclick = () => { const c = show(`<div class="row">${icon('failed')}<span><b>3 commits since it last passed</b><small>It passed at 11:40, on 3e5636a</small></span></div><ul><li><code>c93c858</code>Round tax per line, not per invoice</li><li><code>c22a4fa</code>Move prices to cents</li><li><code>5bf6d13</code>Bump node to 24</li></ul><div class="acts"><button class="main">Mark seen</button></div>`); c.querySelector('button').onclick = rest; c.querySelector('button').focus({ preventScroll: true }); };
    },
    build(card) { const me = turn; setTimeout(() => { if (me === turn && card.isConnected) rest(); }, 5200); },
    claude(card) {
      card.insertAdjacentHTML('beforeend', '<p class="ask">Edit: totals.csv</p><div class="acts"><button class="main">Allow once</button><button>Deny</button></div>');
      const [a, b] = card.querySelectorAll('button');
      a.onclick = async () => { const me = turn; line('ok', '✓ Allowed'); busy(); now = { title: 'ledger', name: 'claude', s: 9 }; pluck(); await wait(1300); if (me !== turn) return; line('', 'Added 498,300 for December.'); now = null; jolt(); show(`<div class="row">${icon('yourTurn')}<span><b>Your turn in ledger</b><small>Claude Code finished its turn</small></span></div>`); await wait(4600); if (me === turn) rest(); };
      b.onclick = () => { line('bad', '✗ Denied. Nothing was changed.'); rest(); };
    },
  };
  async function play(id) {
    const job = RUN[id], me = ++turn;
    started = true;
    jobs.forEach(j => j.setAttribute('aria-pressed', j.dataset.job === id));
    now = null; out.replaceChildren(); title.textContent = job.title; rest();
    const [first, ...others] = job.lines, l = line('p', '');
    for (const ch of first[1]) { l.append(ch); await wait(22); if (me !== turn) return; }
    await wait(240); if (me !== turn) return;
    if (job.scale > 1) mac.classList.add('busy');
    let ticks = 0;
    for (const [k, text] of others) {
      line(k, text);
      now = { title: job.title, name: job.name, s: Math.round(++ticks * job.pace / 1000 * job.scale * 1.2) };
      if (ticks === 1 && mode !== 'look') { busy(); pluck(); }
      const t = inner.querySelector('#t'); if (t) t.textContent = clock(now.s);
      await wait(text ? job.pace : 90); if (me !== turn) return;
    }
    mac.classList.remove('busy');
    const e = job.end; now = null;
    jolt();
    const card = show(`<div class="row">${icon(e.state)}<span><b>${e.a}</b><small>${e.b}</small></span></div>`);
    after[id](card);
    fit(card); // again, now the buttons are in
  }
  jobs.forEach(j => j.addEventListener('click', () => play(j.dataset.job)));
  line('d', 'Pick a job below.');
  new IntersectionObserver(([e], o) => { if (e.isIntersecting) { o.disconnect(); if (!started) play('test'); } }, { threshold: .55 }).observe(mac);
}
