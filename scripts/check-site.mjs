// Fails if a page in site/ points at a local file, image, script or section that does not exist.
// No dependencies. Run: node scripts/check-site.mjs
import { readFileSync, existsSync, readdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const site = resolve(dirname(fileURLToPath(import.meta.url)), '..', 'site');
const pages = readdirSync(site).filter((f) => f.endsWith('.html'));
const ids = (html) => new Set([...html.matchAll(/\sid="([^"]+)"/g)].map((m) => m[1]));
const htmls = Object.fromEntries(pages.map((p) => [p, readFileSync(join(site, p), 'utf8')]));
const problems = [];
let checked = 0;

for (const [page, html] of Object.entries(htmls)) {
  for (const m of html.matchAll(/\s(?:href|src|poster)="([^"]+)"/g)) {
    const ref = m[1];
    if (/^(https?:|mailto:|data:|#$)/.test(ref)) continue;
    const [path, hash] = ref.split('#');
    const target = path === '' ? page : path;
    checked++;
    if (!existsSync(join(site, target))) { problems.push(`${page}: missing file ${ref}`); continue; }
    if (hash && target.endsWith('.html') && !ids(htmls[target] ?? readFileSync(join(site, target), 'utf8')).has(hash)) problems.push(`${page}: missing section ${ref}`);
  }
  for (const m of html.matchAll(/url\(([^)]+)\)/g)) { checked++; }
}
const css = readFileSync(join(site, 'style.css'), 'utf8');
for (const m of css.matchAll(/url\(([^)]+)\)/g)) {
  const ref = m[1].replace(/["']/g, '');
  if (/^(data:|https?:)/.test(ref)) continue;
  checked++;
  if (!existsSync(join(site, ref))) problems.push(`style.css: missing file ${ref}`);
}
if (problems.length) { console.error(problems.join('\n')); process.exit(1); }
console.log(`site ok: ${checked} local references resolve`);
