# Room kit

What every 3D room and every game in the mall shares: one cursor, one Esc menu, one loading screen, one way out, one information panel, one volume. Version 1.13.0.

- `web/kit.js` the page's side: cursor, menu, loading, information, sound, touch controls
- `web/room.js` starts a Godot room in a page and connects it; `web/live.js` shows a light game running on a screen
- `web/shaders.js` spares visitors most of the time Godot spends on compiling shaders; every room's page loads it **before** Godot's own script
- `web/game.js` goes into every game's page; `web/kit.css` how it all looks
- `godot/` the room's side: `host.gd` (rooms, prompts, light), `walker.gd` (walking, jumping, crouching, riding), `join.gd` (draws the fixed parts of a room as a few big ones), `build.gd` (models, lettering, solid things), `ride.gd` (a pair of escalators any room can use)

## Using it in a project

It's a package, but not on npm: a project names a release here in its `package.json`, and its `package-lock.json` fixes the exact commit.

```json
"dependencies": { "roomkit": "github:Thrasherop/roomkit#v1.14.0" },
"scripts": { "postinstall": "roomkit", "kit": "roomkit" }
```

- **`npm ci`** fetches it and puts it into `site/kit` and `room/kit`. Both are git-ignored: change the kit here, never there.
- **Moving to another version:** `npm install github:Thrasherop/roomkit#v1.14.0`, then build and check. Each project does that when it's ready.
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

## The keys

The page listens to the keyboard itself, for the whole window, and the walker only asks which keys are down (`room.keys`). Godot can't be relied on for that: it hears nothing while something else has the focus, so a key let go of then stayed down for it. Everything counts as let go when the window loses the focus or something opens.

Visitors choose their own keys in the Esc menu. Two actions can't share one: they change places, and it says so. Keys that belong to the browser are refused, and so are the ones a page names in `roomKeys` because one of its rooms uses them for something of its own. In prompts, write `host.key("use")` instead of "E"; in a page's `keys`, write the name of the action (`['use', 'play, sit, take']`).

| | standard | |
|---|---|---|
| forward, back, left, right | W S A D | the arrow keys always work too |
| run, jump, crouch | Shift, Space, C | |
| use, info | E, I | |
| drop | Q | lets go of what you carry |
| away | G | puts it back, offered only for what has a place to go back to |

`node tests/keys.mjs <room>` lets go of keys in every awkward moment and looks whether one keeps walking.

## Keeping it fast

What makes a room slow in a browser is not what it looks like but how many things are drawn, and what makes it stutter is shaders being compiled when something is first seen. The kit takes care of both:

- **Fixed parts are joined.** After `build()` all plain-coloured parts of a room become a few big ones. So **mark whatever moves, changes colour, is carried or disappears: `Build.moves(node)`**. Forgotten ones are seen twice. A project's test can use everything in a room and look whether a joined part changed, see the mall's `tests/joined.gd`.
- **A piece can have 8 lamps on it at most,** so pieces are 9 m large. A room with few lamps asks for larger ones: `set_meta("joins", Vector3(40, 40, 20))`. The same metadata on a node inside a room joins that node's parts by themselves, for something that is hidden as a whole.
- **A room is shown when it's ready.** `add_zone(room, place, data, then)` joins it and has its shaders made, a little in every frame, and calls `then` when it can be seen.
- **A coarser picture on slow computers.** If a frame takes over 20 ms, the 3D picture gets coarser step by step, as long as that helps. Lettering stays sharp. Screens with twice the pixels (Retina) begin at 70%.

## Using things

- **Sitting:** `host.add_seat(node, [places on the seat], { both_sides, title })`. Only the eyes sit down, so nobody gets stuck. Walking, jumping or E stands up.
- **Carrying:** `host.take({ node, kind, title, verb, act, pose, size })` puts one thing into the visitor's hand. E uses it. What has a place of its own, such as a book, goes back there with G, or with E at that place. What you win or buy has none: say `back: false`, and Q drops it. Any target can accept it with `takes: [kind]`, `take_verb` and `take_act`; `host.let_go()` hands it over. `host.play_held({ id }, face, size)` opens a station's page on it, and `js.save(id)` gives the visitor the `file` of a station. It stays in the hand from room to room.
- **Dropping something:** Q (on a phone a button) lets go of everything without a place of its own: it falls and is gone. A project whose floor keeps things sets `host.drops`, a function that puts down what is held; then Q leaves everything with a `drop`, `{ kind, variant }`, lying there, also what has a place of its own. `host.makers[kind]` makes one like it again, for whoever comes by later.
- **What E does:** first a target that accepts what you carry, then what you look at, then the thing in your hand, then standing up. On a phone the button follows the same order.
- **Floors that carry:** a solid part with the metadata `carry`, a velocity in its own space, takes along whoever stands on it. Where the movement differs from place to place, as on a curved escalator, `carry` is a function instead: `(where the feet are, seconds) -> [where the floor takes them, how fast it turns them]`, and `height`, also a function, says how high they stand there, so that the feet follow the curve and not the flat pieces of its shape. `ride.gd` uses the velocity and needs Godot's own physics: with Jolt it carries too slowly.
- **Railings:** `Build.rail(self, foot, size)`. Who walks into one is stopped, who jumps gets over it.
- **Lamps:** `Build.relight(node, "glow_a", on)`, on a node marked with `Build.moves()`. **Noises:** `host.sound("ding", node)`; they are made in `sounds.gd` and silent when the music is off.

## For a game

When someone leaves a game, the kit calls `window.roomkitSave()` in its page, if there is one, and waits up to 2.5 seconds for the promise it returns. A game that saves only now and then writes down the last score there.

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
