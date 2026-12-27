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

const Build := preload("res://kit/build.gd")
const Walker := preload("res://kit/walker.gd")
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
var env: Environment
var sun: DirectionalLight3D
var fill: DirectionalLight3D
var mood := MOOD.duplicate()
var glide: Tween
var busy := false                   # the camera is being moved for the player
var home: Transform3D
var home_spot := Transform3D.IDENTITY
var station := {}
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
func tell(text: String, secs := 4.0) -> void: told = text; _told_until = Time.get_ticks_msec() + int(secs * 1000.0); say()

func say() -> void:
	var on := (mode == "look" or mode == "free") and not busy; var tap := js != null and bool(js.touch)
	_cross.visible = mode == "look" and not busy
	_hint.text = ""; _sub.text = ""
	if on and not target.is_empty():
		_hint.text = target.title; var keys: PackedStringArray = []
		if target.get("verb", "") != "" and not tap: keys.append("E  " + target.verb)
		if target.get("info") and not tap: keys.append("I  About it")
		_sub.text = "\n".join([told if told != "" else str(target.get("text", "")), "      ".join(keys)]).strip_edges()
	elif on and told != "": _sub.text = told
	elif on and note != "": _sub.text = note
	elif on and mode == "free" and not tap: _sub.text = "WASD to walk, Space to jump, Esc for the menu"      # the page itself says "Click to look around"
	if js: js.prompt(str(target.verb).capitalize() if on and not target.is_empty() and target.get("verb", "") != "" else "")

func _pick() -> void:
	var cam: Camera3D = walker.cam; var fwd := -cam.global_basis.z; var best := 0.0; var hit := {}
	for t in targets:
		if not is_instance_valid(t.node) or not (t.node as Node3D).is_visible_in_tree(): continue
		if t.has("size"):
			var a := _aimed(t, cam.global_position, fwd)
			if a > maxf(best, 0.62): best = a; hit = t
			continue
		var to: Vector3 = (t.node as Node3D).to_global(t.at) - cam.global_position; var d := to.length()
		var in_it: bool = d < float(t.get("around", 0.0))        # you are inside it: it counts whichever way you look
		if d > t.reach and not in_it: continue
		if t.get("front", false) and (t.node as Node3D).to_local(cam.global_position).z < t.at.z: continue
		var s := maxf(fwd.dot(to / maxf(d, 0.01)) - d * 0.03, 0.7 if in_it else 0.0)
		if s > maxf(best, 0.62): best = s; hit = t
	var sig := str(hit.get("id", "")) + str(hit.get("verb", "")) + str(hit.get("text", ""))
	if not is_same(hit, target): looked = 0.0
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
	if not target.is_empty() and target.has("act") and not busy: (target.act as Callable).call()

func info() -> void:
	_pick()
	if not target.is_empty() and target.get("info") and not busy: (target.info as Callable).call()

func _unhandled_input(ev: InputEvent) -> void:
	if busy or not (mode == "look" or mode == "free") or not (ev is InputEventKey) or not ev.pressed or ev.echo: return
	match ev.physical_keycode:         # clicks never use anything: a click only takes the cursor for looking around
		KEY_E: use()
		KEY_I: info()
		_:
			if here and here.has_method("pressed"): here.pressed(ev.physical_keycode)

# ---------------------------------------------------------------- playing on a screen

## `screen` is a node whose +Z faces the player; `size` is the picture on it, in metres.
func play(s: Dictionary, screen: Node3D, size: Vector2) -> void:
	if busy or js == null: return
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
	station = {}; fly(home, 0.6, func() -> void: busy = false; walker.settle(); say())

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
	if a.size() >= 4: walker.global_position = Vector3(float(a[0]), float(a[1]), float(a[2])); walker.velocity = Vector3.ZERO; walker.yaw = float(a[3]); walker.pitch = float(a[4]) if a.size() > 4 else 0.0
	var p := walker.global_position; js.told(JSON.stringify({"x": p.x, "y": p.y, "z": p.z, "yaw": walker.yaw, "floor": walker.is_on_floor(), "target": target.get("title", ""), "verb": target.get("verb", ""), "busy": busy, "mode": mode, "cross": _cross.visible, "say": _sub.text, "zone": here.name if here else ""}))
