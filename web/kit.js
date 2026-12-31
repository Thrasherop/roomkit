/* Room kit: what every 3D room's page shares. See README.md. Version in window.RoomKit.version.
 *
 *   const kit = RoomKit({ canvas, title, menu: [{ label, act }], keys: [['W A S D', 'walk']] });
 *   kit.onMode = (mode, waiting) => ...        // tell the room
 *   kit.open(station, rect)  kit.leave()       // a game, over the screen it stands behind
 *   kit.info(about)                            // the information panel
 *   kit.music({ src, from, to, volume })
 *   root: the element to sit in, if the room isn't the whole page
 *   home: { label: 'Back to the mall', act, always }     one obvious way back; kit.setAway(true) shows it
 */
(() => {
  const VERSION = '1.12.1';
  const h = (tag, attrs = {}, ...kids) => {      // text always goes in as text, never as HTML
    const e = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs)) if (k.startsWith('on')) e[k] = v; else if (v === true) e.setAttribute(k, ''); else if (v !== false && v != null) e.setAttribute(k, v);
    e.append(...kids.flat(9).filter((x) => x !== false && x != null && x !== '')); return e;
  };
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  const store = { get(k, d) { try { return JSON.parse(localStorage.getItem('roomkit:' + k)) ?? d; } catch { return d; } }, set(k, v) { try { localStorage.setItem('roomkit:' + k, JSON.stringify(v)); } catch {} } };

  /* ---- The cursor -------------------------------------------------------------------------------------
   * There is always exactly one mode, and it alone decides who has the mouse:
   *
   *   look     the room has the mouse; it turns the view            crosshair
   *   free     the cursor is free in the room; keys still walk      "click to look around"
   *   menu     the Esc menu is open                                 cursor free
   *   panel    an information panel is open                         cursor free
   *   opening  a game is loading on its screen                      cursor free
   *   game     a game is running; the mouse is the game's business
   *
   * Browsers release the mouse by themselves on Esc and when you switch windows, and refuse to give it back
   * for about a second after Esc. So "look" is only entered when the browser reports the capture, and is left
   * the moment it reports the release, whatever caused it. Nothing else may set it.
   *
   * If the mouse was lost without anyone asking (another window took over, or the browser refused it), `dropped` is
   * set: the next walking key then takes it back, as a click would.
   */
  class Cursor {
    constructor(canvas, touch) {
      this.canvas = canvas; this.touch = touch; this.mode = 'free'; this.waiting = false; this.lostAt = -1e9; this.next = null; this.timer = 0; this.wentFull = -1e9; this.dropped = false; this.onChange = () => {}; this.walks = () => false;
      document.addEventListener('pointerlockchange', () => this.changed());
      canvas.addEventListener('pointerdown', (e) => { if (e.pointerType === 'mouse' && e.button === 0 && this.mode === 'free') this.grab(); });
      window.addEventListener('blur', () => this.stopWaiting());
      window.addEventListener('keydown', (e) => { if (this.dropped && this.mode === 'free' && !this.waiting && !e.repeat && this.walks(e.code)) this.grab(2); });
      document.addEventListener('fullscreenchange', () => { if (document.fullscreenElement) this.wentFull = performance.now(); });
    }
    has() { return document.pointerLockElement === this.canvas; }
    set(mode) { if (mode !== 'free') { this.stopWaiting(false); this.dropped = false; } if (this.mode === mode) return; this.mode = mode; this.onChange(mode, this.waiting); }
    stopWaiting(tell = true) { clearTimeout(this.timer); if (!this.waiting) return; this.waiting = false; if (tell) this.onChange(this.mode, false); }
    // Ask for the mouse. The answer comes through changed(); a refusal straight after Esc is tried again when the browser's pause is over.
    grab(tries = 4) {
      if (this.touch || this.mode === 'look' || !document.hasFocus()) return;
      if (this.mode !== 'free') this.set('free');
      const retry = () => { if (this.mode !== 'free') return this.stopWaiting(); if (tries <= 1) { this.dropped = true; return this.stopWaiting(); } if (!this.waiting) { this.waiting = true; this.onChange('free', true); } clearTimeout(this.timer); this.timer = setTimeout(() => this.grab(tries - 1), Math.max(250, this.lostAt + 1300 - performance.now())); };
      try { const p = this.canvas.requestPointerLock(); if (p?.catch) p.catch(retry); else setTimeout(() => { if (!this.has() && this.mode === 'free') retry(); }, 200); } catch { retry(); }
    }
    // Esc closed something, and the key may still be down. If the room took the mouse back now, the same key press would
    // make the browser let go of it again, and that looks like someone asking for the menu. So wait until the key is up.
    grabAfterEscape() { let done = false; const go = () => { if (done) return; done = true; removeEventListener('keyup', up); clearTimeout(t); setTimeout(() => { if (this.mode === 'free') this.grab(); }, 30); }, up = (e) => { if (e.code === 'Escape') go(); }, t = setTimeout(go, 1500); addEventListener('keyup', up); }
    // Give the mouse up on purpose, on the way to another mode.
    release(mode) { if (this.has()) { this.next = mode; document.exitPointerLock(); } this.set(mode); }
    changed() {
      if (this.has()) { if (this.mode === 'free') { this.waiting = false; clearTimeout(this.timer); this.next = null; this.set('look'); } else document.exitPointerLock(); return; }   // too late: something else opened meanwhile
      if (this.next) { this.next = null; return; }
      if (this.mode !== 'look') return;
      this.lostAt = performance.now(); this.late = true; this.set('free');
      // Esc keeps the window in focus; switching windows doesn't. The difference shows a moment later.
      setTimeout(() => { if (this.mode !== 'free' || this.waiting) return; if (!document.hasFocus() || document.hidden) { this.dropped = true; return; }
        if (performance.now() - this.wentFull < 900) this.grab(2); else this.onEscape();      // going full screen drops the mouse too: just take it again
      }, 60);
    }
    onEscape() {}
    // True once, for the Esc that released the mouse when the browser also passes it on afterwards.
    lateEscape() { const l = this.late && performance.now() - this.lostAt < 250; this.late = false; return l; }
  }

  /* ---- The keys -------------------------------------------------------------------------------------
   * The page listens itself, for the whole window, and the room only asks what is down. Godot can't be relied on for that: it hears
   * nothing while something else has the focus, and a key let go of then stays down for it. Keys go by their place on the keyboard,
   * so Shift or another layout changes nothing. Everything counts as let go when the window loses the focus or something opens.
   */
  const ACTIONS = { forward: ['KeyW', 'Walk forward', 1], back: ['KeyS', 'Walk back', 2], left: ['KeyA', 'Step left', 4], right: ['KeyD', 'Step right', 8], run: ['ShiftLeft', 'Run', 16], crouch: ['KeyC', 'Crouch', 32],
    jump: ['Space', 'Jump'], use: ['KeyE', 'Use: play, sit, take'], away: ['KeyQ', 'Put back what you carry'], drop: ['KeyG', 'Put it down on the floor'], info: ['KeyI', 'About it'] };
  const ALWAYS = { ArrowUp: 1, ArrowDown: 2, ArrowLeft: 64, ArrowRight: 128 }, TWIN = { ShiftRight: 'ShiftLeft', ControlRight: 'ControlLeft', AltRight: 'AltLeft' }, same = (c) => TWIN[c] ?? c;
  const NAMES = { Space: 'Space', ShiftLeft: 'Shift', Enter: 'Enter', NumpadEnter: 'Num Enter', CapsLock: 'Caps Lock', Backspace: 'Backspace', Delete: 'Delete', Insert: 'Insert', Home: 'Home', End: 'End', PageUp: 'Page Up', PageDown: 'Page Down', Minus: '-', Equal: '=', BracketLeft: '[', BracketRight: ']', Semicolon: ';', Quote: "'", Backquote: '`', Backslash: '\\', Comma: ',', Period: '.', Slash: '/', IntlBackslash: '<' };
  const typing = (e) => /^(INPUT|TEXTAREA|SELECT)$/.test(e.target?.tagName) || e.target?.isContentEditable;
  class Keys {
    constructor(cursor, taken = []) {
      this.cursor = cursor; this.taken = taken; this.held = new Set(); this.map = {}; this.toggled = 0; this.onAction = () => {}; this.onChange = () => {}; this.asking = null;
      const kept = store.get('keys', {}), used = new Set(), give = (a, c) => { this.map[a] = c; used.add(c); }, chosen = {};
      for (const a in ACTIONS) if (typeof kept[a] === 'string' && !this.refuse(kept[a]) && !used.has(kept[a])) { chosen[a] = kept[a]; used.add(kept[a]); }      // what someone chose comes first
      for (const a in ACTIONS) give(a, chosen[a] ?? (used.has(ACTIONS[a][0]) ? 'BVNMPLKJHYUOGQEI'.split('').map((x) => 'Key' + x).find((c) => !used.has(c) && !this.refuse(c)) : ACTIONS[a][0]));      // a newer action whose standard key is taken gets a free one
      navigator.keyboard?.getLayoutMap?.().then((m) => { this.layout = m; this.onChange(); }).catch(() => {});
      const all = { capture: true };
      window.addEventListener('keydown', (e) => this.down(e), all); window.addEventListener('keyup', (e) => this.up(e), all); window.addEventListener('pointerdown', (e) => { if (!e.shiftKey) this.held.delete('ShiftLeft'); }, all);
      window.addEventListener('blur', () => this.clear()); document.addEventListener('visibilitychange', () => this.clear()); window.addEventListener('pagehide', () => this.clear());
    }
    walking() { return this.cursor.mode === 'look' || this.cursor.mode === 'free'; }
    down(e) {
      if (this.asking) { e.preventDefault(); e.stopImmediatePropagation(); if (!e.repeat) this.asking(e.code); return; }
      const c = same(e.code), a = this.action(c); if (!e.shiftKey && c !== 'ShiftLeft') this.held.delete('ShiftLeft');
      if (!this.walking() || typing(e) || ((e.ctrlKey || e.metaKey || e.altKey) && !/^(Control|Alt)/.test(c))) return;      // the browser's own, such as Ctrl+W
      if (a || ALWAYS[c]) this.held.add(c); if (a && !e.repeat && !(ACTIONS[a][2])) this.onAction(a);
    }
    up(e) { const c = same(e.code); this.held.delete(c); if (/^Meta/.test(c)) this.clear(); if (!e.shiftKey) this.held.delete('ShiftLeft'); }      // a Mac tells of no key let go while Cmd is down
    clear() { this.held.clear(); }
    bits() { let b = this.toggled; for (const c of this.held) { const a = this.action(c); b |= a ? ACTIONS[a][2] ?? 0 : ALWAYS[c] ?? 0; } return b; }
    action(c) { for (const a in this.map) if (this.map[a] === c) return a; return null; }
    walks(c) { c = same(c); return !!ALWAYS[c] || ['forward', 'back', 'left', 'right'].includes(this.action(c)); }
    name(a) { const c = this.map[a] ?? a, l = this.layout?.get(c); return NAMES[c] && !l ? NAMES[c] : (l && l.trim() ? l : c.replace(/^(Key|Digit)/, '').replace(/^Numpad/, 'Num ').replace(/(Left|Right)$/, '')).toUpperCase().replace(/^NUM /, 'Num '); }
    /** Why this key can't be chosen, or ''. */
    refuse(c) { c = same(c); return c === 'Escape' ? 'Esc is for the menu.' : /^F[0-9]+$/.test(c) ? 'The F keys belong to the browser, and F8 leaves a game.' : /^(Control|Alt|Meta|OS|ContextMenu|Tab|Fn)/.test(c) ? 'That key belongs to the browser: together with another one it can close the page.' : ALWAYS[c] ? 'The arrow keys always walk and turn.' : this.taken.includes(c) ? 'Some rooms use that key for something of their own.' : !c || c === 'Unidentified' ? "The browser doesn't say which key that is." : ''; }
    /** Gives an action a key. If another one had it, the two change places; returns which. */
    set(a, c) { c = same(c); const other = Object.keys(this.map).find((x) => x !== a && this.map[x] === c) ?? null; if (other) this.map[other] = this.map[a]; this.map[a] = c; this.keep(); return other; }
    standard(keep = true) { for (const a in ACTIONS) this.map[a] = ACTIONS[a][0]; if (keep) this.keep(); }
    keep() { store.set('keys', Object.fromEntries(Object.entries(this.map).filter(([a, c]) => c !== ACTIONS[a][0]))); this.clear(); this.onChange(); }
  }

  /* ---- Sound: one switch and one volume for everything the room itself plays */
  class Sound {
    constructor() { this.muted = store.get('muted', false); this.volume = store.get('volume', 0.5); this.duck = 1; this.onChange = () => {}; this.track = null;
      const wake = () => { this.awake = true; this.apply(); }; for (const t of ['pointerdown', 'keydown', 'touchend']) window.addEventListener(t, wake, { capture: true });
      document.addEventListener('visibilitychange', () => { if (this.ctx) document.hidden ? this.ctx.suspend() : this.apply(); }); }
    music(t) { this.track = t; this.apply(); }
    level() { return this.muted || !this.track ? 0 : this.volume * this.duck * (this.track.volume ?? 0.3); }
    async apply() {
      if (!this.track || !this.awake || document.hidden) return;
      if (!this.ctx) { if (this.muted) return;
        this.ctx = new (window.AudioContext ?? window.webkitAudioContext)(); this.gain = this.ctx.createGain(); this.gain.gain.value = 0; this.gain.connect(this.ctx.destination);
        try { const t = this.track, b = await this.ctx.decodeAudioData(await (await fetch(t.src)).arrayBuffer()); const s = this.ctx.createBufferSource(); s.buffer = b; s.loop = true; if (t.to) { s.loopStart = t.from ?? 0; s.loopEnd = t.to; } s.connect(this.gain); s.start(0, t.from ?? 0); this.playing = true; } catch (e) { console.warn('No music:', e.message); }
      }
      if (this.ctx.state === 'suspended') await this.ctx.resume().catch(() => {});
      this.gain.gain.cancelScheduledValues(this.ctx.currentTime); this.gain.gain.setTargetAtTime(this.level(), this.ctx.currentTime, 0.5);
    }
    set(k, v) { this[k] = v; if (k !== 'duck') store.set(k, v); this.apply(); this.onChange(); }
  }

  /* ---- Loading: works for any game; a game that uses the kit can say more */
  async function watch(frame, tell, alive) {
    const t0 = performance.now(); let said = null, wantsReady = false, drew = 0;
    frame.kitSays = (what, v, text) => { if (what === 'progress') { said = { part: v, text }; wantsReady = true; } if (what === 'ready') said = { ready: true }; if (what === 'error') said = { error: v }; };
    while (alive()) {
      await wait(90); const secs = (performance.now() - t0) / 1000; let d = null, win = null; try { d = frame.contentDocument; win = frame.contentWindow; } catch {}
      if (said?.error) return { error: said.error }; if (said?.ready) return {};
      if (!d || d.URL === 'about:blank' || d.readyState === 'loading') { tell({ text: 'Fetching…', secs }); continue; }
      if (win.roomkitFailed && !d.querySelector('canvas')) return { error: win.roomkitFailed };
      if (said) { tell({ part: said.part, text: said.text ?? 'Loading…', secs }); continue; }
      const s = d.getElementById('status'), bar = d.getElementById('status-progress'), note = d.getElementById('status-notice');     // Godot's and our Python page's own loading screen
      const shown = s && s.isConnected && s.style.visibility !== 'hidden' && win.getComputedStyle(s).display !== 'none';
      if (shown) { const msg = note?.textContent.trim(); if (msg && win.getComputedStyle(note).display !== 'none') return { error: msg }; const part = bar && bar.max > 1 ? bar.value / bar.max : null; tell({ part, text: part >= 1 ? 'Starting…' : d.getElementById('status-text')?.textContent || 'Loading…', secs }); continue; }
      if (d.readyState !== 'complete') { tell({ text: 'Loading…', secs }); continue; }
      if (wantsReady) continue;
      if (!d.body?.children.length && !d.body?.textContent.trim()) return { error: 'Its page is empty.' };
      if (++drew > 2) return {};                  // the page is complete and has had a moment to draw
    }
    return { gone: true };
  }

  /* ---- Information about a game, all of it from data */
  const time = (s) => s == null ? null : s < 90 ? `${Math.round(s)} s` : s < 5400 ? `${Math.round(s / 60)} min` : `${(s / 3600).toFixed(1)} h`;
  function about(a, close) {
    const body = h('div', { class: 'rk-body', tabindex: '-1' }), tabs = h('div', { class: 'rk-tabs', role: 'tablist' });
    const show = async (name, make, tab) => { for (const t of tabs.children) t.setAttribute('aria-selected', String(t === tab)); body.replaceChildren(h('p', { class: 'rk-dim' }, 'Loading…')); try { body.replaceChildren(...[await make()].flat(9).filter((x) => x instanceof Node)); } catch (e) { body.replaceChildren(h('p', {}, `This couldn't be loaded. ${e.message}`)); } body.scrollTop = 0; };
    const get = async (u, kind) => { const r = await fetch(u); if (!r.ok) throw new Error(`(${r.status})`); return r[kind](); };
    const draft = () => a.unreviewed && h('p', { class: 'rk-note' }, 'Only on this computer: not yet checked for publishing.');
    const pages = [['About', () => [a.picture && h('img', { src: a.picture, alt: `Screenshot of ${a.title}`, class: a.wide ? 'rk-shot rk-wide-shot' : 'rk-shot' }), a.text && h('p', { class: 'rk-lead' }, a.text), ...(a.notes ?? []).map((n) => h('p', {}, n)),
      a.facts?.length && h('dl', {}, a.facts.map(([k, v]) => [h('dt', {}, k), h('dd', {}, typeof v === 'number' && /time|thinking/i.test(k) ? time(v) : String(v))])),
      a.controls?.length && [h('h3', {}, 'Controls'), h('dl', {}, a.controls.map(([k, v]) => [h('dt', {}, k), h('dd', {}, v)]))],
      a.links?.length && h('p', {}, a.links.map((l) => h('a', { href: l.url, class: 'rk-link', ...(/^https:/.test(l.url) && !l.url.startsWith(location.origin) ? { target: '_blank', rel: 'noopener noreferrer' } : {}) }, l.label)))]]];
    if (a.prompt) pages.push(['Prompt', async () => [draft(), h('pre', {}, await get(a.prompt, 'text'))]]);
    if (a.transcript) pages.push(['Transcript', async () => { const t = await get(a.transcript, 'json'); const who = { person: 'Prompt', model: a.model ?? 'Model', thinking: 'Reasoning' };
      return [draft(), h('p', { class: 'rk-dim' }, 'The whole conversation. Commands, their output and file contents are left out, and paths and names are replaced.'),
        ...t.parts.map((p) => p.who === 'work' ? h('p', { class: 'rk-work' }, `${p.count} ${p.count === 1 ? 'command or edit' : 'commands and edits'}`) : p.who === 'thinking' ? h('details', { class: 'rk-part' }, h('summary', {}, who.thinking), h('div', {}, p.text)) : h('section', { class: `rk-part rk-${p.who}` }, h('h4', {}, who[p.who], p.at && h('time', {}, p.at)), h('div', {}, p.text)))]; }]);
    for (const [name, make] of pages) { const b = h('button', { role: 'tab', type: 'button' }, name); b.onclick = () => show(name, make, b); tabs.append(b); }
    const box = h('section', { class: 'rk-panel', role: 'dialog', 'aria-label': `About ${a.title}` }, h('header', {}, h('div', {}, h('h2', {}, a.title), a.sub && h('p', { class: 'rk-dim' }, a.sub)), h('button', { class: 'rk-x', type: 'button', 'aria-label': 'Close', onclick: close }, '×')), pages.length > 1 && tabs, body);
    show(...pages[0], tabs.children[0]); return box;
  }

  function RoomKit(o) {
    const canvas = o.canvas, touch = matchMedia('(pointer:coarse)').matches, cursor = new Cursor(canvas, touch), keys = new Keys(cursor, o.roomKeys), sound = new Sound(), root = h('div', { id: 'roomkit' }); (o.root ?? document.body).append(root);
    cursor.walks = (c) => keys.walks(c);
    const kit = { version: VERSION, touch, sound, cursor, keys, station: null, onMode() {}, onLeft() {}, onCovered() {}, settings: { speed: store.get('speed', 1) } };
    let layer = null, frame = null, rect = null, running = false, lastPanelFrom = 'free';
    kit.lacks = new Set(['drop']);      // actions this place doesn't have right now: the menu and the list of keys leave them out
    Object.defineProperty(kit, 'mode', { get: () => cursor.mode }); Object.defineProperty(kit, 'running', { get: () => running });

    /* the corner: always visible, never needs the room to be ready */
    const speaker = h('button', { class: 'rk-btn', type: 'button', onclick: () => { sound.set('muted', !sound.muted); canvas.focus(); } });
    const drawSpeaker = () => { speaker.hidden = !sound.track; speaker.textContent = sound.muted ? 'Music: off' : 'Music: on'; speaker.setAttribute('aria-pressed', String(!sound.muted)); }; sound.onChange = drawSpeaker;
    const menuBtn = h('button', { class: 'rk-btn', type: 'button', onclick: () => kit.menu() }, 'Menu'); const homeBtn = h('button', { class: 'rk-btn rk-home', type: 'button', hidden: true, onclick: () => goHome() }, o.home?.label ?? ''); const corner = h('div', { class: 'rk-corner' }, homeBtn, speaker, menuBtn); root.append(corner); drawSpeaker();
    kit.music = (t) => { sound.music(t); drawSpeaker(); };
    /* just below the middle of the view, whenever the mouse isn't turning it */
    const look = h('div', { class: 'rk-look', role: 'status', hidden: true }); if (!touch) root.append(look);
    const drawLook = (mode, waiting) => { look.textContent = waiting ? 'One moment…' : 'Click to look around'; look.hidden = mode !== 'free'; }; drawLook('free', false);

    /* the way home (to the mall): in the corner, in the menu and over a game, whenever you are somewhere else */
    kit.away = !!o.home?.always; homeBtn.hidden = !kit.away; kit.setAway = (v) => { kit.away = v; homeBtn.hidden = !v; };
    const goHome = async () => { shut(); if (layer) await kit.leave(); else if (cursor.mode !== 'look') cursor.set('free'); o.home.act(); cursor.grab(); };

    cursor.onChange = (mode, waiting) => { if (mode !== 'look' && mode !== 'free') keys.clear(); corner.hidden = mode === 'game' || mode === 'opening'; drawLook(mode, waiting); if (mode === 'look' || mode === 'free') canvas.focus({ preventScroll: true }); kit.onMode(mode, waiting); };
    cursor.onEscape = () => kit.menu();

    /* the Esc menu */
    let sheet = null; const shut = () => { sheet?.remove(); sheet = null; };
    kit.menu = () => {
      if (!['look', 'free'].includes(cursor.mode)) return; shut(); cursor.release('menu');
      const slide = (label, v, max, set) => h('label', {}, h('span', {}, label), h('input', { type: 'range', min: '0', max: String(max), step: '0.05', value: String(v), oninput: (e) => set(+e.target.value) }));
      const go = h('button', { class: 'rk-main', type: 'button', onclick: () => { shut(); cursor.set('free'); cursor.grab(); } }, 'Carry on');
      const back = o.home && kit.away && h('button', { type: 'button', onclick: () => goHome() }, o.home.label);
      sheet = h('div', { class: 'rk-shade', onclick: (e) => { if (e.target === sheet) go.onclick(); } }, h('section', { class: 'rk-menu', role: 'dialog', 'aria-label': 'Menu' }, h('h2', {}, o.title), go, back,
        ...(o.menu ?? []).filter((m) => !m.when || m.when()).map((m) => h('button', { type: 'button', onclick: () => { shut(); cursor.set('free'); m.act(); } }, m.label)),
        h('button', { type: 'button', onclick: async () => { shut(); cursor.set('free'); await (document.fullscreenElement ? document.exitFullscreen() : document.documentElement.requestFullscreen()).catch(() => {}); await wait(350); if (cursor.mode === 'free') cursor.grab(2); } }, document.fullscreenElement ? 'Leave full screen' : 'Full screen'),
        sound.track && h('button', { type: 'button', 'aria-pressed': String(!sound.muted), onclick: (e) => { sound.set('muted', !sound.muted); e.target.textContent = sound.muted ? 'Turn music on' : 'Turn music off'; } }, sound.muted ? 'Turn music on' : 'Turn music off'),
        sound.track && slide('Music volume', sound.volume, 1, (v) => sound.set('volume', v)), !touch && slide('Mouse speed', kit.settings.speed, 2.5, (v) => { kit.settings.speed = Math.max(0.1, v); store.set('speed', kit.settings.speed); }),
        !touch && h('button', { type: 'button', onclick: () => chooseKeys() }, 'Choose your keys'),
        o.keys && !touch && h('dl', { class: 'rk-keys' }, o.keys.filter(([k]) => !kit.lacks.has(k)).map(([k, v]) => [h('dt', {}, [k].flat().map((x) => ACTIONS[x] ? keys.name(x) : x).join(' ')), h('dd', {}, v)]))));
      root.append(sheet); go.focus();
    };

    /* choosing keys: click a line, press the new key */
    const chooseKeys = () => { shut(); const say = h('p', { class: 'rk-dim', role: 'status' }, 'Pick a line, then press the new key.'), rows = h('div', { class: 'rk-list rk-keylist' }), back = () => { keys.asking = null; shut(); cursor.set('free'); kit.menu(); };
      const draw = (sel) => rows.replaceChildren(...Object.entries(ACTIONS).filter(([a]) => !kit.lacks.has(a)).map(([a, [std, label]]) => h('button', { type: 'button', 'data-action': a, 'aria-pressed': String(a === sel), onclick: () => ask(a) }, label, h('kbd', {}, a === sel ? 'press a key' : keys.name(a)))));
      const ask = (a) => { draw(a); say.textContent = `Press the key for “${ACTIONS[a][1]}”. Esc leaves it as it is.`; rows.querySelector('[aria-pressed=true]').focus();
        keys.asking = (c) => { if (c === 'Escape') { keys.asking = null; draw(); say.textContent = 'Nothing changed.'; } else { const why = keys.refuse(c); if (why) { say.textContent = why + ' Press another one.'; return; } keys.asking = null; const other = keys.set(a, c); draw(); say.textContent = `“${ACTIONS[a][1]}” is now ${keys.name(a)}.` + (other ? ` That was “${ACTIONS[other][1]}”, which is now ${keys.name(other)}.` : ''); } rows.querySelector(`[data-action=${a}]`)?.focus(); }; };
      draw(); const mine = h('div', { class: 'rk-shade', onclick: (e) => { if (e.target === mine) back(); } }, h('section', { class: 'rk-panel rk-pick', role: 'dialog', 'aria-label': 'Choose your keys' }, h('header', {}, h('h2', {}, 'Your keys'), h('button', { class: 'rk-x', type: 'button', 'aria-label': 'Close', onclick: back }, '×')), h('div', { class: 'rk-body' }, say, rows,
        h('div', { class: 'rk-row' }, h('button', { type: 'button', class: 'rk-main', onclick: back }, 'Done'), h('button', { type: 'button', onclick: () => { keys.asking = null; keys.standard(); draw(); say.textContent = 'The standard keys are back.'; } }, 'Standard keys'))))); mine.close = back; sheet = mine; root.append(mine); rows.querySelector('button').focus(); };

    /* the information panel; over the room or over a running game */
    kit.info = (a) => { if (!a) return; shut(); const over = running; lastPanelFrom = over ? 'game' : 'free'; if (!over) cursor.release('panel');
      const close = (esc) => { shut(); if (over) frame?.contentWindow.focus(); else { cursor.set('free'); esc === true ? cursor.grabAfterEscape() : cursor.grab(); } }; sheet = h('div', { class: 'rk-shade', onclick: (e) => { if (e.target === sheet) close(); } }, about(a, close)); sheet.close = close; root.append(sheet); sheet.querySelector('.rk-body').focus(); };

    /* an empty panel for a room's own script: const p = kit.panel('Title'); p.fill(node, node); p.close()
     * how: { wide: true } for something large, { closed() {} } to hear when it goes, whatever closed it */
    kit.panel = (title, how = {}) => { if (!['look', 'free'].includes(cursor.mode)) return null; shut(); cursor.release('panel'); const body = h('div', { class: 'rk-body' }), mine = h('div', { class: 'rk-shade', onclick: (e) => { if (e.target === mine) close(); } });
      const close = (esc) => { if (sheet !== mine) return; shut(); how.closed?.(); cursor.set('free'); esc === true ? cursor.grabAfterEscape() : cursor.grab(); };
      mine.append(h('section', { class: how.wide ? 'rk-panel rk-broad' : 'rk-panel rk-pick', role: 'dialog', 'aria-label': title }, h('header', {}, h('h2', {}, title), h('button', { class: 'rk-x', type: 'button', 'aria-label': 'Close', onclick: close }, '×')), body)); sheet = mine; mine.close = close; root.append(mine);
      return { close, fill(...nodes) { if (sheet !== mine) return; body.replaceChildren(...nodes.flat(9).filter((x) => x)); (body.querySelector('[autofocus]') ?? body.querySelector('input,button,a'))?.focus(); }, get open() { return sheet === mine; } }; };
    /* something that isn't ours covers the room, such as another program's viewer: gives it the mouse and rests. Returns how to come back. */
    kit.outside = () => { if (!['look', 'free'].includes(cursor.mode)) return null; shut(); cursor.release('panel'); kit.onCovered(); let gone = false;
      return () => { if (gone) return; gone = true; kit.onLeft(); cursor.set('free'); cursor.grabAfterEscape(); }; };
    /* a list to choose from: [{ id, title, sub, group }] */
    kit.choose = (title, list, pick) => { if (!['look', 'free'].includes(cursor.mode)) return; shut(); cursor.release('panel');
      const close = (esc) => { shut(); cursor.set('free'); esc === true ? cursor.grabAfterEscape() : cursor.grab(); }, find = h('input', { type: 'search', placeholder: 'Search', 'aria-label': 'Search', class: 'rk-find' }), rows = h('div', { class: 'rk-list' });
      const draw = () => { const q = find.value.trim().toLowerCase(), hits = list.filter((x) => `${x.title} ${x.sub ?? ''}`.toLowerCase().includes(q)); let g = null;
        rows.replaceChildren(...hits.flatMap((x) => [x.group && x.group !== g && h('h3', {}, g = x.group), h('button', { type: 'button', onclick: () => { close(); pick(x.id); } }, x.title, x.sub && h('small', {}, x.sub))]).filter(Boolean), ...(hits.length ? [] : [h('p', { class: 'rk-dim' }, 'Nothing found.')])); };
      find.oninput = draw; draw(); find.onkeydown = (e) => { if (e.key === 'Enter') rows.querySelector('button')?.click(); };
      sheet = h('div', { class: 'rk-shade', onclick: (e) => { if (e.target === sheet) close(); } }, h('section', { class: 'rk-panel rk-pick', role: 'dialog', 'aria-label': title }, h('header', {}, h('h2', {}, title), h('button', { class: 'rk-x', type: 'button', 'aria-label': 'Close', onclick: close }, '×')), h('div', { class: 'rk-body' }, list.length > 6 && find, rows))); sheet.close = close; root.append(sheet); (list.length > 6 && !touch ? find : rows.querySelector('button'))?.focus(); };

    // Godot keeps every key that reaches it. The browser's own (reload, address, full screen, tools) never get that far.
    for (const t of ['keydown']) window.addEventListener(t, (e) => { if ((e.target === canvas || e.target?.classList?.contains('ime')) && (e.ctrlKey || e.metaKey || e.altKey || /^F(?!8$)[0-9]+$/.test(e.code))) e.stopImmediatePropagation(); }, { capture: true });
    window.addEventListener('keydown', (e) => {
      if (e.code === 'Escape' && !e.repeat) {
        if (cursor.has()) { cursor.lostAt = performance.now(); cursor.late = false; cursor.release('free'); kit.menu(); e.preventDefault(); return; }       // some browsers pass Esc on instead of releasing
        if (cursor.lateEscape()) return;
        if (sheet?.close) sheet.close(true); else if (cursor.mode === 'menu') { shut(); cursor.set('free'); } else if (cursor.mode === 'opening') kit.leave(); else if (cursor.mode === 'free') kit.menu();
      } else if (e.code === 'F8' && layer) { e.preventDefault(); kit.leave(); }
    });

    /* ---- games ---- */
    const place = (e) => { e.style.transform = running ? 'none' : `translate(${rect.x * innerWidth}px,${rect.y * innerHeight}px) scale(${rect.w},${rect.h})`; };
    window.addEventListener('resize', () => { if (layer && !running) place(layer); });
    // Fetch the big files ahead of time when someone stops at a screen, so opening it is quick.
    const warmed = new Set(); kit.warm = (s) => { if (!s?.warm || warmed.has(s.id) || navigator.connection?.saveData) return; warmed.add(s.id); for (const u of s.warm) fetch(u, { priority: 'low' }).then((r) => r.arrayBuffer()).catch(() => {}); };
    kit.prepare = (s) => {             // the camera is on its way: start loading now
      kit.station = s; shut(); cursor.release('opening'); sound.set('duck', 0);
      frame = h('iframe', { title: s.title, allow: 'autoplay; fullscreen; gamepad; clipboard-write' }); frame.kitSays = () => {};
      const bar = h('progress', { max: '1' }), line = h('p', { role: 'status' }, 'Loading…'), spin = h('i', { class: 'rk-spin' }), slow = h('p', { class: 'rk-dim', hidden: true }, 'Still going. The first visit takes the longest.');
      const cover = h('div', { class: 'rk-cover' }, s.cover && h('img', { src: s.cover, alt: '' }), h('div', { class: 'rk-load' }, spin, h('h2', {}, s.title), line, bar, slow));
      layer = h('div', { id: 'rk-game', class: 'rk-hide' }, frame, cover); layer.cover = cover; root.append(layer);
      // A game's start can hold the page still for seconds. So the sign comes first and is drawn, and only then the game gets its address.
      const mine = frame; layer.sign = h('div', { class: 'rk-soon', role: 'status' }, h('i', { class: 'rk-spin' }), `Loading ${s.title}…`); root.append(layer.sign);
      Promise.race([new Promise((ok) => requestAnimationFrame(() => requestAnimationFrame(ok))), wait(300)]).then(() => { if (frame === mine) mine.src = s.url; });
      layer.tell = ({ part, text, secs }) => { line.textContent = part != null && part < 1 ? `${text.replace(/[….]+$/, '')} ${Math.round(part * 100)}%` : text; if (part != null) bar.value = part; else bar.removeAttribute('value'); slow.hidden = secs < 9; };
      layer.fail = (msg) => { spin.remove(); bar.remove(); slow.remove(); line.textContent = `This game didn't start. ${msg}`; line.classList.add('rk-bad'); cover.querySelector('.rk-load').append(h('div', { class: 'rk-row' }, h('button', { class: 'rk-main', type: 'button', onclick: () => kit.leave() }, 'Go back'), h('button', { type: 'button', onclick: () => { const r = rect; drop(); kit.prepare(s); kit.open(s, r); } }, 'Try again'))); };
    };
    kit.open = async (s, r) => {
      if (!layer) { kit.onLeft(); return; }          // left again before the camera arrived
      const me = layer; rect = r; place(me); me.classList.remove('rk-hide'); me.sign.remove(); gameBar(s, me);
      const end = await watch(frame, me.tell, () => layer === me); if (layer !== me) return; if (end.error) { me.fail(end.error); return; }
      me.tell({ part: 1, text: 'Ready' }); await wait(120); if (layer !== me) return;
      me.classList.add('rk-grow'); running = true; place(me); cursor.set('game'); frame.contentWindow.focus(); await wait(560); if (layer !== me) return;
      me.classList.remove('rk-grow'); me.cover.remove(); me.show?.(6000); kit.onCovered(); frame.contentWindow.focus();
    };
    /* The bar over a game. It shows for a few seconds and then leaves the picture to the game, so that no score lies under it. The
     * mouse at the top edge and Esc bring it back; F8 leaves at any time. With touch there is no other way out, so there a small button stays. */
    function gameBar(s, me) {
      const b = h('div', { class: 'rk-bar rk-wide' }, h('button', { type: 'button', class: 'rk-out', onclick: () => kit.leave() }, '‹ Leave', !touch && h('kbd', {}, 'F8')),
        o.home && h('button', { type: 'button', onclick: () => goHome() }, o.home.label), s.about && h('button', { type: 'button', onclick: () => kit.info(s.about) }, 'About'), !touch && h('button', { type: 'button', onclick: async () => { if (document.fullscreenElement) document.exitFullscreen(); else { await document.documentElement.requestFullscreen().catch(() => {}); navigator.keyboard?.lock?.(['Escape']).catch(() => {}); } frame?.contentWindow.focus(); } }, 'Full screen')); me.append(b);
      let t = 0, held = false, over = false; const away = () => { if (over || b.contains(document.activeElement)) return rest(1500); b.classList.remove('rk-wide'); if (!touch) b.classList.add('rk-away'); }, rest = (ms) => { clearTimeout(t); if (held) return; b.classList.remove('rk-away'); b.classList.add('rk-wide'); t = setTimeout(away, ms); }; rest(6000);
      b.onpointerenter = () => { over = true; rest(4000); }; b.onpointerleave = () => { over = false; };
      const top = (e) => { if (e.pointerType === 'mouse' && e.clientY < 56) rest(2500); }, esc = (e) => { if (e.code === 'Escape' && !e.repeat) rest(4000); };
      const follow = () => { try { const d = frame.contentDocument; if (d.kitFollowed) return; d.kitFollowed = true; d.addEventListener('pointermove', top, { capture: true, passive: true }); d.addEventListener('keydown', esc, true); d.addEventListener('pointerlockchange', () => { held = !!d.pointerLockElement; if (held) { clearTimeout(t); b.classList.add('rk-away'); } else rest(5000); }); } catch {} }; frame.addEventListener('load', follow); follow(); me.bar = b; me.show = rest;
    }
    // A game may still have something to write down, such as a score from this very moment: window.roomkitSave says when it's done.
    const saving = (f) => { try { return Promise.race([Promise.resolve(f.contentWindow.roomkitSave?.()).catch(() => {}), wait(2500)]); } catch { return null; } };
    const drop = () => { const f = frame, l = layer; frame = layer = null; running = false; if (!l) return; l.sign.remove(); try { for (const c of f.contentDocument.querySelectorAll('canvas')) (c.getContext('webgl2') ?? c.getContext('webgl'))?.getExtension('WEBGL_lose_context')?.loseContext(); } catch {} l.remove(); };   // give the graphics memory back at once
    kit.leave = async () => {
      if (!layer) return; const me = layer, was = running; shut(); if (document.fullscreenElement) await document.exitFullscreen().catch(() => {}); try { frame.contentDocument.exitPointerLock(); } catch {}
      me.bar?.remove(); const saved = was && saving(frame); kit.onLeft(); if (was) { running = false; me.classList.add('rk-grow'); place(me); await wait(520); await saved; }
      if (layer === me) drop(); kit.station = null; sound.set('duck', 1); cursor.set('free'); cursor.grab();
    };
    window.roomkitHost = { version: VERSION, says: (win, what, v, text) => { if (frame && win === frame.contentWindow) frame.kitSays(what, v, text); }, leave: (win) => { if (frame && win === frame.contentWindow) kit.leave(); }, info: () => kit.station?.about && kit.info(kit.station.about), frame: (...a) => o.onFrame?.(...a) };
    window.addEventListener('focus', () => { if (running && !sheet) frame?.contentWindow.focus(); });

    /* touch: a stick on the left, look on the right, and two buttons */
    if (touch) {
      const stick = h('div', { class: 'rk-stick' }, h('i')), use = h('button', { type: 'button', class: 'rk-use', hidden: true }), jump = h('button', { type: 'button', class: 'rk-jump' }, 'Jump'), low = h('button', { type: 'button', class: 'rk-low', 'aria-pressed': 'false' }, 'Crouch'), put = h('button', { type: 'button', class: 'rk-put', hidden: true, onclick: () => keys.onAction('drop') }, 'Put down'); root.append(stick, use, jump, low, put); kit.second = (t) => { put.hidden = !t; put.textContent = t; }; low.onclick = () => { keys.toggled ^= ACTIONS.crouch[2]; low.setAttribute('aria-pressed', String(!!keys.toggled)); };
      let id = null, x0 = 0, y0 = 0; const dot = stick.firstChild; kit.stick = { x: 0, y: 0 };
      stick.addEventListener('pointerdown', (e) => { id = e.pointerId; stick.setPointerCapture(id); const r = stick.getBoundingClientRect(); x0 = r.x + r.width / 2; y0 = r.y + r.height / 2; move(e); });
      const move = (e) => { if (e.pointerId !== id) return; const k = 44; let x = (e.clientX - x0) / k, y = (e.clientY - y0) / k; const n = Math.hypot(x, y); if (n > 1) { x /= n; y /= n; } kit.stick = { x, y }; dot.style.transform = `translate(${x * k}px,${y * k}px)`; }; const end = (e) => { if (e.pointerId === id) { id = null; kit.stick = { x: 0, y: 0 }; dot.style.transform = ''; } };
      stick.addEventListener('pointermove', move); stick.addEventListener('pointerup', end); stick.addEventListener('pointercancel', end);
      use.onclick = () => kit.onUse?.(); jump.onclick = () => kit.onJump?.(); kit.prompt = (t) => { use.hidden = !t; use.textContent = t; }; const old = cursor.onChange; cursor.onChange = (m, w) => { old(m, w); const on = m === 'free'; stick.hidden = jump.hidden = low.hidden = !on; if (!on) use.hidden = put.hidden = true; };
    } else kit.prompt = kit.second = () => {};
    return kit;
  }
  RoomKit.version = VERSION; RoomKit.h = h; RoomKit.about = about; window.RoomKit = RoomKit;
})();
