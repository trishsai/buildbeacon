// Copy buttons, and the bead that marks where you are.
for (const b of document.querySelectorAll('.run')) {
  const say = b.querySelector('span');
  let timer;
  b.addEventListener('click', async () => {
    try { await navigator.clipboard.writeText(b.querySelector('code').textContent); say.textContent = 'Copied'; b.classList.add('copied'); } catch { say.textContent = 'Select it'; getSelection().selectAllChildren(b.querySelector('code')); }
    clearTimeout(timer);
    timer = setTimeout(() => { say.textContent = 'Copy'; b.classList.remove('copied'); }, 1600);
  });
}
const list = document.querySelector('.toc ol'), links = [...list.querySelectorAll('a')], parts = links.map(a => document.querySelector(a.hash));
let at = -1, queued = false;
function mark() {
  queued = false;
  let i = parts.findLastIndex(p => p.getBoundingClientRect().top < innerHeight * .34);
  if (i < 0) i = 0;
  if (scrollY + innerHeight > document.documentElement.scrollHeight - 4) i = parts.length - 1;
  if (i === at) return;
  links[at]?.removeAttribute('aria-current');
  links[at = i].setAttribute('aria-current', 'location');
  list.style.setProperty('--bead', `${links[i].offsetTop + links[i].offsetHeight / 2 - 12}px`);
}
addEventListener('scroll', () => { if (!queued) { queued = true; requestAnimationFrame(mark); } }, { passive: true });
addEventListener('resize', () => { at = -1; mark(); });
mark();
