#!/usr/bin/env node
// Puts this kit where a project needs it: web/ into site/kit, godot/ into room/kit. Run in the project's own folder.
//   roomkit                  the release that package.json names (npm does this by itself after npm ci)
//   roomkit ../roomkit       a folder beside the project instead, from now on: for trying changes before a release
//   roomkit released         back to the release
// site/kit and room/kit are made here and git-ignored. Change the kit in its own repo, never in them.
import fs from 'node:fs'; import path from 'node:path';
const note = '.roomkit-local', say = process.argv[2], stop = (t) => { console.error('roomkit: ' + t); process.exit(1); };
const read = (f) => fs.readFileSync(f, 'utf8'), walk = (d, at = '') => fs.readdirSync(path.join(d, at), { withFileTypes: true }).flatMap((e) => e.isDirectory() ? walk(d, path.join(at, e.name)) : [path.join(at, e.name)]);
if (!fs.existsSync('package.json') || !fs.existsSync('site') || !fs.existsSync('room')) { if (say) stop('run this in the folder of a project that uses the kit'); if (!fs.existsSync('package.json')) stop('there is no package.json here'); }
if (say === 'released') fs.rmSync(note, { force: true }); else if (say) { if (!fs.existsSync(path.join(say, 'godot/host.gd'))) stop(`${say} isn't a room kit`); fs.writeFileSync(note, say + '\n'); }
const local = fs.existsSync(note) ? read(note).trim() : null, from = local ?? import.meta.dirname; if (!fs.existsSync(path.join(from, 'VERSION'))) stop(`${from} isn't there any more. Back to the release: npm run kit -- released`);
const version = read(path.join(from, 'VERSION')).trim(); for (const f of ['web/kit.js', 'web/game.js']) if (!read(path.join(from, f)).includes(`'${version}'`)) stop(`${f} doesn't say version ${version}`); if (JSON.parse(read(path.join(from, 'package.json'))).version !== version) stop(`package.json doesn't say version ${version}`);
// Only what differs is written, so Godot doesn't import everything again. Files that aren't in the kit any more go.
let changed = 0; const put = (to, b) => { if (fs.existsSync(to) && fs.readFileSync(to).equals(b)) return; fs.mkdirSync(path.dirname(to), { recursive: true }); fs.writeFileSync(to, b); changed++; };
for (const [part, to] of [['web', 'site/kit'], ['godot', 'room/kit']]) {
  const files = walk(path.join(from, part)); for (const f of files) put(path.join(to, f), fs.readFileSync(path.join(from, part, f))); put(path.join(to, 'VERSION'), Buffer.from(version + '\n'));
  for (const f of walk(to)) if (f !== 'VERSION' && !files.includes(f) && !(local && /\.(uid|import)$/.test(f))) { fs.rmSync(path.join(to, f)); changed++; }
}
console.log(`room kit ${version}${local ? ` from ${local}, NOT a release` : ''}${changed ? '' : ' (nothing changed)'}`);
