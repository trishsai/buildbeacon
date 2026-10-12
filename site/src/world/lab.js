import { createJourney } from './index.js';
const q = new URLSearchParams(location.search), c = document.querySelector('canvas'); await document.fonts.load('600 60px "Sleeve Sans"');
const j = createJourney(c, { dpr: +(q.get('dpr') ?? 1), still: q.has('still') }); j.resize(innerWidth, innerHeight); j.p = +(q.get('p') ?? 0); window.j = j;
if (q.has('ready')) j.world(0).intro = 1;
// settle: run from the start of the chapter so springs land where a reader would see them
window.go = p => { const i = Math.floor(p); let ms = window.ms ?? 1000; for (let k = 0; k <= 60; k++) { j.p = i + (p - i) * Math.min(1, k / 40); ms += 32; j.render(ms); } window.ms = ms; };
if (q.has('hold')) { await new Promise(r => setTimeout(r, 900)); window.go(j.p); } else requestAnimationFrame(function f(t) { j.render(t); requestAnimationFrame(f); });
window.ready = 1;
