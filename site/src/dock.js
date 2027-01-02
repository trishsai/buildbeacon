// Icons swell under the pointer, the way a dock should.
const ITEMS = [
  ['t3', 'T3 Code', 'It runs Claude Code and Codex underneath. Threads that load your own settings report through the same hooks.'],
  ['claude', 'Claude Code', 'Reports through its own hooks: working, asking, your turn, done.'],
  ['codex', 'Codex', 'Reports through its own hooks, once you trust them in Codex.'],
  ['grok', 'Grok', 'No hooks here yet, but anything you start in a terminal can go behind tug. You’ll know when it stops and what it printed.'],
  ['muse', 'Muse', 'Not a terminal app? One line, “tug signal”, lets any script or shortcut report in.'],
  null,
  ['swaypad', 'Swaypad', 'A sibling app. Hold a key and the trackpad becomes controls.', 'https://swaypad.vercel.app'],
  ['clearstage', 'Clearstage', 'A sibling app. Tidies your Mac before you share your screen.', 'https://clearstage-mac.vercel.app'],
  ['metricroot', 'Metricroot', 'A sibling app. Finds the rows behind a changed number.', 'https://metricroot.vercel.app'],
  ['yare', 'Yare', 'A sibling. Tells you whether cash or points costs less.', 'https://yare-points.vercel.app'],
  ['curlew', 'Curlew', 'A sibling. Ask a question by hand, without saying a word.', 'https://curlew-gray.vercel.app'],
  ['kineframe', 'Kineframe', 'A sibling. Thirty exercises you can turn round in 3D.', 'https://kineframe.vercel.app'],
  ['lamphouse', 'Lamphouse', 'A sibling. How to build your own movie server.', 'https://lamphouse-dun.vercel.app'],
];
export function dock(el, how) {
  const B = ITEMS.map((it, i) => { if (!it) return el.append(document.createElement('hr')); const b = document.createElement('button'); b.type = 'button'; b.setAttribute('aria-label', it[1]); b.setAttribute('aria-pressed', it[0] === 'claude'); b.innerHTML = `<img src="/img/w/i-${it[0]}.webp" width="256" height="256" alt="" loading="lazy">`; el.append(b); b.addEventListener('click', () => pick(i)); b.addEventListener('focus', () => pick(i)); return b; });
  function pick(i) { const [, name, text, url] = ITEMS[i]; B.forEach((b, k) => b?.setAttribute('aria-pressed', k === i)); const s = document.createElement('span'); s.textContent = text; if (url) { const a = Object.assign(document.createElement('a'), { href: url, textContent: ' Have a look.' }); s.append(a); } how.replaceChildren(Object.assign(document.createElement('b'), { textContent: name }), s); }
  if (!matchMedia('(hover: hover) and (pointer: fine) and (prefers-reduced-motion: no-preference)').matches) return;
  const S = B.map(() => ({ x: 1, v: 0, to: 1 })); let raf = 0, last = 0, mid = [];
  const step = t => { const dt = Math.min(.032, (t - last) / 1000 || .016); last = t; let busy = false; S.forEach((s, i) => { if (!B[i]) return; s.v += ((s.to - s.x) * 420 - s.v * 30) * dt; s.x += s.v * dt; if (Math.abs(s.to - s.x) + Math.abs(s.v) > .002) busy = true; B[i].style.setProperty('--s', s.x.toFixed(4)); B[i].style.setProperty('--ty', `${(-(s.x - 1) * 12).toFixed(2)}px`); }); raf = busy ? requestAnimationFrame(step) : 0; };
  const go = () => { if (!raf) { last = 0; raf = requestAnimationFrame(step); } };
  el.addEventListener('pointerenter', () => { mid = B.map(b => { if (!b) return 0; const r = b.getBoundingClientRect(); return r.left + r.width / 2; }); });
  el.addEventListener('pointermove', e => { S.forEach((s, i) => { const d = Math.abs(e.clientX - mid[i]) / 96; s.to = 1 + .34 * Math.max(0, 1 - d) ** 1.4; }); go(); });
  el.addEventListener('pointerleave', () => { S.forEach(s => { s.to = 1; }); go(); });
}
