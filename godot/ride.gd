extends Node3D
## Room kit: a pair of escalators between two floors 4.6 m apart. Any room can use it:
##   var r := Ride.new(); add_child(r); r.position = …; r.setup(host)
## Its origin is on the lower floor, in the middle of the edge where you step on. It runs 11.4 m towards -Z and is 3 m wide;
## the upper floor begins at z = -11.4. The right-hand side goes up. Turn it any way you like.
## Models by GPT-6.3 Astra are only looked at; what carries you is built here beside them.

const Build := preload("res://kit/build.gd")
const UP := 4.6
const LONG := 11.4
const WIDE := 3.0
const SPEED := 1.0                   # along the slope
const LIP := 0.008                   # its plates lie this much above the floors they rest on
const STEPS := 28

var host: Node3D
var steps: Array[MultiMesh] = []
var run := 0.0

func setup(h: Node3D, tint := {}) -> void:
	host = h; var body := Build.piece("res://kit/models/escalator.glb", tint, Vector3(WIDE, 1.0, LONG)); body.position = Vector3(0, LIP, 0.006); add_child(body); Build.shade(self, Vector3(0, -LIP, -5.0), Vector2(3.4, 9.0))
	var slope := atan2(UP, 9.0); var length := Vector2(9.0, UP).length()
	for lane in 2:
		var x := 0.75 if lane == 0 else -0.75; var way := -1.0 if lane == 0 else 1.0       # keep right: the right side goes up
		for part: Array in [[Vector3(x, -0.1, -0.6), Vector3(1.0, 0.2, 1.24), 0.0], [Vector3(x, UP * 0.5 - 0.1 / cos(slope), -5.7), Vector3(1.0, 0.2, length + 0.02), slope], [Vector3(x, UP - 0.1, -10.8), Vector3(1.0, 0.2, 1.24), 0.0]]:
			Build.solid(self, part[0], part[1], Vector3(part[2], 0, 0)).set_meta("carry", Vector3(0, 0, way * SPEED))
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = Build.mesh_of("res://kit/models/escalator_step.glb", tint); mm.instance_count = STEPS; var n := MultiMeshInstance3D.new(); n.multimesh = mm; n.position = Vector3(x, LIP * 0.5, 0); n.set_meta("at", _step.bind(lane)); add_child(n); steps.append(mm)
	for x: float in [-1.4, 0.0, 1.4]:
		var w := 0.48 if x == 0.0 else 0.22
		Build.solid(self, Vector3(x, 0.45, -0.6), Vector3(w, 1.0, 1.24)); Build.solid(self, Vector3(x, UP * 0.5 + 0.1, -5.7), Vector3(w, 1.6, length), Vector3(slope, 0, 0)); Build.solid(self, Vector3(x, UP + 0.45, -10.8), Vector3(w, 1.0, 1.24))
	var belly := atan2(4.39, 9.0); Build.solid(self, Vector3(0, 1.855, -5.7) + Vector3(0, cos(belly), sin(belly)) * 0.15, Vector3(3.0, 0.3, Vector2(9.0, 4.39).length()), Vector3(belly, 0, 0)); Build.solid(self, Vector3(0, UP - 0.4, -10.8), Vector3(3.0, 0.3, 1.2))      # its underside stops one where one sees it: nobody gets under the low end

## Walking onto it: a gentle pull to the middle of the lane, so nobody hangs on the end of a railing.
func _physics_process(dt: float) -> void:
	if host == null or not is_visible_in_tree() or not host.can_move(): return
	var p := to_local(host.walker.global_position); var up := p.y > UP * 0.5; var v: float = (global_basis.inverse() * host.walker.velocity).z
	if absf(p.x) > 1.95 or p.y > UP + 1.0 or p.y < -1.0 or (up and (p.z > -10.0 or p.z < -13.0 or v < 0.5)) or (not up and (p.z < -1.2 or p.z > 1.6 or p.y > 0.6 or v > -0.5)): return
	var right := -1.0 if up else 1.0; var lane := right if absf(p.x) < 0.4 else signf(p.x); var off := 0.75 * lane - p.x
	if absf(off) > 0.03: host.walker.global_position += global_basis.x * (clampf(off, -1.0, 1.0) * minf(1.0, dt * 6.0) + signf(off) * minf(absf(off), dt * 0.6))

## A step is 40 cm long and the plates at both ends 42 cm: it begins and ends its way right under them, so nobody sees one come or go.
const HIDDEN := 0.21
func _step(i: int, lane: int) -> Transform3D: var d := minf(HIDDEN + i * 0.4 + (run if lane == 0 else 0.4 - run), LONG - HIDDEN); return Transform3D(Basis.IDENTITY, Vector3(0, clampf((d - 1.2) / 9.0, 0.0, 1.0) * UP, -d))

func _process(dt: float) -> void:
	if not is_visible_in_tree(): return
	run = fposmod(run + dt * SPEED * 0.89, 0.4)
	for lane in steps.size(): for i in STEPS: steps[lane].set_instance_transform(i, _step(i, lane))
