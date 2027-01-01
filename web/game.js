/* Room kit, game side. The arcade's build adds this to every game page before the game's own scripts.
 * A game that knows nothing about it still gets: separate saves, a loading screen, a way out (F8) and its Quit button working.
 * A game that wants more can call, if window.roomkit exists:
 *   roomkit.progress(0.4, 'Building the level')   show progress; the loading screen then stays until ready() or error()
 *   roomkit.ready()      roomkit.error('No sound device')
 *   roomkit.leave()      go back to the room            roomkit.info()   open the page about this game
 */
(() => {
  const id = document.currentScript.dataset.game, q = new URLSearchParams(location.search), live = q.has('live');
  let host = null; try { if (parent !== window && parent.roomkitHost) host = parent.roomkitHost; } catch {}

  // Saves. Every Godot game uses an IndexedDB called "/userfs"; two open at once would delete each other's files.
  const proto = IDBFactory.prototype, open = proto.open, del = proto.deleteDatabase, name = (n) => `game:${id}${live ? ':live' : ''}:${n}`;
  proto.open = function (n, ...v) { return open.call(this, name(n), ...v); }; proto.deleteDatabase = function (n) { return del.call(this, name(n)); };

  const contexts = []; for (const k of ['AudioContext', 'webkitAudioContext']) { const Real = window[k]; if (!Real) continue; window[k] = class extends Real { constructor(...a) { super(...a); contexts.push(this); if (live) this.suspend(); } resume() { return live ? Promise.resolve() : super.resume(); } }; }
  if ((live || q.has('frames')) && host?.frame) { const raf = window.requestAnimationFrame.bind(window); // copy the picture in the same task that drew it: a WebGL canvas is blank again afterwards
    window.requestAnimationFrame = (cb) => raf((t) => { cb(t); const c = document.querySelector('canvas'); if (c && c.width) host.frame(id, c); }); }

  let left = false; const leave = () => { if (left) return; if (document.pointerLockElement) document.exitPointerLock(); if (host) host.leave(window); else { left = true; location.href = new URL('../../list/', location.href).href; } };
  const say = (...a) => host?.says(window, ...a);
  window.roomkit = { version: '1.13.0', id, contexts, leave, progress: (v, text) => say('progress', v, text), ready: () => say('ready'), error: (m) => say('error', String(m)), info: () => host?.info() };
  window.arcadeBridge = { exit: leave, contexts };         // the name used before 1.0
  if (live) { HTMLElement.prototype.focus = () => {}; window.focus = () => {}; return; }     // a preview must never take the keyboard from the room

  window.addEventListener('error', (e) => { if (e.message) window.roomkitFailed ??= e.message; });
  // F8 leaves. Esc is the game's: many use it for their own menu.
  window.addEventListener('keydown', (e) => { if (e.code === 'F8') { e.preventDefault(); e.stopImmediatePropagation(); leave(); } }, true);

  if (!host) addEventListener('DOMContentLoaded', () => {        // opened as its own page: a small way back
    const s = document.createElement('style'); s.textContent = '#roomkit-back{position:fixed;z-index:2147483647;top:0;left:50%;transform:translateX(-50%);font:600 13px system-ui,sans-serif;color:#fff;background:#160b2ecc;border:0;border-radius:0 0 10px 10px;padding:8px 14px;cursor:pointer;opacity:.4;transition:opacity .3s}#roomkit-back:hover,#roomkit-back:focus-visible,#roomkit-back.new{opacity:1}';
    const b = document.createElement('button'); b.id = 'roomkit-back'; b.className = 'new'; b.tabIndex = -1; b.textContent = matchMedia('(pointer:coarse)').matches ? '‹ All games' : '‹ All games (F8)'; b.onclick = leave; document.head.append(s); document.body.append(b); setTimeout(() => b.classList.remove('new'), 5000);
    document.addEventListener('pointerlockchange', () => { b.hidden = !!document.pointerLockElement; });
  });
})();
