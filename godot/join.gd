extends RefCounted
## Room kit: joins the fixed, plain-coloured parts of a room into a few big ones.
## A browser spends more on each thing drawn than on what it looks like, and Safari most of all: a room of 700 parts drawn as 30
## costs a fraction. It also needs one shader where there were many, and shaders are what makes a first visit stutter.
## The parts themselves stay where they are, unseen (their layers are 0), so everything that looks for them still finds them.
##
## Never joined: whatever has the metadata "moves" and everything in it (Build.moves(node)), what is hidden, lettering, pictures,
## glass, and anything with a shader of its own. Mark everything that moves, changes colour, is carried or disappears.
## tests/joined.gd uses everything in every room and fails if something joined turns out to have changed.

static var _solid: ShaderMaterial
static var _shine: ShaderMaterial
static var _read := {}                 # what was read back from the graphics card, by mesh and surface

class Work:
	var root: Node3D; var cell: Vector3; var todo: Array = []; var piles := {}; var parts: Array[MeshInstance3D] = []; var into: Array[MeshInstance3D] = []; var then: Callable; var back: Transform3D

static func begin(root: Node3D, cell: Vector3, then := Callable()) -> Work:
	var w := Work.new(); w.root = root; w.cell = cell; w.then = then; w.back = root.global_transform.affine_inverse(); _gather(root, w, true); return w

static func _gather(n: Node, w: Work, top := false) -> void:
	if n.has_meta("moves") or (not top and (n.has_meta("joins") or (n is Node3D and not (n as Node3D).visible))): return
	if n is MeshInstance3D and n.mesh and n.layers == 1 and n.transparency == 0.0 and n.visibility_range_end == 0.0:
		var kinds: Array = []
		for i in n.mesh.get_surface_count(): kinds.append(_kind(n.get_active_material(i)))
		if not kinds.has(null): w.todo.append([n, kinds])
	for c in n.get_children(): _gather(c, w)

## What this material becomes: [shines, colour, uv, uv2], or null if it can't be joined.
static func _kind(m: Material) -> Variant:
	if not m is StandardMaterial3D: return null
	var s := m as StandardMaterial3D
	if s.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or s.albedo_texture or s.normal_enabled or s.vertex_color_use_as_albedo or s.billboard_mode or s.no_depth_test or s.grow or s.rim_enabled or s.clearcoat_enabled or s.metallic_texture or s.roughness_texture or s.next_pass: return null
	var c := s.albedo_color
	if s.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		if not s.disable_fog: return null
		var much := maxf(1.0, maxf(c.r, maxf(c.g, c.b))); return [true, Color(c.r / much, c.g / much, c.b / much), Vector2(much, 0), Vector2.ZERO]
	if s.disable_fog or maxf(c.r, maxf(c.g, c.b)) > 1.0 or s.emission_texture: return null
	var gives := 0.0
	if s.emission_enabled:
		if s.emission.is_equal_approx(c): gives = s.emission_energy_multiplier
		elif s.emission != Color.BLACK: return null
	return [false, c, Vector2(s.roughness, s.metallic), Vector2(s.metallic_specular, gives)]

## Does some of it, for at most this long. True when there is nothing left to do.
static func step(w: Work, msecs: float) -> bool:
	var until := Time.get_ticks_usec() + int(msecs * 1000.0)
	if not is_instance_valid(w.root): return true
	while not w.todo.is_empty():
		var t: Array = w.todo.pop_back()
		if is_instance_valid(t[0]): _pile(w, t[0], t[1])
		if Time.get_ticks_usec() > until: return false
	while not w.piles.is_empty():
		var k: Variant = w.piles.keys()[0]; _pour(w, w.piles[k]); w.piles.erase(k)
		if Time.get_ticks_usec() > until and not w.piles.is_empty(): return false
	for m in w.parts: if is_instance_valid(m): m.layers = 0
	for m in w.into: m.visible = true
	if w.then.is_valid(): w.then.call()
	return true

static func _pile(w: Work, m: MeshInstance3D, kinds: Array) -> void:
	var at := w.back * m.global_transform; var mid := at * m.mesh.get_aabb().get_center(); var cell := Vector3i((mid / w.cell).floor()); var turn := Transform3D(at.basis.inverse().transposed(), Vector3.ZERO); var mirrored := at.basis.determinant() < 0.0
	for i in kinds.size():
		var a := _arrays(m.mesh, i); if a.is_empty(): return
		var key := [kinds[i][0], cell]; var p: Dictionary = w.piles.get_or_add(key, {"shines": kinds[i][0], "v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "u": PackedVector2Array(), "s": PackedVector2Array(), "i": PackedInt32Array()})
		var base: int = p.v.size(); var n: int = a[0].size(); p.v.append_array(at * (a[0] as PackedVector3Array)); p.n.append_array(turn * (a[1] as PackedVector3Array))
		var c := PackedColorArray(); c.resize(n); c.fill(kinds[i][1]); p.c.append_array(c); var u := PackedVector2Array(); u.resize(n); u.fill(kinds[i][2]); p.u.append_array(u); u.fill(kinds[i][3]); p.s.append_array(u)
		var from: PackedInt32Array = a[2]; var to: PackedInt32Array = p.i; var o := to.size(); to.resize(o + from.size())
		if mirrored: for j in range(0, from.size(), 3): to[o + j] = from[j] + base; to[o + j + 1] = from[j + 2] + base; to[o + j + 2] = from[j + 1] + base
		else: for j in from.size(): to[o + j] = from[j] + base
		p.i = to
	w.parts.append(m)

static func _arrays(mesh: Mesh, i: int) -> Array:
	var key := "%d/%d" % [mesh.get_rid().get_id(), i] if mesh is ArrayMesh else ""
	if key != "" and _read.has(key): return _read[key]
	var a := mesh.surface_get_arrays(i) if mesh is ArrayMesh else (mesh as PrimitiveMesh).get_mesh_arrays(); if a.is_empty() or a[Mesh.ARRAY_NORMAL] == null: return []
	var ix: Variant = a[Mesh.ARRAY_INDEX]; if ix == null: ix = PackedInt32Array(range(a[Mesh.ARRAY_VERTEX].size()))
	var got := [a[Mesh.ARRAY_VERTEX], a[Mesh.ARRAY_NORMAL], ix]
	if key != "": _read[key] = got
	return got

static func _pour(w: Work, p: Dictionary) -> void:
	if _solid == null: _solid = ShaderMaterial.new(); _solid.shader = preload("res://kit/shaders/solid.gdshader"); _shine = ShaderMaterial.new(); _shine.shader = preload("res://kit/shaders/shine.gdshader")
	var a := []; a.resize(Mesh.ARRAY_MAX); a[Mesh.ARRAY_VERTEX] = p.v; a[Mesh.ARRAY_NORMAL] = p.n; a[Mesh.ARRAY_COLOR] = p.c; a[Mesh.ARRAY_TEX_UV] = p.u; a[Mesh.ARRAY_INDEX] = p.i
	if not p.shines: a[Mesh.ARRAY_TEX_UV2] = p.s
	var mesh := ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a); mesh.surface_set_material(0, _shine if p.shines else _solid)
	var m := MeshInstance3D.new(); m.name = "joined"; m.mesh = mesh; m.visible = false; m.set_meta("moves", true); w.root.add_child(m); w.into.append(m)

## Forgets what was read back. Call it when no more rooms are expected.
static func forget() -> void: _read.clear()
