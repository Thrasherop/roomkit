#!/usr/bin/env node
// Walks through every way the cursor is lost and regained, in a real browser, and checks that the page, the room and
// the browser agree each time.   node tests/cursor.mjs <room address> <screen that captures the mouse> <screen that doesn't>
//   node tests/cursor.mjs http://localhost:8141/room/ gnomon orrery
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import { createRequire } from 'node:module';
const puppeteer = createRequire(path.resolve(process.env.MODULES ?? '../arcade', 'x.js'))('puppeteer-core');
const [url, grabs, plain] = process.argv.slice(2); const exe = process.env.CHROME ?? (process.platform === 'win32' ? 'C:/Program Files/Google/Chrome/Application/chrome.exe' : '/usr/bin/google-chrome');
const sleep = (ms) => new Promise((r) => setTimeout(r, ms)), dir = fs.mkdtempSync(path.join(os.tmpdir(), 'kit-check-')); let failed = 0;
const b = await puppeteer.launch({ executablePath: exe, headless: true, userDataDir: dir, protocolTimeout: 180000, defaultViewport: { width: 1280, height: 720 }, args: ['--enable-gpu', '--ignore-gpu-blocklist', ...(process.platform === 'win32' ? ['--use-angle=d3d11'] : []), '--mute-audio', '--no-first-run'] });
const p = await b.newPage(), other = await b.newPage(); await other.goto('about:blank'); await p.bringToFront();
await p.goto(url); await p.waitForFunction(() => window.room?.started, { timeout: 70000 }); await sleep(3000);
const cdp = await p.createCDPSession();
const now = () => p.evaluate(() => { const r = room.ask(), k = room.kit, f = document.querySelector('#rk-game iframe'); return { mode: k.mode, room: r.mode, locked: document.pointerLockElement?.id === 'canvas', cross: r.cross, menu: !!document.querySelector('.rk-menu'), panel: !!document.querySelector('.rk-panel'), game: !!f && k.running, gameHas: !!f?.contentDocument?.pointerLockElement, bar: f ? !document.querySelector('.rk-bar')?.classList.contains('rk-away') : false, wait: k.cursor.waiting }; });
// What must hold in every mode, whatever happened before.
const RULE = { look: { locked: true, cross: true, menu: false, panel: false }, free: { locked: false, cross: false, menu: false, panel: false }, menu: { locked: false, cross: false, menu: true }, panel: { locked: false, cross: false, panel: true }, game: { locked: false, cross: false, game: true } };
async function expect(what, mode, extra = {}) { let s; for (let i = 0; i < 30; i++) { s = await now(); if (s.mode === mode && !s.wait) break; await sleep(100); } await sleep(120); s = await now(); const want = { mode, room: mode, ...RULE[mode], ...extra }, bad = Object.entries(want).filter(([k, v]) => s[k] !== v).map(([k, v]) => `${k} is ${s[k]}, not ${v}`); if (bad.length) failed++; console.log(`${bad.length ? 'FAIL' : 'ok  '} ${what.padEnd(66)} ${mode}${bad.length ? '   ' + bad.join('; ') : ''}`); }
const click = (x = 420, y = 330) => p.mouse.click(x, y), key = (k) => p.keyboard.press(k), button = (t) => p.evaluate((t) => [...document.querySelectorAll('#roomkit button')].find((x) => x.offsetParent && x.textContent.includes(t)).click(), t);
const away = async () => { await cdp.send('Emulation.setFocusEmulationEnabled', { enabled: false }).catch(() => {}); await other.bringToFront(); await sleep(500); }, back = async () => { await p.bringToFront(); await sleep(400); };
const at = async (id) => { await p.evaluate((id) => room.ask(id), id); await sleep(500); };

await expect('just arrived', 'free'); await click(); await expect('click', 'look'); await click(); await expect('click again (nothing may open)', 'look');
await key('Escape'); await expect('Esc', 'menu'); await key('Escape'); await expect('Esc in the menu', 'free'); await key('Escape'); await expect('Esc with the cursor free', 'menu');
await button('Carry on'); await expect('Carry on', 'look');
await key('Escape'); await expect('Esc', 'menu'); await button('Carry on'); await expect('Carry on at once, inside the browser’s pause after Esc', 'look');
await key('Escape'); await sleep(80); await key('Escape'); await sleep(40); await click(); await expect('Esc, Esc, click as fast as possible', 'look');
for (let i = 0; i < 5; i++) { await key('Escape'); await sleep(30); } await sleep(300); { const m = (await now()).mode; await expect('five quick Escs', m === 'menu' ? 'menu' : 'free'); if (m === 'menu') await key('Escape'); }
await click(); await expect('click', 'look'); await away(); await back(); await expect('switched to another window and back: no crosshair left behind', 'free'); await click(); await expect('click', 'look');
await key('Escape'); await expect('Esc', 'menu'); await away(); await back(); await expect('window switched with the menu open', 'menu'); await button('Carry on'); await expect('Carry on', 'look');
await at(plain); await click(); await expect('click at a machine only looks', 'look'); await key('KeyI'); await expect('I opens the information', 'panel'); await key('KeyW'); await expect('walking keys do nothing behind it', 'panel'); await key('Escape'); await expect('Esc closes it, back to looking', 'look');
await key('KeyE'); await sleep(250); await key('Escape'); await sleep(900); { const s = await now(); const ok = ['look', 'free'].includes(s.mode) && !s.game; if (!ok) failed++; console.log(`${ok ? 'ok  ' : 'FAIL'} ${'E, then Esc while it still loads: back in the room'.padEnd(66)} ${s.mode}`); } await sleep(900);
await key('KeyE'); await p.waitForFunction(() => room.kit.running, { timeout: 90000 }); await sleep(900); await expect('E plays; the cursor is free and the bar shows', 'game', { gameHas: false, bar: true }); await key('Escape'); await sleep(500); await expect('Esc belongs to the game', 'game'); await away(); await back(); await expect('window switched during a game', 'game');
await button('About'); await sleep(400); { const s = await now(); const ok = s.panel && s.game; if (!ok) failed++; console.log(`${ok ? 'ok  ' : 'FAIL'} ${'About, over the running game'.padEnd(66)} ${s.mode}`); } await key('Escape'); await sleep(300); await expect('Esc closes that, the game is still there', 'game');
await key('F8'); await expect('F8 leaves; the room has the mouse again', 'look');
await at(grabs); await key('KeyE'); await p.waitForFunction(() => room.kit.running, { timeout: 90000 }); await sleep(2500); await click(640, 637); await sleep(5000); await expect('a game that captures the mouse itself: the bar steps aside', 'game', { gameHas: true, bar: false });
await p.evaluate(() => document.querySelector('#rk-game iframe').contentDocument.exitPointerLock()); await sleep(400); await expect('it lets go (Esc): the bar is back', 'game', { gameHas: false, bar: true }); await button('Leave'); await expect('the Leave button', 'look');
await key('KeyE'); await p.waitForFunction(() => room.kit.running, { timeout: 90000 }); await sleep(2500); await click(640, 637); await sleep(4500); await key('F8'); await expect('F8 while the game holds the mouse', 'look');
await key('Escape'); await button('Full screen'); await sleep(2600); { const m = (await now()).mode; await expect('full screen from the menu', m === 'look' ? 'look' : 'free'); if (m !== 'look') await click(); await expect('and looking around there', 'look'); } await key('Escape'); await expect('Esc in full screen', 'menu'); await p.evaluate(() => document.fullscreenElement && document.exitFullscreen()); await button('Carry on'); await expect('and on', 'look');
await b.close().catch(() => {}); try { fs.rmSync(dir, { recursive: true, force: true, maxRetries: 5 }); } catch {}
console.log(failed ? `${failed} failed` : 'all good'); process.exit(failed ? 1 : 0);
