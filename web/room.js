/* Room kit: starts a Godot room in a page and connects it to kit.js.
 *   RoomPage({ config: GODOT_CONFIG, title, data, stations, menu, keys, go(id), spot, music, onReady })
 * `data` goes to the room as it is. `stations` maps an id to { id, title, url, cover, about, warm }.
 */
// The size comes from room.json, because Content-Length counts the compressed bytes.
const download = async (r, size, tell) => {
  if (!r.ok) throw new Error(`the server answered ${r.status}`); if (!size) return r.arrayBuffer();
  const parts = [], from = r.body.getReader(); let got = 0, told = 0;
  for (;;) { const { done, value } = await from.read(); if (done) break; parts.push(value); got += value.length; if (got - told > size / 50) { told = got; tell(Math.min(got / size, 1)); } }
  return new Blob(parts).arrayBuffer();
};
// Turns a station's own relative addresses into full ones.
window.RoomStation = (s, base) => { const full = (p) => p && new URL(p, base).href; s.url = full(s.url); s.cover = full(s.cover); s.file = full(s.file); s.warm = s.warm?.map(full); const a = s.about; if (a) { a.picture = full(a.picture); a.prompt = full(a.prompt); a.transcript = full(a.transcript); a.links = a.links?.map((l) => ({ ...l, url: full(l.url) })); } return s; };
window.RoomPage = async (o) => {
  const canvas = document.getElementById('canvas'), load = document.getElementById('load'), bar = load.querySelector('progress'), msg = load.querySelector('[role=status]');
  const fail = (e) => { console.error(e); bar.hidden = true; msg.textContent = `The 3D room couldn't start. ${e?.message ?? e}`; };
  const live = window.RoomLive?.(), kit = RoomKit({ canvas, title: o.title, menu: o.menu, keys: o.keys, roomKeys: o.roomKeys, home: o.home, root: o.root, onFrame: (id, c) => live?.upload(c) });
  const engine = new Engine(o.config), noop = () => {};
  const room = window.room = {
    text: JSON.stringify(o.data ?? {}), touch: kit.touch, density: devicePixelRatio || 1, spot: o.spot ?? '', inside: o.inside ?? '', started: 0, kit, stations: o.stations ?? {},
    get quiet() { return kit.sound.muted; }, get speed() { return kit.settings.speed; }, get keys() { return kit.keys.bits(); }, keyName: (a) => kit.keys.name(a), get stickX() { return kit.stick?.x ?? 0; }, get stickY() { return kit.stick?.y ?? 0; },
    onMode: noop, onLeft: noop, onCovered: noop, onUse: noop, onJump: noop, onKey: noop, onKeys: noop, onPack: noop, onLoading: noop, onChosen: noop, onHome: noop, onTest: noop, zone: '',
    entered(z) { room.zone = z; if (o.home && !o.home.always) kit.setAway(z !== o.home.zone); o.onZone?.(z); },
    ready() { load.style.opacity = 0; setTimeout(() => { load.hidden = true; }, 400); room.started = performance.now(); kit.onMode = (m, w) => room.onMode(m, w); kit.onLeft = () => room.onLeft(); kit.onCovered = () => room.onCovered(); kit.onUse = () => room.onUse(); kit.onJump = () => room.onJump(); kit.keys.onAction = (a) => room.onKey(a); kit.keys.onChange = () => room.onKeys(); room.onMode(kit.mode, false); canvas.focus(); if (o.music) kit.music(o.music); o.onReady?.(room, engine); },
    prompt(t) { kit.prompt(t); }, second(t) { kit.second(t); },
    prepare(id) { live?.stop(); room.now = room.stations[id]; kit.prepare(room.now); }, open(x, y, w, h) { kit.open(room.now, { x, y, w, h }); },
    info(id) { kit.info(room.stations[id]?.about); }, warm(id) { kit.warm(room.stations[id]); }, live(id) { live?.show(id && room.stations[id]); },
    save(id) { const s = room.stations[id]; if (s?.file) RoomKit.h('a', { href: s.file, download: s.file.split('/').pop() }).click(); },      // a file that goes with a station, for taking home
    go(id) { o.go?.(id); }, absolute: (p) => new URL(p, location.href).href,
    // A room offers a list; what is picked comes back through onChosen(id).
    choose(title, list) { kit.choose(title, JSON.parse(list), (id) => room.onChosen(id)); },
    // A room found out about more things to look at, after the page was made.
    learn(list, base) { for (const [id, s] of Object.entries(JSON.parse(list))) room.stations[id] = RoomStation(s, base); }, forget(prefix) { for (const id of Object.keys(room.stations)) if (id.startsWith(prefix)) delete room.stations[id]; },
    // Fetch another room in the background and hand it to Godot. It arrives through onPack(name, path, data);
    // until then its doorway hears how far it is through onLoading(name, 0..1), or -1 if it failed.
    async fetchRoom(name, base) {
      const info = await (await fetch(base + 'room.json')).json(); const [major, minor] = info.kit.split('.').map(Number), [ours, upTo] = RoomKit.version.split('.').map(Number); if (major !== ours || minor > upTo || info.godot !== o.godot)      // a room may need parts that came with its own version
        throw new Error(`${name} was made with another version of the kit or of Godot`);
      const [pack, data] = await Promise.all([fetch(base + info.pack, { priority: 'low' }).then((r) => download(r, info.packBytes, (p) => room.onLoading(name, p))), fetch(base + info.data).then((r) => r.json())]);
      // Parts of the data that only the server knows, and that may be missing: { name: address }.
      await Promise.all(Object.entries(info.more ?? {}).map(async ([k, u]) => { const v = await fetch(new URL(u, new URL(base, location.href)), { cache: 'no-store' }).then((r) => r.ok ? r.json() : null).catch(() => null); if (v !== null) data[k] = v; }));
      if (info.stations && info.own) for (const [id, s] of Object.entries(await (await fetch(base + info.stations)).json())) room.stations[id] ??= RoomStation(s, base);
      const path = `/rooms/${name}.pck`; engine.copyToFS(path, pack); return { path, info, data };
    },
    ...o.more,
    // for the tests
    told(s) { room.answer = JSON.parse(s); }, ask(...a) { room.onTest(...a); return room.answer; },
  };
  try {
    if (Engine.getMissingFeatures({ threads: false }).length) throw new Error("This browser can't show 3D pages.");
    await engine.startGame({ onProgress: (a, b) => { if (b) bar.value = a / b; if (a && a === b) msg.textContent = 'Almost there…'; } });
  } catch (e) { fail(e); }
  return room;
};
