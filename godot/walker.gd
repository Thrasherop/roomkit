extends CharacterBody3D
## Room kit: the person walking. Jumps, crouches, stands on slopes, and rides anything that moves.
## A floor that carries (an escalator) has the metadata "carry": a velocity in its own space, or, where that differs from place to place,
## a function: (where the feet are, seconds) -> [where the floor takes them in that time, how fast it turns them (radians a second)],
## and with it "height", also a function: (where the feet are) -> how high they stand there. See escalator.gd.

const EYE := 1.62
const HIGH := 1.77                  # the eyes need 14 cm above them, or a jump under a low lintel looks through it (see cam.near)
const LOW := 1.13                    # crouching: as high as this, with the eyes as far below it
const WALK := 3.6
const RUN := 6.2
const CREEP := 1.8
const JUMP := 4.6
const GRAVITY := 12.5

var host: Node3D
var cam: Camera3D
var yaw := 0.0
var pitch := 0.0
var spawn := Vector3(0, 0.1, 0)
var seat: Variant = null              # where the eyes are while sitting; the body waits where it stood
var _eye := EYE                      # smoothed, so steps and landings don't jolt
var _drag := -1
var ridden := false                  # is the floor moving whoever stands on it?
var _want_jump := 0.0
var _spin := 0.0                     # how fast the floor turns whoever stands on it, smoothed
var _last_floor := 0.0
var crouched := false
var _shape: CapsuleShape3D
var _body: CollisionShape3D
var _was := Vector3.ZERO             # where the body stood at the last two steps of the physics. There are 60 of those a second,
var _now := Vector3.ZERO             # and more pictures than that on a fast screen: the eyes glide from one to the other
var test_keys := -1                  # the tests hold keys with this: the same bits as `_keys()`

func _ready() -> void:
	_body = CollisionShape3D.new(); _shape = CapsuleShape3D.new(); _shape.radius = 0.3; _shape.height = HIGH; _body.shape = _shape; _body.position.y = HIGH * 0.5; add_child(_body)
	floor_max_angle = deg_to_rad(46); floor_snap_length = 0.35; floor_constant_speed = true; platform_on_leave = PLATFORM_ON_LEAVE_ADD_VELOCITY
	cam = Camera3D.new(); cam.fov = 68; cam.near = 0.08; cam.far = 110; cam.top_level = true; add_child(cam); cam.make_current()

func seated() -> bool: return seat is Vector3
func still() -> void: velocity.x = 0; velocity.z = 0
func settle() -> void: _eye = eyes(); _was = global_position; _now = global_position; _follow(0.0)
func jump() -> void: _want_jump = 0.12
func eyes() -> float: return EYE if not crouched else LOW - HIGH + EYE

## Down at once. Up again only where there is room to stand; until then one stays low.
func crouch(want: bool) -> void:
	if want == crouched: return
	if not want:
		var q := PhysicsShapeQueryParameters3D.new(); var c := CapsuleShape3D.new(); c.radius = 0.28; c.height = HIGH - 0.03; q.shape = c; q.transform = Transform3D(Basis.IDENTITY, global_position + Vector3(0, HIGH * 0.5 + 0.02, 0)); q.exclude = [get_rid()]; q.collision_mask = collision_mask
		if not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty(): return
	crouched = want; _shape.height = LOW if want else HIGH; _body.position.y = _shape.height * 0.5

## Which keys are down. The page knows (kit.js): there the visitor chooses the keys, and it never misses one being let go.
enum {FORWARD = 1, BACK = 2, LEFT = 4, RIGHT = 8, RUNNING = 16, CROUCH = 32, TURN_LEFT = 64, TURN_RIGHT = 128}
func _keys() -> int:
	if test_keys >= 0: return test_keys
	if host.js: return int(host.js.keys)
	var k := 0; for p: Array in [[KEY_W, FORWARD], [KEY_UP, FORWARD], [KEY_S, BACK], [KEY_DOWN, BACK], [KEY_A, LEFT], [KEY_D, RIGHT], [KEY_SHIFT, RUNNING], [KEY_C, CROUCH], [KEY_LEFT, TURN_LEFT], [KEY_RIGHT, TURN_RIGHT]]: if Input.is_physical_key_pressed(p[0]): k |= p[1]
	return k

func place(p: Vector3, y: float) -> void: seat = null; crouched = false; _shape.height = HIGH; _body.position.y = HIGH * 0.5; global_position = p; spawn = p; yaw = y; pitch = 0.0; velocity = Vector3.ZERO; reset_physics_interpolation(); settle()

func _unhandled_input(ev: InputEvent) -> void:
	if not host.can_move(): return
	if ev is InputEventMouseMotion and host.mode == "look": _turn(ev.relative * 0.0023 * (float(host.js.speed) if host.js else 1.0))
	elif ev is InputEventScreenTouch: _drag = ev.index if ev.pressed and _drag < 0 else -1 if not ev.pressed and ev.index == _drag else _drag
	elif ev is InputEventScreenDrag and ev.index == _drag: _turn(ev.relative * 0.0042)
	elif host.js == null and ev is InputEventKey and ev.pressed and not ev.echo and ev.physical_keycode == KEY_SPACE: jump()

func _turn(d: Vector2) -> void: yaw -= d.x; pitch = clampf(pitch - d.y, -1.4, 1.4)

func _physics_process(dt: float) -> void:
	dt = minf(dt, 0.05); var move := Vector2.ZERO; var keys := _keys() if host.can_move() else 0
	var is_down := func(bit: int) -> float: return 1.0 if keys & bit else 0.0
	if host.can_move():
		move = Vector2(is_down.call(RIGHT) - is_down.call(LEFT), is_down.call(BACK) - is_down.call(FORWARD)); yaw += (is_down.call(TURN_LEFT) - is_down.call(TURN_RIGHT)) * 1.9 * dt
		crouch(keys & CROUCH != 0 and not seated())
		if host.js and bool(host.js.touch): move += Vector2(float(host.js.stickX), float(host.js.stickY))
	if seated():
		if move.length() > 0.3 or _want_jump > 0.0: _want_jump = 0.0; host.stand()
		move = Vector2.ZERO
	var v := Vector3(move.x, 0, move.y).limit_length().rotated(Vector3.UP, yaw) * (CREEP if crouched else RUN if keys & RUNNING else WALK)
	var k := 1.0 - exp(-dt * (14.0 if is_on_floor() else 4.0)); velocity.x = lerpf(velocity.x, v.x, k); velocity.z = lerpf(velocity.z, v.z, k)
	_last_floor = 0.1 if is_on_floor() else _last_floor - dt; _want_jump -= dt
	if _want_jump > 0.0 and _last_floor > 0.0 and host.can_move(): velocity.y = JUMP; _want_jump = 0.0; _last_floor = 0.0
	elif not is_on_floor(): velocity.y -= GRAVITY * dt
	elif velocity.y < 0.0: velocity.y = 0.0
	var carry := _ride(dt); var before := global_position.y
	if carry.y > 0.0 and Vector2(velocity.x, velocity.z).dot(Vector2(carry.x, carry.z)) < 0.0 and velocity.y <= 0.0: carry *= Vector3(1, 0, 1)      # going down against it: its upward push would only lift you off
	velocity += carry; var stairs: Node3D = _under() if ridden and velocity.y <= 0.0 else null; move_and_slide(); velocity.x -= carry.x; velocity.z -= carry.z
	if stairs and stairs.has_meta("height") and is_on_floor(): var y: float = (stairs.get_meta("height") as Callable).call(global_position); if absf(y - global_position.y) < 0.08: global_position.y = y      # its shape is made of flat pieces; the feet follow the true curve
	if is_on_floor() and velocity.y > 0.0 and carry != Vector3.ZERO: velocity.y = 0.0
	if global_position.y < -6.0: place(spawn, yaw)
	_was = _now; _now = global_position; if _was.distance_to(_now) > 1.0: _was = _now      # put somewhere else, not walked
	if is_on_floor() and velocity.y <= 0.0 and stairs == null: _eye += clampf(before - global_position.y, -0.3, 0.3) if absf(before - global_position.y) > 0.06 else 0.0

## A floor whose movement differs from place to place takes the visitor along by itself, exactly on its surface: then walking on it is
## like walking on any slope. The older kind only says its velocity.
func _ride(dt: float) -> Vector3:
	var o := _under(); var turn := 0.0; var out := Vector3.ZERO; ridden = o != null and o.has_meta("carry")
	if ridden:
		var c: Variant = o.get_meta("carry")
		if c is Callable: var r: Array = c.call(global_position, dt); ridden = not (r[0] as Vector3).is_equal_approx(global_position); global_position = r[0]; turn = r[1]
		else: out = o.global_basis.orthonormalized() * (c as Vector3)
	_spin = lerpf(_spin, turn, 1.0 - exp(-dt * 6.0)); yaw += _spin * dt; return out

func _under() -> Node3D:
	if not is_on_floor(): return null
	for i in get_slide_collision_count():
		var c := get_slide_collision(i); var o := c.get_collider() as Node3D
		if o and c.get_normal().y > 0.5 and o.has_meta("carry"): return o
	# Walking downhill one touches the floor only now and then, but stands on it all the same.
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.3, 0), global_position + Vector3(0, -0.45, 0), collision_mask, [get_rid()]); var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.collider as Node3D if not hit.is_empty() else null

func _process(dt: float) -> void:
	if not host.busy: _follow(dt)

func _follow(dt: float) -> void:
	_eye = lerpf(_eye, eyes(), 1.0 - exp(-dt * 12.0)) if dt > 0.0 else eyes()
	var at := _was.lerp(_now, clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)) if dt > 0.0 else global_position
	cam.global_transform = Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0)), seat if seated() else at + Vector3(0, _eye, 0))
