extends Node3D
## Room kit: runs one or more rooms (zones) with one walker, one prompt and one cursor. The page (kit.js) owns the cursor.
##
## A zone is a Node3D script with any of these:
##   build(host, data: Dictionary)     put everything in place, once
##   inside(p: Vector3) -> bool        is this point in the zone (p in the zone's own space)
##   mood() -> Dictionary              the light in there, see MOOD
##   watch(p: Vector3, here: bool)     every frame: where the walker is, in the zone's space
##   pressed(key: int)                 any other key, while walking
##   chosen(id: String)                something was picked from the list js.choose() showed
## and it calls host.add_target({...}) for everything one can use:
##   node, at (Vector3 in the node's space), reach, title, text, verb, act: Callable, info: Callable (optional), warm: Callable (optional),
##   front: true if it only counts for someone standing on its +Z side (optional)
##   size: Vector2, for flat things like pictures (optional): counts only when the crosshair is on it, and then before all else
##   aim: how exactly one must look at it, 0 to 1 (optional; small things and seats: 0.9)
##   takes: Array of kinds, take_verb, take_act: Callable (optional): what it does with something you carry, see take()
##   empty_hand: true if it is only for someone who carries nothing (optional), such as a book on its shelf
## Also for zones: add_seat() for anything to sit on, take() to put something into the visitor's hand, sound() for small noises.

const Build := preload("res://kit/build.gd")
const Walker := preload("res://kit/walker.gd")
const Sounds := preload("res://kit/sounds.gd")
const MOOD := {"sky": Color(0.1, 0.1, 0.15), "ambient": Color.WHITE, "energy": 0.7, "fog": Color.BLACK, "fog_density": 0.0, "sun": 0.0, "fill": 0.0}

var js: JavaScriptObject
var data: Dictionary = {}
var walker: CharacterBody3D
var zones: Array[Node3D] = []
var here: Node3D = null
var targets: Array[Dictionary] = []
var target := {}
var mode := "free"
var waiting := false
var note := ""                      # shown under the prompt when there is nothing to use
var told := ""                      # a short message that goes away by itself, see tell()
var _told_until := 0
var _told_at := 0
var env: Environment
var sun: DirectionalLight3D
var fill: DirectionalLight3D
var mood := MOOD.duplicate()
var glide: Tween
var busy := false                   # the camera is being moved for the player
var home: Transform3D
var home_spot := Transform3D.IDENTITY
var station := {}
var held := {}                      # what the visitor carries, see take()
var looked := 0.0
var _cbs: Array = []
var _said := ""
var _hint: Label
var _sub: Label
var _cross: Label
var _shade: ColorRect

func _ready() -> void:
	js = JavaScriptBridge.get_interface("room") if OS.has_feature("web") else null
	var parsed: Variant = JSON.parse_string(str(js.text)) if js else {}
	if parsed is Dictionary: data = parsed
	_light(); _hud()
	walker = Walker.new(); walker.host = self; add_child(walker)
	if js:
		for pair: Array in [["onMode", _on_mode], ["onLeft", _on_left], ["onCovered", _on_covered], ["onUse", _on_use], ["onJump", _on_jump], ["onPack", _on_pack], ["onLoading", _on_loading], ["onChosen", _on_chosen], ["onHome", _on_home], ["onTest", _on_test]]:
			var cb := JavaScriptBridge.create_callback(pair[1]); _cbs.append(cb); js[pair[0]] = cb
	start()
	if js: js.ready()

## The project's own main script extends this and puts its first zones here.
func start() -> void: pass

func add_zone(z: Node3D, at: Transform3D, zone_data: Dictionary) -> void:
	z.transform = at; add_child(z); zones.append(z)
	if z.has_method("build"): z.build(self, zone_data)

func add_target(t: Dictionary) -> void: targets.append(t)

# ---------------------------------------------------------------- light

func _light() -> void:
	env = Environment.new(); env.background_mode = Environment.BG_COLOR; env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC; env.tonemap_white = 1.6; env.fog_enabled = true
	env.glow_enabled = true; env.glow_intensity = 0.5; env.glow_bloom = 0.04; env.glow_hdr_threshold = 1.0
	var w := WorldEnvironment.new(); w.environment = env; add_child(w)
	sun = DirectionalLight3D.new(); sun.rotation = Vector3(-0.95, 0.6, 0); sun.light_color = Color.html("ffd9a8"); sun.light_specular = 0.15; sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY; add_child(sun)
	fill = DirectionalLight3D.new(); fill.rotation = Vector3(-0.5, -2.4, 0); fill.light_color = Color.html("a8c4ff"); fill.light_specular = 0.1; fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY; add_child(fill)
	_show_mood()

func _show_mood() -> void:
	env.background_color = mood.sky; env.ambient_light_color = mood.ambient; env.ambient_light_energy = mood.energy; env.fog_light_color = mood.fog; env.fog_density = mood.fog_density
	sun.light_energy = mood.sun; fill.light_energy = mood.fill

func _blend_mood(dt: float) -> void:
	var goal := MOOD.duplicate()
	if here and here.has_method("mood"): goal.merge(here.mood(), true)
	if goal == mood: return
	var k := 1.0 - exp(-dt * 3.5)
	for n: String in goal: mood[n] = lerp(mood[n], goal[n], k)
	if absf(mood.energy - goal.energy) < 0.002: mood = goal
	_show_mood()

# ---------------------------------------------------------------- the prompt

func _hud() -> void:
	var layer := CanvasLayer.new(); add_child(layer); var root := Control.new(); root.set_anchors_preset(Control.PRESET_FULL_RECT); root.mouse_filter = Control.MOUSE_FILTER_IGNORE; layer.add_child(root)
	var box := VBoxContainer.new(); box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE); box.grow_vertical = Control.GROW_DIRECTION_BEGIN; box.offset_bottom = -28; box.mouse_filter = Control.MOUSE_FILTER_IGNORE; root.add_child(box)
	_hint = _text(30); _hint.add_theme_font_override("font", preload("res://kit/fonts/Righteous-Regular.ttf")); box.add_child(_hint); _sub = _text(18); box.add_child(_sub)
	_cross = _text(22); _cross.text = "+"; _cross.set_anchors_and_offsets_preset(Control.PRESET_CENTER); root.add_child(_cross); _cross.visible = false
	_shade = ColorRect.new(); _shade.color = Color(0, 0, 0, 0); _shade.set_anchors_preset(Control.PRESET_FULL_RECT); _shade.mouse_filter = Control.MOUSE_FILTER_IGNORE; root.add_child(_shade)

func _text(size: int) -> Label:
	var l := Label.new(); l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l.mouse_filter = Control.MOUSE_FILTER_IGNORE; l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var k: float = clampf(float(js.density), 1.0, 3.0) if js else 1.0          # sharp screens have more, smaller pixels
	l.add_theme_font_size_override("font_size", int(size * k * (0.82 if js and bool(js.touch) else 1.0))); l.add_theme_color_override("font_color", Color.html("fffaf1")); l.add_theme_color_override("font_outline_color", Color(0.09, 0.05, 0.13)); l.add_theme_constant_override("outline_size", int(10 * k)); return l

## Shows a short message for a moment, also while there is something to use. Afterwards everything is as before.
func tell(text: String, secs := 4.0) -> void: told = text; _told_at = Time.get_ticks_msec(); _told_until = Time.get_ticks_msec() + int(secs * 1000.0); say()

func say() -> void:
	var on := (mode == "look" or mode == "free") and not busy; var tap := js != null and bool(js.touch)
	_cross.visible = mode == "look" and not busy
	_hint.text = ""; _sub.text = ""
	var o := offer(); var keys: PackedStringArray = []
	if o.verb != "" and not tap: keys.append("E  " + o.verb)
	if not target.is_empty() and target.get("info") and not tap: keys.append("I  About it")
	if not held.is_empty() and not tap and held.get("away", "put it back") != o.verb: keys.append("Q  " + held.get("away", "put it back"))      # not when E says the same
	if on and not target.is_empty():
		_hint.text = target.title; _sub.text = "\n".join([told if told != "" else str(target.get("text", "")), "      ".join(keys)]).strip_edges()
	elif on and (not held.is_empty() or walker.seated()): _sub.text = "\n".join([told, "      ".join(keys)]).strip_edges()
	elif on and told != "": _sub.text = told
	elif on and note != "": _sub.text = note
	elif on and mode == "free" and not tap: _sub.text = "WASD to walk, Space to jump, Esc for the menu"      # the page itself says "Click to look around"
	if js: js.prompt(str(o.verb).capitalize() if on else "")

func _pick() -> void:
	var cam: Camera3D = walker.cam; var fwd := -cam.global_basis.z; var best := 0.0; var hit := {}
	for t in targets:
		if not is_instance_valid(t.node) or not (t.node as Node3D).is_visible_in_tree() or walker.cam.is_ancestor_of(t.node) or (t.get("seat", false) and walker.seated()) or (t.get("empty_hand", false) and not held.is_empty()): continue
		if t.has("size"):
			var a := _aimed(t, cam.global_position, fwd)
			if a > maxf(best, 0.62): best = a; hit = t
			continue
		var to: Vector3 = (t.node as Node3D).to_global(t.at) - cam.global_position; var d := to.length()
		var in_it: bool = d < float(t.get("around", 0.0))        # you are inside it: it counts whichever way you look
		if d > t.reach and not in_it: continue
		if t.get("front", false) and (t.node as Node3D).to_local(cam.global_position).z < t.at.z: continue
		var s := maxf(fwd.dot(to / maxf(d, 0.01)) - d * 0.03, 0.7 if in_it else 0.0)
		if t.has("aim"):
			if fwd.dot(to / maxf(d, 0.01)) < t.aim: continue
			s -= 0.12 if t.get("seat", false) else 0.0
		if s > maxf(best, 0.62): best = s; hit = t
	var sig := str(hit.get("id", "")) + str(hit.get("verb", "")) + str(hit.get("text", "")) + str(held.get("id", "")) + str(held.get("verb", "")) + str(walker.seated())
	if not is_same(hit, target):
		looked = 0.0
		if told != "" and not hit.is_empty() and Time.get_ticks_msec() - _told_at > 700: told = ""      # it was about the last thing
	target = hit
	if sig != _said: _said = sig; say()

## Is the crosshair on this flat thing? 0 if not, or if a wall is in between. More than any other kind of target if so:
## right on it beats just beside its edge, and then the nearer one wins.
func _aimed(t: Dictionary, from: Vector3, fwd: Vector3) -> float:
	var back := (t.node as Node3D).global_transform.affine_inverse(); var p: Vector3 = back * from - t.at; var dir := back.basis * fwd
	if p.z <= 0.0 or dir.z > -0.02: return 0.0
	var d := -p.z / dir.z; var on := (p + dir * d).abs(); var half: Vector2 = t.size * 0.5
	if d > t.reach or on.x > half.x + 0.1 or on.y > half.y + 0.1: return 0.0
	if d > 0.4:
		var q := PhysicsRayQueryParameters3D.create(from, from + fwd * (d - 0.2)); q.exclude = [walker.get_rid()]
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty(): return 0.0
	return (3.0 if on.x <= half.x and on.y <= half.y else 2.0) - d * 0.01

func _process(dt: float) -> void:
	if told != "" and Time.get_ticks_msec() > _told_until: told = ""; say()
	var p := walker.global_position; var now: Node3D = null
	for z in zones:
		var local := z.global_transform.affine_inverse() * p; var is_in: bool = z.has_method("inside") and z.inside(local)
		if is_in: now = z
		if z.has_method("watch"): z.watch(local, is_in)
	if held.has("took") and p.distance_to(held.took) > 1.2:
		held.erase("took"); for t in targets: if t.node == held.spot: t.reach = 2.4
	if now and now != here:
		here = now
		if js: js.entered(str(now.name))
	_blend_mood(dt)
	if busy or not (mode == "look" or mode == "free"): return
	_pick()
	if not target.is_empty(): looked += dt
	if looked > 0.4 and target.has("warm"): looked = -INF; target.warm.call()

func use() -> void:
	_pick()                         # you may have moved since the last look
	var o := offer(); if o.has("act") and not busy: (o.act as Callable).call()

## What E does at this moment: something that wants what you carry comes first, then whatever you look at, then the thing in your hand, then standing up.
func offer() -> Dictionary:
	if not target.is_empty():
		if not held.is_empty() and str(held.get("kind", "")) in target.get("takes", []): return {"verb": str(target.take_verb), "act": target.take_act}
		if target.get("verb", "") != "": return {"verb": str(target.verb), "act": target.get("act", func() -> void: pass)}
	if held.get("verb", "") != "": return {"verb": str(held.verb), "act": held.act}
	return {"verb": "stand up", "act": stand} if walker.seated() else {"verb": ""}

func info() -> void:
	_pick()
	if not target.is_empty() and target.get("info") and not busy: (target.info as Callable).call()

func _unhandled_input(ev: InputEvent) -> void:
	if busy or not (mode == "look" or mode == "free") or not (ev is InputEventKey) or not ev.pressed or ev.echo: return
	match ev.physical_keycode:         # clicks never use anything: a click only takes the cursor for looking around
		KEY_E: use()
		KEY_I: info()
		KEY_Q when not held.is_empty(): put_back()
		_:
			if here and here.has_method("pressed"): here.pressed(ev.physical_keycode)

# ---------------------------------------------------------------- playing on a screen

## `screen` is a node whose +Z faces the player; `size` is the picture on it, in metres.
func play(s: Dictionary, screen: Node3D, size: Vector2) -> void:
	if busy or js == null: return
	if not held.is_empty(): held.node.visible = false
	busy = true; home = walker.cam.global_transform; station = {"node": screen, "size": size}; say(); js.prepare(s.id)
	var view := get_viewport().get_visible_rect().size; var tall := tan(deg_to_rad(walker.cam.fov * 0.5))
	var dist := maxf(size.y * 0.5 / tall / 0.78, size.x * 0.5 / (tall * view.x / view.y) / 0.88)
	var at := screen.global_transform.orthonormalized(); fly(Transform3D(at.basis, at.origin + at.basis.z * dist), 0.85, _arrived)

func fly(goal: Transform3D, secs: float, then: Callable) -> void:
	busy = true; var cam: Camera3D = walker.cam; var from := cam.global_transform; if glide: glide.kill()
	glide = create_tween(); glide.set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_CUBIC)
	glide.tween_method(func(k: float) -> void: cam.global_transform = from.interpolate_with(goal, k), 0.0, 1.0, secs); glide.tween_callback(then)

func _arrived() -> void:
	var a := Vector2(INF, INF); var b := -a; var n: Node3D = station.node; var h: Vector2 = station.size * 0.5
	for c: Vector2 in [Vector2(-h.x, -h.y), Vector2(h.x, -h.y), h, Vector2(-h.x, h.y)]: var s: Vector2 = walker.cam.unproject_position(n.global_transform.orthonormalized() * Vector3(c.x, c.y, 0)); a = a.min(s); b = b.max(s)
	var v := get_viewport().get_visible_rect().size; js.open(a.x / v.x, a.y / v.y, (b.x - a.x) / v.x, (b.y - a.y) / v.y)

func _on_covered(_a: Array) -> void: RenderingServer.render_loop_enabled = false; Engine.max_fps = 5      # the game fills the page

func _on_left(_a: Array) -> void:
	RenderingServer.render_loop_enabled = true; Engine.max_fps = 0
	if station.is_empty(): return
	if not held.is_empty(): held.node.visible = true; if held.has("low"): create_tween().tween_property(held.node, "transform", held.low, 0.5).set_trans(Tween.TRANS_CUBIC)
	held.erase("low"); station = {}; fly(home, 0.6, func() -> void: busy = false; walker.settle(); say())

# ---------------------------------------------------------------- sitting

## Something to sit on. `spots` are places on the seat, in the node's space; one sits on the nearest and looks along the node's +Z.
## opts: both_sides (no back: one looks to the side one came from), title, reach, tilt (how far the head is bent, in radians)
func add_seat(node: Node3D, spots: Array, opts := {}) -> void:
	var mid := Vector3.ZERO; for s: Vector3 in spots: mid += s / spots.size()
	var t := {"id": "seat:%d" % targets.size(), "node": node, "at": mid, "reach": opts.get("reach", 2.5), "aim": opts.get("aim", 0.86), "seat": true, "title": opts.get("title", "Bench"), "text": "", "verb": "sit down"}
	t["act"] = func() -> void:
		var me := node.to_local(walker.global_position); var best: Vector3 = spots[0]; for s: Vector3 in spots: if s.distance_to(me) < best.distance_to(me): best = s
		var way := -1.0 if opts.get("both_sides", false) and me.z < 0.0 else 1.0; var look := node.global_basis.orthonormalized() * Vector3(0, 0, way); sit(node.to_global(best) + Vector3(0, 0.75, 0) + look * 0.08, atan2(-look.x, -look.z), opts.get("tilt", -0.06))
	add_target(t)

## Only the eyes sit down; the body waits where it stood, so nobody can end up inside a table. Walking, jumping or E stands up again.
func sit(eye: Vector3, yaw: float, pitch := 0.0) -> void:
	if busy: return
	say(); fly(Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0)), eye), 0.7, func() -> void: walker.seat = eye; walker.yaw = yaw; walker.pitch = pitch; busy = false; say())

func stand() -> void:
	if busy or not walker.seated(): return
	walker.seat = null; fly(Transform3D(Basis.from_euler(Vector3(walker.pitch, walker.yaw, 0)), walker.global_position + Vector3(0, walker.EYE, 0)), 0.45, func() -> void: busy = false; walker.settle(); say())

# ---------------------------------------------------------------- carrying one thing

## Opens a station's page on the thing in the hand, such as a book: it comes up before the eyes, and goes down again afterwards.
func play_held(s: Dictionary, face: Node3D, size: Vector2) -> void:
	if busy or js == null or held.is_empty(): return
	busy = true; home = walker.cam.global_transform; station = {"node": face, "size": size}; say(); js.prepare(s.id)
	var n: Node3D = held.node; held["low"] = n.transform; var view := get_viewport().get_visible_rect().size; var tall := tan(deg_to_rad(walker.cam.fov * 0.5)); var dist := maxf(size.y * 0.5 / tall / 0.78, size.x * 0.5 / (tall * view.x / view.y) / 0.88)
	var inner := (n.global_transform.orthonormalized().affine_inverse() * face.global_transform.orthonormalized()); inner.origin /= n.scale.x      # where the page is on the thing
	var t := create_tween(); t.tween_property(n, "transform", Transform3D(Basis.IDENTITY, Vector3(0, 0, -dist)) * inner.affine_inverse(), 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT); t.tween_callback(_arrived)


## Puts something into the visitor's hand. `thing`: node; kind (for what `takes` it); title; verb and act (what E does with it, optional);
## pose: Transform3D in front of the eyes and size: how large it is drawn there (it is held close, so that it never pokes into a wall);
## back: false if it has no place to go back to; away: what Q says; gone: Callable, when it was put back.
func take(thing: Dictionary) -> bool:
	if not held.is_empty(): tell("Your hands are full. Press Q first." if not (js and bool(js.touch)) else "Your hands are full."); return false
	var n: Node3D = thing.node; held = thing; held["id"] = str(thing.get("id", thing.get("kind", ""))); held["from"] = n.get_parent(); held["was"] = n.transform
	if thing.get("back", true):
		var spot := Node3D.new(); held.from.add_child(spot); spot.transform = Transform3D(Basis.IDENTITY, n.position); held["spot"] = spot
		held["took"] = walker.global_position      # its place takes it back once you have been away, so that E can use it at once
		add_target({"id": "home:" + held.id, "node": spot, "at": thing.get("grip", Vector3.ZERO), "reach": 0.0, "aim": 0.9, "title": str(thing.get("title", "")), "text": "", "verb": "", "takes": [thing.kind], "take_verb": "put it back", "take_act": put_back})
	n.reparent(walker.cam, true); var pose: Transform3D = thing.get("pose", Transform3D(Basis.IDENTITY, Vector3(0.17, -0.16, -0.36))); var size: float = thing.get("size", 0.4)
	create_tween().tween_property(n, "transform", pose.scaled_local(Vector3.ONE * size), 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT); say(); return true

## Takes the thing out of the hand and gives it to whoever asked: they decide what happens to it.
func let_go() -> Node3D:
	if held.is_empty(): return null
	var n: Node3D = held.node; var spot: Variant = held.get("spot"); held = {}; targets = targets.filter(func(t: Dictionary) -> bool: return t.node != spot); if spot: spot.queue_free()
	say(); return n

func put_back() -> void:
	if held.is_empty(): return
	var h := held; var n := let_go(); n.visible = true
	if h.has("fold"): h.fold.call()
	if not is_instance_valid(h.from): n.queue_free(); return
	n.reparent(h.from, true); var t := create_tween(); t.tween_property(n, "transform", h.was, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if h.has("gone"): t.tween_callback(h.gone)

## Throws the thing in the hand to a place (a bin). `spent` of the thing then says where it goes; without one it is gone.
func discard(to: Vector3) -> void:
	var h := held; var n := let_go(); if n == null: return
	n.reparent(self, true); var t := create_tween(); t.tween_property(n, "global_position", to, 0.35).set_trans(Tween.TRANS_QUAD); t.tween_callback(func() -> void: if h.has("spent"): h.spent.call(n) else: n.queue_free())

## A small noise at a place: ding, clunk, splash, puff, bite, sip, swish, thud, win. See sounds.gd.
func sound(what: String, at: Node3D, loud := -8.0) -> void:
	if js and bool(js.quiet): return
	var p := AudioStreamPlayer3D.new(); p.stream = Sounds.make(what); p.volume_db = loud; p.max_distance = 25.0; at.add_child(p); p.play(); p.finished.connect(p.queue_free)

# ---------------------------------------------------------------- from the page

func _on_mode(a: Array) -> void: mode = str(a[0]); waiting = bool(a[1]); walker.still(); say()
func _on_use(_a: Array) -> void: use()
func _on_jump(_a: Array) -> void: walker.jump()
## Straight back to the first room, without loading a page.
func _on_home(_a: Array) -> void: blink(func() -> void: walker.place(home_spot.origin, home_spot.basis.get_euler().y))

func blink(then: Callable) -> void:
	if glide: glide.kill()          # going somewhere else wins over any camera move still running
	station = {}
	busy = true; say(); _shade.color = Color(mood.sky.r, mood.sky.g, mood.sky.b, 0); var t := create_tween(); t.tween_property(_shade, "color:a", 1.0, 0.22); t.tween_callback(then); t.tween_interval(0.08); t.tween_property(_shade, "color:a", 0.0, 0.3); t.tween_callback(func() -> void: busy = false; say())

func _on_pack(a: Array) -> void: pack_arrived(str(a[0]), str(a[1]), str(a[2]))
func pack_arrived(_name: String, _path: String, _text: String) -> void: pass
func _on_chosen(a: Array) -> void:
	if here and here.has_method("chosen"): here.chosen(str(a[0]))
func _on_loading(a: Array) -> void: pack_loading(str(a[0]), float(a[1]))
## How far another room is: 0 to 1, or -1 when it could not be fetched.
func pack_loading(_name: String, _part: float) -> void: pass

## Puts the walker in front of something, facing it.
func stand_at(id: String, dist := 1.75) -> bool:
	for t in targets:
		if t.get("id", "") != id: continue
		var n: Node3D = t.node; var to := n.to_global(t.at); var p := n.to_global(t.at + Vector3(0, 0, dist)); walker.place(Vector3(p.x, n.global_position.y + 0.05, p.z), atan2(p.x - to.x, p.z - to.z)); return true
	return false

func can_move() -> bool: return not busy and (mode == "look" or mode == "free")

func _on_test(a: Array) -> void:      # used by the tests: put the walker somewhere, or tell what's going on
	if a.size() in [1, 2]: stand_at(str(a[0]), float(a[1]) if a.size() > 1 else 1.75)
	if a.size() == 6: walker.set_physics_process(false); walker.global_position = Vector3(float(a[0]), float(a[1]) - walker.EYE, float(a[2])); walker.reset_physics_interpolation(); walker.seat = Vector3(float(a[0]), float(a[1]), float(a[2])); walker.yaw = float(a[3]); walker.pitch = float(a[4])      # only the eyes, anywhere: for pictures
	elif a.size() >= 4: walker.set_physics_process(true); walker.seat = null; walker.global_position = Vector3(float(a[0]), float(a[1]), float(a[2])); walker.velocity = Vector3.ZERO; walker.yaw = float(a[3]); walker.pitch = float(a[4]) if a.size() > 4 else 0.0
	var p := walker.global_position; js.told(JSON.stringify({"x": p.x, "y": p.y, "z": p.z, "yaw": walker.yaw, "floor": walker.is_on_floor(), "target": target.get("title", ""), "verb": target.get("verb", ""), "busy": busy, "mode": mode, "cross": _cross.visible, "say": _sub.text, "held": str(held.get("id", "")), "seated": walker.seated(), "zone": here.name if here else ""}))
