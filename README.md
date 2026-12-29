# Room kit

What every 3D room and every game in the mall shares: one cursor, one Esc menu, one loading screen, one way out, one information panel, one volume. Version 1.9.1.

- `web/kit.js` the page's side: cursor, menu, loading, information, sound, touch controls
- `web/room.js` starts a Godot room in a page and connects it; `web/live.js` shows a light game running on a screen
- `web/game.js` goes into every game's page; `web/kit.css` how it all looks
- `godot/` the room's side: `host.gd` (rooms, prompts, light), `walker.gd` (walking, jumping, riding), `build.gd` (models, lettering, solid things), `ride.gd` (a pair of escalators any room can use)

## Using it in a project

It's a package, but not on npm: a project names a release here in its `package.json`, and its `package-lock.json` fixes the exact commit.

```json
"dependencies": { "roomkit": "github:Thrasherop/roomkit#v1.9.1" },
"scripts": { "postinstall": "roomkit", "kit": "roomkit" }
```

- **`npm ci`** fetches it and puts it into `site/kit` and `room/kit`. Both are git-ignored: change the kit here, never there.
- **Moving to another version:** `npm install github:Thrasherop/roomkit#v1.10.0`, then build and check. Each project does that when it's ready.
- **Trying changes before a release:** `npm run kit -- ../roomkit` in the project. From then on every build there takes that folder, and says so. `npm run kit -- released` goes back. An image is always built from the release.

**A new release:** change the number in `VERSION`, `package.json`, `web/kit.js`, `web/game.js` and above, commit, then `git tag -a v<version> -m <version>` and push the tag. Never move a tag: the lock files name its commit.

The `.uid` and `.import` files in `godot/` are Godot's own. They're here so that every build gives the same result. After adding a file, open a project that uses the folder in Godot once and copy the new ones over.

**Which versions fit together:** A room can be shown inside another when the first number of their versions is the same and the other's second number is at least as high: update the mall's kit before a room's.

## The cursor

There is always exactly one mode, and it alone decides who has the mouse.

| Mode | Mouse | What the visitor sees |
|---|---|---|
| look | turns the view | crosshair |
| free | free; keys still walk | "Click to look around", in large letters |
| menu | free | the Esc menu |
| panel | free | information about a game |
| opening | free | a loading screen |
| game | the game's own business | the game, with a bar at the top |

Browsers let go of the mouse on Esc and when the window changes, and refuse it for about a second after Esc. So "look" begins only when the browser reports the capture and ends the moment it reports the release, whatever the cause. A click during that second is remembered and tried again. If the mouse was lost without anyone asking for it (another window took over), the next walking key takes it back too.

- **Esc** opens the menu in a room. In a game it belongs to the game.
- **F8** leaves a game, and so does the bar at the top. The bar shows for six seconds and then steps aside, so that nothing of the game lies under it. The mouse at the top edge or Esc bring it back, and so does a game that lets go of the mouse. With touch a small button stays, as there is no F8.
- **The browser's own keys** (F5, F11, F12, and anything with Ctrl, Alt or Cmd) stay the browser's, also while a room holds the mouse.
- **A click never opens anything.** It only takes the mouse.
- **"Back to the mall"** is in the corner, in the menu and on the bar whenever you are somewhere else.

`node tests/cursor.mjs <room> <screen that captures the mouse> <screen that doesn't>` walks through 41 changes between these.

## Using things

- **Sitting:** `host.add_seat(node, [places on the seat], { both_sides, title })`. Only the eyes sit down, so nobody gets stuck. Walking, jumping or E stands up.
- **Carrying:** `host.take({ node, kind, title, verb, act, pose, size })` puts one thing into the visitor's hand. E uses it, Q puts it back, and so does E at its place. Any target can accept it with `takes: [kind]`, `take_verb` and `take_act`; `host.let_go()` hands it over. `host.play_held({ id }, face, size)` opens a station's page on it, and `js.save(id)` gives the visitor the `file` of a station. It stays in the hand from room to room.
- **What E does:** first a target that accepts what you carry, then what you look at, then the thing in your hand, then standing up. On a phone the button follows the same order.
- **Lamps:** `Build.relight(node, "glow_a", on)`. **Noises:** `host.sound("ding", node)`; they are made in `sounds.gd` and silent when the music is off.

## For a game

A game needs to know nothing. It gets its own saves, a loading screen, F8, and a working Quit button. If it wants more, `window.roomkit` offers:

```js
if (window.roomkit) {
  roomkit.progress(0.4, 'Building the level');  // the loading screen then waits for ready() or error()
  roomkit.ready();
  roomkit.error('No sound device');             // shows "This game didn't start" with a way back
  roomkit.leave();
}
```

## For a room

If the page shows something else over the room, such as a viewer of its own, `const back = kit.outside()` hands it the mouse and stops drawing the room; `back()` returns.

A zone is a Node3D script with `build(host, data)`, `inside(point)`, `mood()` and `watch(point, here)`, as described at the top of `host.gd`. It adds what can be used with `host.add_target({ … })`. Flat things such as pictures should say their `size`: then only the one under the crosshair counts, however close another is. `host.tell(text)` shows a short message that goes away by itself. A site offers a zone to others with a `room.json` naming its pack, script and data; the mall fetches that while people walk. `packBytes` in it lets the doorway show how far the download is.
