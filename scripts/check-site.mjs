// Fails if a built page points at a file, image, font or section that does not exist.
// No dependencies. Build the site first, then: node scripts/check-site.mjs [folder]
import { readFileSync, existsSync, readdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const site = resolve(process.argv[2] ?? join(dirname(fileURLToPath(import.meta.url)), '..', 'site', 'dist'));
if (!existsSync(join(site, 'index.html'))) { console.error(`nothing built in ${site}`); process.exit(1); }
const files = readdirSync(site).filter((f) => !f.startsWith('.') && f !== 'lab.html');
const html = Object.fromEntries(files.filter((f) => f.endsWith('.html')).map((f) => [f, readFileSync(join(site, f), 'utf8')]));
const has = (page, id) => new RegExp(`\\sid="${id}"`).test(html[page] ?? '');
const problems = [];
let checked = 0;

function check(from, reference) {
  if (/^(https?:|mailto:|data:|sleevetug:|#$)/.test(reference)) return;
  const [path, hash] = reference.split('#');
  const target = path === '' ? from : path === '/' ? 'index.html' : path.replace(/^\//, '');
  checked++;
  if (!existsSync(join(site, target))) problems.push(`${from}: missing ${reference}`);
  else if (hash && target.endsWith('.html') && !has(target, hash)) problems.push(`${from}: no section ${reference}`);
}
for (const [page, text] of Object.entries(html)) for (const m of text.matchAll(/\s(?:href|src|poster)="([^"]+)"/g)) check(page, m[1]);
for (const f of files.filter((f) => f.endsWith('.css'))) for (const m of readFileSync(join(site, f), 'utf8').matchAll(/url\(["']?([^"')]+)["']?\)/g)) check(f, m[1]);
for (const f of files.filter((f) => f.endsWith('.js'))) for (const m of readFileSync(join(site, f), 'utf8').matchAll(/["'`](\/(?:img|fonts)\/[\w./-]+\.\w+)["'`]/g)) check(f, m[1]);

if (problems.length) { console.error(problems.join('\n')); process.exit(1); }
console.log(`site ok: ${checked} local references resolve`);
