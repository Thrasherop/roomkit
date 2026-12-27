/* Room kit: starts a Godot room in a page and connects it to kit.js.
 *   RoomPage({ config: GODOT_CONFIG, title, data, stations, menu, keys, go(id), spot, music, onReady })
 * `data` goes to the room as it is. `stations` maps an id to { id, title, url, cover, about, warm }.
 */
// Turns a station's own relative addresses into full ones.
window.RoomStation = (s, base) => { const full = (p) => p && new URL(p, base).href; s.url = full(s.url); s.cover = full(s.cover); s.warm = s.warm?.map(full); const a = s.about; if (a) { a.picture = full(a.picture); a.prompt = full(a.prompt); a.transcript = full(a.transcript); a.links = a.links?.map((l) => ({ ...l, url: full(l.url) })); } return s; };
window.RoomPage = async (o) => {
  const canvas = document.getElementById('canvas'), load = document.getElementById('load'), bar = load.querySelector('progress'), msg = load.querySelector('[role=status]');
  const fail = (e) => { console.error(e); bar.hidden = true; msg.textContent = `The 3D room couldn't start. ${e?.message ?? e}`; };
  const live = window.RoomLive?.(), kit = RoomKit({ canvas, title: o.title, menu: o.menu, keys: o.keys, home: o.home, onFrame: (id, c) => live?.upload(c) });
  const engine = new Engine(o.config), noop = () => {};
  const room = window.room = {
    text: JSON.stringify(o.data ?? {}), touch: kit.touch, density: devicePixelRatio || 1, spot: o.spot ?? '', inside: o.inside ?? '', started: 0, kit, stations: o.stations ?? {},
    get quiet() { return kit.sound.muted; }, get speed() { return kit.settings.speed; }, get stickX() { return kit.stick?.x ?? 0; }, get stickY() { return kit.stick?.y ?? 0; },
    onMode: noop, onLeft: noop, onCovered: noop, onUse: noop, onJump: noop, onPack: noop, onHome: noop, onTest: noop, zone: '',
    entered(z) { room.zone = z; if (o.home && !o.home.always) kit.setAway(z !== o.home.zone); o.onZone?.(z); },
    ready() { load.style.opacity = 0; setTimeout(() => { load.hidden = true; }, 400); room.started = performance.now(); kit.onMode = (m, w) => room.onMode(m, w); kit.onLeft = () => room.onLeft(); kit.onCovered = () => room.onCovered(); kit.onUse = () => room.onUse(); kit.onJump = () => room.onJump(); room.onMode(kit.mode, false); canvas.focus(); if (o.music) kit.music(o.music); o.onReady?.(room, engine); },
    prompt(t) { kit.prompt(t); },
    prepare(id) { live?.stop(); room.now = room.stations[id]; kit.prepare(room.now); }, open(x, y, w, h) { kit.open(room.now, { x, y, w, h }); },
    info(id) { kit.info(room.stations[id]?.about); }, warm(id) { kit.warm(room.stations[id]); }, live(id) { live?.show(id && room.stations[id]); },
    go(id) { o.go?.(id); }, absolute: (p) => new URL(p, location.href).href,
    // Fetch another room in the background and hand it to Godot. It arrives through onPack(name, path, data).
    async fetchRoom(name, base) {
      const info = await (await fetch(base + 'room.json')).json(); if (info.kit.split('.')[0] !== RoomKit.version.split('.')[0] || info.godot !== o.godot) throw new Error(`${name} was made with another version of the kit or of Godot`);
      const [pack, data] = await Promise.all([fetch(base + info.pack, { priority: 'low' }).then((r) => r.arrayBuffer()), fetch(base + info.data).then((r) => r.json())]);
      const path = `/rooms/${name}.pck`; engine.copyToFS(path, pack); return { path, info, data };
    },
    // for the tests
    told(s) { room.answer = JSON.parse(s); }, ask(...a) { room.onTest(...a); return room.answer; },
  };
  try {
    if (Engine.getMissingFeatures({ threads: false }).length) throw new Error("This browser can't show 3D pages.");
    await engine.startGame({ onProgress: (a, b) => { if (b) bar.value = a / b; if (a && a === b) msg.textContent = 'Almost there…'; } });
  } catch (e) { fail(e); }
  return room;
};
