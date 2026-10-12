// The page. The 3D world is a separate file, fetched after the words are on screen.
import { tour } from './tour.js';
import { playground } from './playground.js';
import { tags } from './tags.js';
import { dock } from './dock.js';

const root = document.documentElement, $ = s => document.querySelector(s);
if (root.classList.contains('live')) tour($('#journey')).catch(e => { console.warn('Showing pictures instead of the 3D tour.', e); root.classList.remove('live', 'lit'); });
playground($('.mac'));
tags($('.tags'));
dock($('#dock'), $('#how'));

// The background drifts from one tint to the next as sections pass.
const seen = new IntersectionObserver(es => { for (const e of es) if (e.isIntersecting) document.body.style.setProperty('--bg', e.target.dataset.bg); }, { rootMargin: '-45% 0px -45% 0px' });
document.querySelectorAll('[data-bg]').forEach(s => seen.observe(s));

// Below the tour the header gets out of the way, and comes back when you scroll up.
let y0 = scrollY;
addEventListener('scroll', () => {
  const y = scrollY, after = $('.after').getBoundingClientRect().top < 40;
  root.classList.toggle('past', after);
  if (Math.abs(y - y0) > 6) { root.classList.toggle('upward', y < y0); y0 = y; }
}, { passive: true });

// Type "tug" and the whole page gets tugged.
let typed = '';
addEventListener('keydown', e => {
  if (e.target.closest?.('input, textarea, pre') || e.metaKey || e.ctrlKey || e.altKey) return;
  typed = (typed + e.key.toLowerCase()).slice(-3);
  if (typed !== 'tug') return;
  typed = '';
  dispatchEvent(new Event('tug'));
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  document.querySelector('main').animate([{ transform: 'none' }, { transform: 'translateX(-26px) rotate(-.35deg)', offset: .16, easing: 'cubic-bezier(.34,1.56,.64,1)' }, { transform: 'translateX(11px) rotate(.16deg)', offset: .46 }, { transform: 'translateX(-4px)', offset: .72 }, { transform: 'none' }], { duration: 760, easing: 'cubic-bezier(.23,1,.32,1)' });
});
