// Click-through of real captures. Hot areas are percentages of the capture; see data below.
import { SCREENS, COMPARE, BUILD } from './data.js';
const device = document.querySelector('#device'), picks = [...document.querySelectorAll('#picks button')];
let now = 'list';
function go(id, focus) {
  if (!SCREENS[id]) return; now = id;
  let img = device.querySelector(`img[data-id="${id}"]`);
  if (!img) { img = new Image(); img.dataset.id = id; img.src = SCREENS[id].src; img.alt = SCREENS[id].alt; img.decoding = 'async'; device.prepend(img); }
  const show = () => { if (now !== id) return; device.querySelectorAll('img').forEach((i) => { i.classList.toggle('on', i === img); i.toggleAttribute('aria-hidden', i !== img); }); };
  img.complete ? requestAnimationFrame(show) : (img.onload = show);
  device.querySelectorAll('.hot').forEach((h) => h.remove());
  for (const [x, y, w, h, to, label] of SCREENS[id].hot) {
    const b = document.createElement('button'); b.className = 'hot'; b.type = 'button'; b.setAttribute('aria-label', label); b.title = label;
    b.style.cssText = `left:${x}%;top:${y}%;width:${w}%;height:${h}%`; b.onclick = () => go(to, true); device.append(b);
  }
  if (focus) device.querySelector('.hot')?.focus({ preventScroll: true });
  picks.forEach((p) => p.setAttribute('aria-pressed', p.dataset.go === id));
}
picks.forEach((p) => (p.onclick = () => {
  go(p.dataset.go);
  const r = device.getBoundingClientRect(); // stacked on phones: bring the capture to the reader
  if (r.top > innerHeight * 0.55 || r.bottom < innerHeight * 0.45) device.scrollIntoView({ block: 'center', behavior: matchMedia('(prefers-reduced-motion:reduce)').matches ? 'auto' : 'smooth' });
}));
new IntersectionObserver((e, o) => { if (e[0].isIntersecting) { o.disconnect(); go('list'); setTimeout(() => Object.values(SCREENS).forEach((s) => (new Image().src = s.src)), 600); } }, { rootMargin: '600px' }).observe(device);

document.querySelectorAll('[data-copy]').forEach((b) => (b.onclick = async () => { try { await navigator.clipboard.writeText(b.dataset.copy); b.textContent = 'Copied'; } catch { b.textContent = 'Press ⌘C'; getSelection().selectAllChildren(b.previousElementSibling); } setTimeout(() => (b.textContent = 'Copy'), 1600); }));
document.querySelector('#cmp tbody').innerHTML = COMPARE.rows.map(([h, a, b, c]) => `<tr><th scope="row">${h}</th><td data-c="Terminal notifications">${a}</td><td data-c="Agent session monitors">${b}</td><td data-c="BuildBeacon" class="us">${c}</td></tr>`).join('');
document.querySelector('#cmpnote').textContent = COMPARE.note;
document.querySelector('#size').textContent = BUILD.size; document.querySelector('#sum').textContent = BUILD.sha; document.querySelector('#filmcap').textContent = BUILD.film;
