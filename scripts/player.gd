extends CharacterBody3D
## First-person controller with realistic climbing.
##
##   WASD move, Shift sprint, Space jump, mouse look, E interact, Esc frees the mouse.
##
## Climbing only works on things you could actually grab: window sills and lintels, balconies,
## string courses, drainpipes, pilasters, door surrounds, window bars, cathedral stonework.
## Blank wall is not climbable.
##   - Jump (Space) near a hold in front of you to grab it and hang.
##   - While hanging: W/S up and down, A/D shimmy, but only as far as there is a hold under your
##     hands. Space + a direction hops to the next hold in that direction (up to ~3 m away).
##   - W when a ledge, sill or roof edge is within reach pulls you up over it, which is also how
##     you get in through a window.
##   - S + Space (or C) lets go.
## Ladders: look at one and press E. W/S climb, Space leaps off. A shut hatch stops you under it.
##
## Combat: LMB fire, RMB aim, R reload, 1-5 / wheel weapons, Q eat / bandage, V first/third person.
## Health, armour (absorbs damage first) and stamina (sprinting) live in Game; health slowly
## comes back after a few seconds without being hit. Die and you wake up in the safe house.

enum State { WALK, CLIMB, HOP, MANTLE, LADDER }

const WALK_SPEED := 5.0
const SPRINT_SPEED := 9.0
const JUMP_VELOCITY := 5.2
const MOUSE_SENSITIVITY := 0.0025
const CLIMB_SPEED := 2.6
const CLIMB_FAST := 4.0
const SHIMMY_SPEED := 2.2
const LADDER_SPEED := 2.8
const HOLD_DISTANCE := 0.66   # how far the body hangs from the wall (clear of 0.25 m sills, pipes, balconies)
const HOP_MAX := 3.4

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var head: Node3D
var camera: Camera3D
var hud: HUD
var state := State.WALK
## Tests can drive the player: {"fwd": true, "jump": true, ...} (keys: fwd back left right jump sprint drop)
var sim: Dictionary = {}

var _spawn_transform: Transform3D
var _wall_n := Vector3.ZERO
var _plane := 0.0
var _grab_cooldown := 0.0
var _jump_prev := false
var _target: Object = null
var _mantle_t := 0.0
var _mantle_dur1 := 0.3
var _mantle_dur2 := 0.22
var _mantle_from := Vector3.ZERO
var _mantle_via := Vector3.ZERO
var _mantle_to := Vector3.ZERO
var _hop_t := 0.0
var _hop_from := Vector3.ZERO
var _hop_to := Vector3.ZERO
var _hop_n := Vector3.ZERO
var _hop_plane := 0.0
var _ladder: Ladder
var _ladder_y := 0.0

var body: HumanModel
var combat: PlayerCombat
var cam_tp: Camera3D
var spring: SpringArm3D
var third_person := false
var stamina := 100.0
var dead := false
var _exhausted := false
var _since_hit := 99.0
var _death_t := 0.0
var _use_t := 0.0
var _recoil_acc := 0.0


func _ready() -> void:
	add_to_group("player")
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	shape.shape = capsule
	shape.position.y = 0.9
	add_child(shape)

	head = Node3D.new()
	head.position.y = 1.6
	add_child(head)

	camera = Camera3D.new()
	camera.current = true
	camera.fov = 75.0
	camera.far = 600.0
	camera.near = 0.03
	head.add_child(camera)

	# third-person camera on a spring arm over the right shoulder
	spring = SpringArm3D.new()
	spring.spring_length = 3.0
	spring.position = Vector3(0.55, 0.2, 0.0)
	spring.collision_mask = 1
	var sph := SphereShape3D.new()
	sph.radius = 0.25
	spring.shape = sph
	spring.add_excluded_object(get_rid())
	head.add_child(spring)
	cam_tp = Camera3D.new()
	cam_tp.fov = 70.0
	cam_tp.far = 600.0
	spring.add_child(cam_tp)

	# the body you see in third person (and whose shadow you see in first person)
	var face_path := "res://assets/faces/chaz.png"
	body = HumanModel.create({"kind": "partisan", "face": 0, "hat": "beret", "face_path": face_path,
		"skin": Color(0.84, 0.62, 0.48), "hair": Color(0.24, 0.15, 0.08), "top": Color(0.35, 0.24, 0.15), "bottom": Color(0.24, 0.23, 0.21), "scarf": Color(0.7, 0.1, 0.08)})
	body.shadow_lod = false
	add_child(body)
	_set_body_visible(false)

	floor_snap_length = 0.35
	_spawn_transform = global_transform
	hud = HUD.new()
	add_child(hud)
	hud.player = self
	combat = PlayerCombat.new()
	add_child(combat)
	combat.setup(self)
	if sim.is_empty():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func active_camera() -> Camera3D:
	return cam_tp if third_person else camera


func _set_body_visible(on: bool) -> void:
	# first person: the body only casts a shadow; third person: it's drawn
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	for n in body.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).cast_shadow = mode


func toggle_view() -> void:
	third_person = not third_person
	cam_tp.current = third_person
	camera.current = not third_person
	combat.viewmodel.visible = not third_person
	_set_body_visible(third_person)


func _down(action: String, key: Key) -> bool:
	if not sim.is_empty():
		return bool(sim.get(action, false))
	if hud != null and hud.panel_open:
		return false
	return Input.is_physical_key_pressed(key)


func _unhandled_input(event: InputEvent) -> void:
	if hud != null and hud.panel_open:
		return
	if dead:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# capturing the mouse can report one huge jump (the cursor warping to centre): ignore it
		if event.relative.length() > 250.0 or Engine.get_process_frames() < 20:
			return
		var sens := MOUSE_SENSITIVITY * (0.6 if combat.ads else 1.0)
		rotate_y(-event.relative.x * sens)
		head.rotate_x(-event.relative.y * sens)
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-85.0), deg_to_rad(85.0))
		combat.add_sway(event.relative)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			KEY_E:
				interact()
			KEY_V:
				toggle_view()
			KEY_Q:
				use_consumable()
			KEY_F:
				use_tool()
			KEY_M:
				hud.toggle_map()
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
				combat.select_slot(event.keycode - KEY_0)
	elif event is InputEventMouseButton and event.pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			combat.cycle(-1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			combat.cycle(1)


## F: work on what you are looking at with the right tool (crowbar, lockpick), or throw a rope at a wall.
func use_tool() -> void:
	if state != State.WALK or hud == null or hud.panel_open:
		return
	if _target != null and is_instance_valid(_target) and _target.has_method("use_tool") and bool(_target.call("use_tool", self)):
		return
	var cam := active_camera()
	var from := camera.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from - cam.global_transform.basis.z * 7.0, 1)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		Game.say("Nothing to use a tool on. Look at a wall to throw a rope.")
		return
	if Game.count("rope") <= 0:
		Game.say("You have no rope. The ferramenta (hardware shop) sells it.")
		return
	place_rope(hit["position"], hit["normal"])


## Hook a rope over the wall at `p` (surface normal `n`) so it can be climbed like a ladder. Returns false
## (and says why) if there is no roof to reach.
func place_rope(p: Vector3, n: Vector3) -> bool:
	if absf(n.y) > 0.3:
		Game.say("The rope needs a wall to hang from.")
		return false
	n = Vector3(n.x, 0, n.z).normalized()
	var space := get_world_3d().direct_space_state
	var probe := p - n * 0.12
	var dq := PhysicsRayQueryParameters3D.create(Vector3(probe.x, 80.0, probe.z), Vector3(probe.x, -1.0, probe.z), 1)
	var dh := space.intersect_ray(dq)
	if dh.is_empty():
		Game.say("The rope can't find an edge to catch.")
		return false
	var top_y: float = dh["position"].y
	var base_y := global_position.y
	var height := top_y - base_y
	if height < 2.5 or height > 26.0:
		Game.say("Too %s for the rope." % ("low to need one" if height < 2.5 else "high"))
		return false
	var ex := p - n * 1.3
	var eq := PhysicsRayQueryParameters3D.create(Vector3(ex.x, top_y + 3.0, ex.z), Vector3(ex.x, top_y - 3.0, ex.z), 1)
	var eh := space.intersect_ray(eq)
	if eh.is_empty() or eh["position"].y < top_y - 1.7 or eh["position"].y > top_y + 0.4:
		Game.say("No flat roof up there to climb onto.")
		return false
	var exit_pos: Vector3 = eh["position"] + Vector3(0, 0.05, 0)
	var foot := Vector3(p.x, base_y, p.z) + n * 0.02
	var rope := Ladder.create(foot, n, height, exit_pos)
	rope.rope = true
	rope._build_visuals_again()
	get_parent().add_child(rope)
	Game.take("rope")
	Game.say("Rope hooked. Press E to climb.")
	return true


func interact() -> void:
	if _target != null and is_instance_valid(_target):
		_target.interact(self)


func _process(delta: float) -> void:
	_update_target()
	# drive the body animation
	var hv := Vector2(velocity.x, velocity.z).length()
	body.move_speed = hv if state == State.WALK else 0.0
	body.aiming = combat.ads or (combat._time - combat.last_shot_time) < 0.8
	body.aim_pitch = head.rotation.x
	body.pose = "climb" if state == State.CLIMB or state == State.HOP else ("ladder" if state == State.LADDER else "stand")
	# aim down sights zoom
	var d: Dictionary = Weapons.DATA[combat.current]
	var zoom: float = float(d.get("scope", 45.0 if combat.current == "carcano" else 58.0))
	var target_fov := lerpf(75.0, zoom, combat._ads_k)
	camera.fov = target_fov
	cam_tp.fov = lerpf(70.0, zoom - 5.0, combat._ads_k)
	spring.spring_length = lerpf(3.0, 1.6, combat._ads_k)
	# recoil recovers: the view settles back down once you stop pulling the trigger
	head.rotation.z = lerpf(head.rotation.z, 0.0, clampf(delta * 10.0, 0.0, 1.0))
	if _recoil_acc > 0.0 and combat._time - combat.last_shot_time > 0.08:
		var r := minf(_recoil_acc, delta * deg_to_rad(18.0) + _recoil_acc * delta * 6.0)
		head.rotation.x -= r
		_recoil_acc -= r


## Kick the view up a little (degrees).
func add_recoil(deg: float) -> void:
	var kick := deg_to_rad(deg * 0.35)
	head.rotation.x = clampf(head.rotation.x + kick, deg_to_rad(-85.0), deg_to_rad(85.0))
	_recoil_acc += kick
	rotate_y(deg_to_rad(randf_range(-0.15, 0.15) * deg))
	head.rotation.z = deg_to_rad(randf_range(-0.2, 0.2) * deg)


## Eat or bandage up (best item for the damage taken).
func use_consumable() -> void:
	if Game.health >= 100.0 or _use_t > 0.0:
		return
	for id in ["tonic", "bandage", "cheese", "bread", "wine"]:
		if Game.count(id) > 0:
			Game.take(id)
			Game.health = minf(100.0, Game.health + float(Game.HEAL[id]))
			Game.say("Used %s (+%d health)" % [Game.item_name(id), int(Game.HEAL[id])])
			Game.changed.emit()
			_use_t = 1.0
			return
	Game.say("Nothing to heal with. Bread at the panetteria, bandages at the farmacia.")


## Returns true if this killed the player.
func take_damage(amount: float, point: Vector3, dir: Vector3, source: Node) -> bool:
	if dead:
		return false
	_since_hit = 0.0
	if Game.armor > 0.0:
		var absorbed := minf(Game.armor, amount)
		Game.armor -= absorbed
		amount -= absorbed
	Game.health -= amount
	Game.changed.emit()
	if hud:
		hud.damage(dir, self)
	FX.sound(self, global_position, "hurt", -4.0)
	if Game.health <= 0.0:
		Game.health = 0.0
		_die()
		return true
	return false


func _die() -> void:
	dead = true
	_death_t = 4.0
	_end_climb()
	velocity = Vector3.ZERO
	if hud:
		hud.show_death(true)
	head.rotation.z = deg_to_rad(30.0)


func _respawn() -> void:
	dead = false
	global_transform = _spawn_transform
	velocity = Vector3.ZERO
	head.rotation = Vector3.ZERO
	Game.health = 100.0
	var lost := int(Game.money * 0.2)
	Game.money -= lost
	Game.changed.emit()
	if hud:
		hud.show_death(false)
	Game.say("You came round in the safe house. Lost %d lire." % lost)


func _update_target() -> void:
	_target = null
	if hud == null:
		return
	if hud.panel_open or state == State.CLIMB or state == State.HOP or state == State.MANTLE:
		hud.set_prompt("")
		return
	var cam := active_camera()
	var from := camera.global_position
	var to := from - cam.global_transform.basis.z * 3.2
	var q := PhysicsRayQueryParameters3D.create(from, to, 2)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var col: Object = hit["collider"]
		if col != null and col.has_method("interact"):
			_target = col
			var tip := String(col.call("tool_hint")) if col.has_method("tool_hint") else ""
			hud.set_prompt("[E]  " + String(col.call("get_prompt")) + (("      [F]  " + tip) if tip != "" else ""))
			return
	hud.set_prompt("")


func _physics_process(delta: float) -> void:
	# Safety net: if anything ever drops you out of the world, go back to spawn.
	if global_position.y < -20.0:
		global_transform = _spawn_transform
		velocity = Vector3.ZERO
		_end_climb()
	_grab_cooldown = maxf(0.0, _grab_cooldown - delta)
	_use_t = maxf(0.0, _use_t - delta)
	if dead:
		_death_t -= delta
		if not is_on_floor():
			velocity.y -= gravity * delta
			move_and_slide()
		if _death_t <= 0.0:
			_respawn()
		return
	# health comes back slowly once you're out of trouble; stamina refills when not sprinting
	_since_hit += delta
	if _since_hit > 6.0 and Game.health < 100.0:
		Game.health = minf(100.0, Game.health + 6.0 * delta)
		Game.changed.emit()
	if hud != null and hud.panel_open:
		# frozen while reading a board or shopping
		if state == State.WALK:
			velocity.x = 0.0
			velocity.z = 0.0
			if not is_on_floor():
				velocity.y -= gravity * delta
			move_and_slide()
		return
	match state:
		State.WALK:
			_walk(delta)
		State.CLIMB:
			_climb(delta)
		State.HOP:
			_hop(delta)
		State.MANTLE:
			_mantle(delta)
		State.LADDER:
			_ladder_climb(delta)
	_jump_prev = _down("jump", KEY_SPACE)


# ------------------------------------------------------------------ helpers

func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)


## Everything within `radius` of `center` that is a hold.
func _hold_query(center: Vector3, radius: float) -> Array:
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = sphere
	q.transform = Transform3D(Basis(), center)
	q.collide_with_bodies = true
	q.exclude = [get_rid()]
	q.collision_mask = 1
	var out: Array = []
	for r in get_world_3d().direct_space_state.intersect_shape(q, 24):
		var col: Object = r["collider"]
		if col != null and (col as Node).is_in_group("handhold"):
			out.append(r)
	return out


## Normal, facade plane (global) and bounds of a hold. Building holds carry that as metadata;
## the landmarks (cathedral stonework) don't, so for those it comes from a ray.
func _hold_info(r: Dictionary, toward: Vector3) -> Dictionary:
	var body := r["collider"] as Node3D
	var idx: int = r["shape"]
	if body.has_meta("normals"):
		var normals: PackedVector3Array = body.get_meta("normals")
		if idx >= normals.size():
			return {}
		var n := normals[idx]
		var planes: PackedFloat32Array = body.get_meta("planes")
		var boxes: Array = body.get_meta("boxes")
		var box: AABB = boxes[idx]
		box.position += body.global_position
		return {"n": n, "plane": planes[idx] + n.dot(body.global_position), "aabb": box}
	var p := global_position
	for h in [1.0, 0.4, 1.7]:
		var hit := _ray(p + Vector3(0, h, 0), p + Vector3(0, h, 0) + toward * 1.6)
		if not hit.is_empty() and hit["collider"] == body:
			var hn: Vector3 = hit["normal"]
			if absf(hn.y) < 0.5:
				var hp: Vector3 = hit["position"]
				hn = Vector3(hn.x, 0, hn.z).normalized()
				return {"n": hn, "plane": hn.dot(hp), "aabb": AABB(hp - Vector3(0.3, 0.3, 0.3), Vector3(0.6, 0.6, 0.6))}
	return {}


func _closest_on_aabb(box: AABB, p: Vector3) -> Vector3:
	var mn := box.position
	var mx := box.position + box.size
	return Vector3(clampf(p.x, mn.x, mx.x), clampf(p.y, mn.y, mx.y), clampf(p.z, mn.z, mx.z))


# ------------------------------------------------------------------ walking

func _walk(delta: float) -> void:
	# jump toward something grabbable and you grab it
	if _grab_cooldown <= 0.0 and _down("jump", KEY_SPACE):
		var fwd := -global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var hands := global_position + fwd * 0.55 + Vector3(0, 1.7, 0)
		var best: Dictionary = {}
		var best_d := 1e9
		for r in _hold_query(hands, 0.95):
			var info := _hold_info(r, fwd)
			if info.is_empty():
				continue
			var n: Vector3 = info["n"]
			if n.dot(-fwd) < 0.25:
				continue
			var d := _closest_on_aabb(info["aabb"], hands).distance_to(hands)
			if d < best_d:
				best_d = d
				best = info
		if not best.is_empty():
			_start_climb(best["n"], best["plane"])
			return

	if not is_on_floor():
		velocity.y -= gravity * delta
	elif _down("jump", KEY_SPACE):
		velocity.y = JUMP_VELOCITY

	var input_dir := Vector2(
		float(_down("right", KEY_D)) - float(_down("left", KEY_A)),
		float(_down("back", KEY_S)) - float(_down("fwd", KEY_W)),
	)
	var want_sprint := _down("sprint", KEY_SHIFT) and input_dir.y < 0.0 and not combat.ads
	if stamina <= 1.0:
		_exhausted = true
	elif stamina > 25.0:
		_exhausted = false
	var sprinting := want_sprint and not _exhausted
	if sprinting and is_on_floor():
		stamina = maxf(0.0, stamina - 20.0 * delta)
	else:
		stamina = minf(100.0, stamina + (16.0 if not want_sprint else 6.0) * delta)
	var speed := SPRINT_SPEED if sprinting else WALK_SPEED
	if combat.ads:
		speed *= 0.55
	var direction := (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()

	# a little momentum: quick to start and stop on the ground, floaty in the air
	var accel := 45.0 if is_on_floor() else 10.0
	velocity.x = move_toward(velocity.x, direction.x * speed, accel * delta)
	velocity.z = move_toward(velocity.z, direction.z * speed, accel * delta)

	move_and_slide()


# ------------------------------------------------------------------ hanging and climbing

func _start_climb(normal: Vector3, plane: float) -> void:
	state = State.CLIMB
	_wall_n = Vector3(normal.x, 0.0, normal.z).normalized()
	_plane = plane
	velocity = Vector3.ZERO
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING


func _end_climb() -> void:
	if state != State.WALK:
		motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	state = State.WALK


## Is there something under the hands if the body were at `at`?
func _grip(at: Vector3) -> bool:
	var center := at + Vector3(0, 1.6, 0) - _wall_n * HOLD_DISTANCE
	for r in _hold_query(center, 0.8):
		var info := _hold_info(r, -_wall_n)
		if not info.is_empty() and (info["n"] as Vector3).dot(_wall_n) > 0.5:
			return true
	return false


func _climb(delta: float) -> void:
	var p := global_position
	var right := (-_wall_n).cross(Vector3.UP).normalized()
	var up := float(_down("fwd", KEY_W)) - float(_down("back", KEY_S))
	var side := float(_down("right", KEY_D)) - float(_down("left", KEY_A))
	var jump := _down("jump", KEY_SPACE)
	var edge := jump and not _jump_prev

	if _down("drop", KEY_C):
		velocity = Vector3.ZERO
		_end_climb()
		_grab_cooldown = 0.4
		return
	if edge:
		if _down("back", KEY_S):
			velocity = _wall_n * 3.5 + Vector3.UP * 1.5
			_end_climb()
			_grab_cooldown = 0.5
			return
		var hop := _find_hop(up, side, right)
		if not hop.is_empty():
			_start_hop(hop)
			return

	# pull up over a ledge, sill or roof edge
	if up > 0.0:
		var ledge := _find_ledge()
		if not ledge.is_empty():
			_start_mantle(ledge)
			return

	if not _grip(p):
		velocity = Vector3.ZERO
		_end_climb()
		_grab_cooldown = 0.3
		return

	var v := Vector3.ZERO
	var spd := CLIMB_FAST if _down("sprint", KEY_SHIFT) else CLIMB_SPEED
	if up != 0.0 and _grip(p + Vector3(0, up * 0.4, 0)):
		v += Vector3.UP * up * spd
	if side != 0.0 and _grip(p + right * side * 0.4):
		v += right * side * SHIMMY_SPEED
	# stay the right distance from the wall
	var dist := _wall_n.dot(p) - _plane
	v += _wall_n * (HOLD_DISTANCE - dist) * 10.0
	velocity = v
	rotation.y = lerp_angle(rotation.y, atan2(_wall_n.x, _wall_n.z), 10.0 * delta)
	move_and_slide()
	# touching the ground while pressing down means you're done climbing
	if up < 0.0 and is_on_floor():
		_end_climb()


## Nearest hold in the direction asked, within hopping range, on the same facade.
func _find_hop(up: float, side: float, right: Vector3) -> Dictionary:
	if up == 0.0 and side == 0.0:
		return {}
	var dir := (Vector3.UP * up + right * side).normalized()
	var hands := global_position + Vector3(0, 1.6, 0)
	var best: Dictionary = {}
	var best_d := 1e9
	for r in _hold_query(hands, HOP_MAX):
		var info := _hold_info(r, -_wall_n)
		if info.is_empty():
			continue
		var n: Vector3 = info["n"]
		if n.dot(_wall_n) < 0.7:
			continue
		var cp := _closest_on_aabb(info["aabb"], hands + dir * 1.6)
		var v := cp - hands
		var d := v.length()
		if d < 0.9 or d > HOP_MAX:
			continue
		if v.normalized().dot(dir) < 0.55:
			continue
		if d < best_d:
			best_d = d
			best = {"point": cp, "n": n, "plane": info["plane"]}
	return best


func _start_hop(h: Dictionary) -> void:
	var n: Vector3 = h["n"]
	var plane: float = h["plane"]
	var cp: Vector3 = h["point"]
	var on_plane := cp - n * (n.dot(cp) - plane)
	var target := on_plane + n * HOLD_DISTANCE
	target.y = maxf(cp.y - 1.75, 0.0)
	state = State.HOP
	_hop_from = global_position
	_hop_to = target
	_hop_n = n
	_hop_plane = plane
	_hop_t = 0.0
	velocity = Vector3.ZERO


func _hop(delta: float) -> void:
	_hop_t += delta
	var k := clampf(_hop_t / 0.34, 0.0, 1.0)
	global_position = _hop_from.lerp(_hop_to, smoothstep(0.0, 1.0, k)) + Vector3.UP * sin(k * PI) * 0.35
	if k >= 1.0:
		_start_climb(_hop_n, _hop_plane)
		if not _grip(global_position):
			_end_climb()


## Finds a standable top surface (sill, ledge, balcony, roof edge) within reach above the hands.
func _find_ledge() -> Dictionary:
	var p := global_position
	var best: Dictionary = {}
	for d: float in [0.0, 0.5, 0.85]:
		var from := p + Vector3(0, 2.8, 0) - _wall_n * d
		var to := p + Vector3(0, 0.5, 0) - _wall_n * d
		var h := _ray(from, to)
		if h.is_empty():
			continue
		var nrm: Vector3 = h["normal"]
		var pos: Vector3 = h["position"]
		if nrm.y < 0.6:
			continue
		var rel := pos.y - p.y
		if rel < 0.5 or rel > 2.55:
			continue
		# need room for a standing body above the ledge
		var clear := _ray(pos + Vector3(0, 0.1, 0), pos + Vector3(0, 1.9, 0))
		if not clear.is_empty():
			continue
		# ...and the body must actually fit there (rules out barred windows, tight gaps)
		# try standing a little above the surface (a sloped eave pinches a round-bottomed body)
		var lift := -1.0
		for l: float in [0.1, 0.25, 0.45]:
			var target := pos - _wall_n * 0.1 + Vector3(0, l, 0)
			if not test_move(Transform3D(global_transform.basis, target), Vector3.ZERO, null, 0.001, true):
				lift = l
				break
		if lift < 0.0:
			continue
		if best.is_empty() or pos.y > (best["position"] as Vector3).y:
			best = h.duplicate()
			best["lift"] = lift
	return best


func _start_mantle(ledge: Dictionary) -> void:
	state = State.MANTLE
	var pos: Vector3 = ledge["position"]
	_mantle_from = global_position
	_mantle_to = pos - _wall_n * 0.1 + Vector3(0, float(ledge.get("lift", 0.1)), 0)
	_mantle_via = Vector3(_mantle_from.x, _mantle_to.y + 0.05, _mantle_from.z)
	_mantle_dur1 = clampf((_mantle_via.y - _mantle_from.y) / 3.5, 0.15, 0.6)
	_mantle_dur2 = 0.25
	_mantle_t = 0.0
	velocity = Vector3.ZERO


func _mantle(delta: float) -> void:
	_mantle_t += delta
	if _mantle_t < _mantle_dur1:
		var k := smoothstep(0.0, 1.0, _mantle_t / _mantle_dur1)
		global_position = _mantle_from.lerp(_mantle_via, k)
	elif _mantle_t < _mantle_dur1 + _mantle_dur2:
		var k := smoothstep(0.0, 1.0, (_mantle_t - _mantle_dur1) / _mantle_dur2)
		global_position = _mantle_via.lerp(_mantle_to, k)
	else:
		global_position = _mantle_to
		motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
		state = State.WALK
		velocity = -_wall_n * 1.0
		_grab_cooldown = 0.3


# ------------------------------------------------------------------ ladders

func mount_ladder(l: Ladder, from_top: bool) -> void:
	if state != State.WALK:
		return
	if from_top and l.hatch != null and l.hatch.closed():
		Game.say("The hatch is shut. Look at it and press E.")
		return
	_ladder = l
	state = State.LADDER
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	velocity = Vector3.ZERO
	var base := l.w_base()
	if from_top:
		_ladder_y = l.w_max_y() - 0.05
	else:
		_ladder_y = clampf(global_position.y, base.y, l.w_max_y())
	_snap_to_ladder()


func _snap_to_ladder() -> void:
	var n := _ladder.w_normal()
	var base := _ladder.w_base()
	global_position = Vector3(base.x + n.x * 0.55, _ladder_y, base.z + n.z * 0.55)
	rotation.y = atan2(n.x, n.z)


func _ladder_climb(delta: float) -> void:
	var n := _ladder.w_normal()
	var base := _ladder.w_base()
	var up := float(_down("fwd", KEY_W)) - float(_down("back", KEY_S))
	var jump := _down("jump", KEY_SPACE)
	if jump and not _jump_prev:
		velocity = n * 4.0 + Vector3.UP * 2.0
		motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
		state = State.WALK
		_grab_cooldown = 0.4
		return
	var max_y := _ladder.w_max_y()
	_ladder_y += up * LADDER_SPEED * delta
	if up > 0.0 and _ladder_y >= max_y:
		_ladder_y = max_y
		if _ladder.hatch != null and _ladder.hatch.closed():
			Game.say("The hatch is shut. Look at it and press E.")
		else:
			# step out over the top
			state = State.MANTLE
			_wall_n = -n
			_mantle_from = global_position
			_mantle_to = _ladder.w_exit()
			_mantle_via = Vector3(_mantle_from.x, _mantle_to.y + 0.1, _mantle_from.z)
			_mantle_dur1 = 0.25
			_mantle_dur2 = 0.3
			_mantle_t = 0.0
			return
	if up < 0.0 and _ladder_y <= base.y:
		motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
		state = State.WALK
		global_position = base + n * 1.0 + Vector3(0, 0.05, 0)
		return
	_snap_to_ladder()
