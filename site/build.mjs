// Bundles src/ and copies public/ into dist/. `--serve` watches and serves on :4180.
// SITE_MODULES can point at a node_modules folder elsewhere (exFAT drives cannot hold npm's symlinks).
// SITE_OUT builds somewhere other than dist/, so a release build can run beside `--serve`.
import { cp, rm, mkdir, readFile, writeFile, readdir } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { existsSync, watch } from 'node:fs';
import { homedir } from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const modules = [process.env.SITE_MODULES, path.join(here, 'node_modules'), path.join(homedir(), 'Library/Caches/SleevetugBuild/site/node_modules')].find(d => d && existsSync(path.join(d, 'esbuild')));
if (!modules) { console.error('Run `npm install` in site/ first.'); process.exit(1); }
const esbuild = await import(pathToFileURL(createRequire(path.join(modules, 'x.js')).resolve('esbuild')));
const repo = process.env.SITE_REPO ?? 'trishsai/sleevetug'; // where the download and source links go
const serve = process.argv.includes('--serve'), out = process.env.SITE_OUT ?? path.join(here, 'dist');

async function pages(fresh = true) {
  if (fresh) await rm(out, { recursive: true, force: true });
  await mkdir(out, { recursive: true });
  const keep = p => !path.basename(p).startsWith('._') && path.basename(p) !== '.DS_Store';
  await cp(path.join(here, 'public'), out, { recursive: true, filter: keep });
  for (const f of await readdir(path.join(here, 'src'))) if (f.endsWith('.html') && keep(f) && (serve || f !== 'lab.html')) await writeFile(path.join(out, f), (await readFile(path.join(here, 'src', f), 'utf8')).replaceAll('github.com/trishsai/sleevetug', `github.com/${repo}`));
}
const options = {
  entryPoints: [['main.js', 'main'], ['world/index.js', 'world'], ['style.css', 'style'], ['docs.js', 'docs'], ['docs.css', 'docs'], ...(serve ? [['world/lab.js', 'lab'], ['world/art.js', 'art']] : [])].map(([f, out]) => ({ in: path.join(here, 'src', f), out })),
  bundle: true, format: 'esm', splitting: true, outdir: out, minify: !serve, sourcemap: serve, target: 'es2022', nodePaths: [modules],
  external: ['/fonts/*', '/img/*', './world.js'], legalComments: 'none', logLevel: 'info', loader: { '.svg': 'text' },
};
await pages();
if (!serve) await esbuild.build(options);
else {
  const ctx = await esbuild.context(options); await ctx.watch(); for (const d of ['src', 'public']) watch(path.join(here, d), { recursive: d === 'public' }, (_, f) => { if (d === 'public' || f?.endsWith('.html')) pages(false).catch(() => {}); });
  const s = await ctx.serve({ servedir: out, port: 4180, host: '127.0.0.1' }); console.log(`http://127.0.0.1:${s.port}`);
}
