extends RefCounted
## Room kit: models, materials, lettering and things you can't walk through.
## Models carry no colours of their own, only material names. A room gives its colours in `tint`.

const COLORS := {"cream": "f6ead7", "white": "fffaf1", "teal": "0f7f86", "coral": "e2608f", "brass": "d9a441", "plum": "2d2438", "walnut": "5a3320",
	"leaf": "3f8f5b", "terracotta": "c96b45", "metal": "9aa0ab", "dark": "17131f", "glow_a": "ffd9a0", "glow_b": "9fe8ff", "glow_c": "ffd27a", "green": "1f6b4a",
	"main": "0f7f86", "accent": "e2608f", "book_1": "9c3d38", "book_2": "3d6b4a", "book_3": "34507e", "book_4": "c08a35", "book_5": "e6d6b4"}
static var _mats := {}

static func mat(n: String, tint := {}) -> Material:
	n = n.get_slice(".", 0); var hex := str(tint.get(n, COLORS.get(n, "cccccc"))).trim_prefix("#"); var key := n + hex
	if _mats.has(key): return _mats[key]
	var s := StandardMaterial3D.new(); var c := Color.html(hex); s.albedo_color = c; s.roughness = 0.7; s.cull_mode = BaseMaterial3D.CULL_DISABLED     # some flat details face away
	if n.begins_with("glow"): s.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; s.albedo_color = c * 1.1; s.disable_fog = true
	elif n == "glass": s.albedo_color = Color(0.86, 0.95, 1.0, 0.13); s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; s.roughness = 0.05; s.metallic_specular = 0.9
	elif n == "brass": s.metallic = 0.6; s.roughness = 0.35
	elif n == "metal": s.metallic = 0.5; s.roughness = 0.4
	_mats[key] = s
	return s

## Loads res://…/name.glb. While a model doesn't exist yet, a plain box of the given size stands in.
static func piece(path: String, tint := {}, stand_in := Vector3.ONE) -> Node3D:
	if not ResourceLoader.exists(path): var h := Node3D.new(); h.add_child(box(Vector3(0, stand_in.y * 0.5, 0), stand_in, "cream")); return h
	var root: Node3D = (load(path) as PackedScene).instantiate(); dress(root, tint); return root

static func dress(root: Node3D, tint: Dictionary) -> void:
	for m: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for i in m.mesh.get_surface_count():
			var src := m.mesh.surface_get_material(i); m.set_surface_override_material(i, mat(src.resource_name if src else "cream", tint))

static func mesh_of(path: String, tint := {}) -> Mesh:
	if not ResourceLoader.exists(path): var b := BoxMesh.new(); b.size = Vector3(0.95, 0.1, 0.4); b.material = mat("metal"); return b
	var root := (load(path) as PackedScene).instantiate(); var mesh: Mesh = (root.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh.duplicate()
	for i in mesh.get_surface_count(): var src := mesh.surface_get_material(i); mesh.surface_set_material(i, mat(src.resource_name if src else "cream", tint))
	root.free(); return mesh

## Says that something moves, changes colour, is carried or goes away, so it is never joined with the fixed parts around it (join.gd).
static func moves(n: Node) -> Node:
	if n: n.set_meta("moves", true)
	return n

static func label(t: String, f: Font, max_w: float, max_h: float, c: Color, glow := 1.0) -> Label3D:
	var l := Label3D.new(); l.text = t; l.font = f; l.font_size = 96; l.outline_size = 0; l.double_sided = false; l.modulate = Color(c.r * glow, c.g * glow, c.b * glow, 1.0)
	var s := f.get_multiline_string_size(t, HORIZONTAL_ALIGNMENT_CENTER, -1, 96); l.pixel_size = minf(max_w / maxf(s.x, 1.0), max_h / maxf(s.y, 1.0)); return l

static func box(p: Vector3, s: Vector3, n: String, tint := {}) -> MeshInstance3D:
	var m := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = s; m.mesh = b; m.position = p; m.material_override = mat(n, tint); return m

## Something solid but unseen. The models are only looked at; these are what you bump into and stand on.
static func solid(parent: Node3D, p: Vector3, size: Vector3, turn := Vector3.ZERO) -> StaticBody3D:
	var b := StaticBody3D.new(); var c := CollisionShape3D.new(); var s := BoxShape3D.new(); s.size = size; c.shape = s; b.add_child(c); b.position = p; b.rotation = turn; parent.add_child(b); return b

## What stops you at a railing, along its foot: `size.x` by `size.z`. It is lower than what one sees: whoever walks into it is stopped,
## whoever jumps gets over it, and lands on the floor below.
const RAIL := 0.6
static func rail(parent: Node3D, p: Vector3, size: Vector2) -> StaticBody3D: return solid(parent, p + Vector3(0, RAIL * 0.5, 0), Vector3(size.x, RAIL, size.y))

static func post(parent: Node3D, p: Vector3, radius: float, height: float) -> StaticBody3D:
	var b := StaticBody3D.new(); var c := CollisionShape3D.new(); var s := CylinderShape3D.new(); s.radius = radius; s.height = height; c.shape = s; c.position.y = height * 0.5; b.add_child(c); b.position = p; parent.add_child(b); return b

## Switches a lamp: every part of `root` made of this material (such as glow_a) shines, or is only a dull glass. Nothing else changes.
static func relight(root: Node3D, n: String, on: bool, tint := {}) -> void:
	for m: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for i in m.mesh.get_surface_count():
			var src := m.mesh.surface_get_material(i); if src == null or src.resource_name.get_slice(".", 0) != n: continue
			m.set_surface_override_material(i, mat(n, tint) if on else mat("off_" + n, {"off_" + n: Color.html(str(tint.get(n, COLORS.get(n, "cccccc")))).darkened(0.72).to_html(false)}))

## A soft dark patch under furniture: much cheaper than real shadows.
static func shade(parent: Node3D, p: Vector3, size: Vector2, dark := 0.55) -> void:
	var m := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = size * 1.5; m.mesh = pm; m.position = p + Vector3(0, 0.01, 0); var key := "shade%.2f" % dark
	if not _mats.has(key):
		var s := StandardMaterial3D.new(); s.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; s.disable_fog = true
		var g := Gradient.new(); g.set_color(0, Color(0.08, 0.04, 0.08, dark)); g.set_color(1, Color(0.08, 0.04, 0.08, 0)); g.set_offset(0, 0.45)
		var t := GradientTexture2D.new(); t.gradient = g; t.fill = GradientTexture2D.FILL_RADIAL; t.fill_from = Vector2(0.5, 0.5); t.fill_to = Vector2(1, 0.5); t.width = 64; t.height = 64; s.albedo_texture = t; _mats[key] = s
	m.material_override = _mats[key]; parent.add_child(m)

## Loads a picture from this site onto a material, when it arrives.
static func picture(owner_: Node, url: String, then: Callable) -> void:
	var r := HTTPRequest.new(); r.accept_gzip = false; r.download_chunk_size = 1 << 23; owner_.add_child(r)      # the browser has unpacked it already
	r.request_completed.connect(func(_a: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		var img := Image.new(); var ok := FAILED; var u := url.get_slice("?", 0)
		if code == 200: ok = img.load_webp_from_buffer(body) if u.ends_with("webp") else img.load_png_from_buffer(body) if u.ends_with("png") else img.load_jpg_from_buffer(body)
		if ok == OK: img.generate_mipmaps(); then.call(ImageTexture.create_from_image(img))
		r.queue_free())
	r.request(url)
