#!/usr/bin/env node
// Copies this kit into the projects that use it. Each keeps its own copy, so one can move to a new version before another.
//   node sync.mjs ../arcade ../mall
import fs from 'node:fs'; import path from 'node:path';
const here = import.meta.dirname, version = fs.readFileSync(path.join(here, 'VERSION'), 'utf8').trim();
for (const f of ['web/kit.js', 'web/game.js']) if (!fs.readFileSync(path.join(here, f), 'utf8').includes(`'${version}'`)) { console.error(`${f} doesn't say version ${version}`); process.exit(1); }
for (const p of process.argv.slice(2)) {
  for (const [from, to] of [['web', 'site/kit'], ['godot', 'room/kit']]) { const d = path.join(p, to); fs.mkdirSync(d, { recursive: true }); fs.cpSync(path.join(here, from), d, { recursive: true }); fs.writeFileSync(path.join(d, 'VERSION'), version + '\n'); }
  console.log(`kit ${version} -> ${p}`);
}
