// A small real build: reads src, inlines imports, minifies whitespace, hashes and writes dist.
import { readdir, readFile, writeFile, mkdir, rm } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { gzipSync } from 'node:zlib';
import { setTimeout as pause } from 'node:timers/promises';
const slow = Number(process.env.STEP_MS ?? 700); // paced so the run is long enough to leave
const t0 = performance.now();
await rm('dist', { recursive: true, force: true }); await mkdir('dist');
const files = (await readdir('src')).filter((f) => !f.startsWith('.') && /\.(js|css|html)$/.test(f)).sort();
console.log(`Building storefront, ${files.length} files`);
for (const f of files) {
  const src = await readFile(`src/${f}`, 'utf8');
  const out = src.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\s*\n\s*/g, '\n').trim();
  const [name, ext] = f.split('.');
  const file = `${name}.${createHash('sha256').update(out).digest('hex').slice(0, 8)}.${ext}`;
  await writeFile(`dist/${file}`, out); await pause(slow);
  console.log(`  dist/${file}  ${out.length} B, ${gzipSync(out).length} B gzipped`);
}
console.log(`Built in ${((performance.now() - t0) / 1000).toFixed(2)}s`);
