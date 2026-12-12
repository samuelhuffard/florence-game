class_name HumanModel
extends Node3D
## A procedurally built, procedurally animated person. Faces -Z.
##
## Built from a joint hierarchy (hips > spine > chest > neck > head, shoulders > elbows > hands,
## hips > knees > feet) with smooth meshes on each segment, a sculpted head with a textured face,
## clothes, gear and a gun. Legs are animated with a gait cycle; arms use two-bone IK so the hands
## really hold the gun (or reach for a wall / ladder). die() turns the body into a physics ragdoll.
##
## outfit keys:
##   kind   "soldier" | "officer" | "partisan" | "civilian" | "player"
##   face   0..7 (or a texture path in "face_path"), skin Color (should match the face)
##   top, bottom, shoes   Colors
##   hat    "helmet" | "cap" | "beret" | "fedora" | "none"
##   hair   Color, scarf (Color or null), gun ("kar98" | "mp40" | "beretta" | "carcano" | "sten" | "")

const SKINS := [Color(0.86, 0.68, 0.56), Color(0.78, 0.58, 0.44), Color(0.70, 0.50, 0.38), Color(0.90, 0.75, 0.65),
	Color(0.62, 0.44, 0.33), Color(0.82, 0.64, 0.52), Color(0.88, 0.72, 0.60), Color(0.74, 0.55, 0.42)]
const HAIRS := [Color(0.12, 0.08, 0.05), Color(0.05, 0.04, 0.04), Color(0.35, 0.24, 0.14), Color(0.62, 0.50, 0.30),
	Color(0.18, 0.12, 0.08), Color(0.45, 0.44, 0.42), Color(0.08, 0.06, 0.05), Color(0.55, 0.40, 0.22)]

static var _mat_cache := {}
static var _mesh_cache := {}

var outfit: Dictionary = {}
var joints := {}
var gun: Node3D = null
var gun_id := ""

# animation inputs (set by the owner every frame)
var move_speed := 0.0        # horizontal speed, m/s
var aiming := false          # gun shouldered
var aim_pitch := 0.0         # radians, + looks up
var pose := "stand"          # "stand" | "climb" | "ladder" | "crouch"
var climb_phase := 0.0

var _phase := 0.0
var _recoil := 0.0
var _flinch := 0.0
var _flinch_side := 1.0
var _breath := randf() * TAU
var _lean := 0.0
var _lod_t := randf()
var _shadows_on := true
var shadow_lod := true          # off for the player's own body


static func create(o: Dictionary) -> HumanModel:
	var h := HumanModel.new()
	h.outfit = o
	h._build()
	return h


# ================================================================== materials and meshes

static func _cloth(c: Color) -> StandardMaterial3D:
	var key := "cloth_%s" % c.to_html()
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_texture = CityMaterials.load_tex("cloth")
		var nt := CityMaterials.load_tex("cloth_n", true)
		if nt:
			m.normal_enabled = true
			m.normal_texture = nt
		m.albedo_color = c
		m.roughness = 0.95
		m.uv1_scale = Vector3(3, 3, 1)
		_mat_cache[key] = m
	return _mat_cache[key]


static func _flat(c: Color, rough: float = 0.8, metal: float = 0.0) -> StandardMaterial3D:
	var key := "flat_%s_%.2f_%.2f" % [c.to_html(), rough, metal]
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = metal
		_mat_cache[key] = m
	return _mat_cache[key]


static func _face_mat(idx: int, path: String) -> StandardMaterial3D:
	var key := "face_%d_%s" % [idx, path]
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		var tex: Texture2D = null
		if path != "" and FileAccess.file_exists(ProjectSettings.globalize_path(path)):
			var img := Image.load_from_file(ProjectSettings.globalize_path(path))
			if img:
				img.generate_mipmaps()
				tex = ImageTexture.create_from_image(img)
		if tex == null:
			tex = CityMaterials.load_tex("face_%d" % idx)
		m.albedo_texture = tex
		if path != "":
			m.albedo_color = Color(0.86, 0.95, 1.04)  # cool a warm photo a little
		m.roughness = 0.7
		_mat_cache[key] = m
	return _mat_cache[key]


## Head: a UV sphere with a planar face projection on the front half. The back half samples the
## hair block (top-left of the texture) above the ears and the skin block (bottom-right) below.
static func _head_mesh() -> ArrayMesh:
	if _mesh_cache.has("head"):
		return _mesh_cache["head"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 18
	var segs := 28
	var rx := 0.098
	var ry := 0.125
	var rz := 0.112
	var verts: Array = []
	for i in rings + 1:
		var row: Array = []
		var v := float(i) / rings
		var phi := v * PI
		for j in segs + 1:
			var u := float(j) / segs
			var th := u * TAU
			var sy := cos(phi)
			var sr := sin(phi)
			var x := sr * sin(th)
			var z := -sr * cos(th)   # th = 0 -> front (-Z)
			var y := sy
			# narrow the jaw and flatten the back slightly
			var jaw := 1.0 - 0.18 * clampf(-y, 0.0, 1.0)
			var p := Vector3(x * rx * jaw, y * ry, z * rz * (0.92 if z > 0.0 else 1.0))
			var uv: Vector2
			if z <= 0.08:
				uv = Vector2(0.5 + x * 0.5, 0.5 - y * 0.5)
			elif y > -0.25:
				uv = Vector2(0.02, 0.02)
			else:
				uv = Vector2(0.98, 0.98)
			row.append([p, Vector3(x, y, z).normalized(), uv])
		verts.append(row)
	for i in rings:
		for j in segs:
			var a: Array = verts[i][j]
			var b: Array = verts[i][j + 1]
			var c: Array = verts[i + 1][j + 1]
			var d: Array = verts[i + 1][j]
			for tri in [[a, c, b], [a, d, c]]:
				for vtx in tri:
					st.set_normal(vtx[1])
					st.set_uv(vtx[2])
					st.add_vertex(vtx[0])
	var mesh := st.commit()
	_mesh_cache["head"] = mesh
	return mesh


static func _capsule(r: float, h: float) -> CapsuleMesh:
	var key := "cap_%.3f_%.3f" % [r, h]
	if not _mesh_cache.has(key):
		var m := CapsuleMesh.new()
		m.radius = r
		m.height = maxf(h, r * 2.0 + 0.001)
		m.radial_segments = 12
		m.rings = 4
		_mesh_cache[key] = m
	return _mesh_cache[key]


static func _box(size: Vector3) -> BoxMesh:
	var key := "box_%s" % str(size)
	if not _mesh_cache.has(key):
		var m := BoxMesh.new()
		m.size = size
		_mesh_cache[key] = m
	return _mesh_cache[key]


static func _sphere(r: float, hemi: bool = false) -> SphereMesh:
	var key := "sph_%.3f_%s" % [r, str(hemi)]
	if not _mesh_cache.has(key):
		var m := SphereMesh.new()
		m.radius = r
		m.height = r if hemi else r * 2.0
		m.is_hemisphere = hemi
		m.radial_segments = 16
		m.rings = 8
		_mesh_cache[key] = m
	return _mesh_cache[key]


static func _cyl(r_top: float, r_bot: float, h: float) -> CylinderMesh:
	var key := "cyl_%.3f_%.3f_%.3f" % [r_top, r_bot, h]
	if not _mesh_cache.has(key):
		var m := CylinderMesh.new()
		m.top_radius = r_top
		m.bottom_radius = r_bot
		m.height = h
		m.radial_segments = 16
		_mesh_cache[key] = m
	return _mesh_cache[key]


func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, scl: Vector3 = Vector3.ONE,
		rot: Vector3 = Vector3.ZERO, shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	mi.rotation = rot
	mi.visibility_range_end = 140.0
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _joint(name_text: String, parent: Node3D, pos: Vector3) -> Node3D:
	var j := Node3D.new()
	j.name = name_text
	j.position = pos
	parent.add_child(j)
	joints[name_text] = j
	return j


# ================================================================== build

func _build() -> void:
	var kind: String = outfit.get("kind", "civilian")
	var face: int = outfit.get("face", 0)
	var skin_c: Color = outfit.get("skin", SKINS[face % SKINS.size()])
	var top: Color = outfit.get("top", Color(0.36, 0.38, 0.33))
	var bottom: Color = outfit.get("bottom", top)
	var shoes: Color = outfit.get("shoes", Color(0.07, 0.06, 0.05))
	var hair: Color = outfit.get("hair", HAIRS[face % HAIRS.size()])
	var skin := _flat(skin_c, 0.7)
	var top_m := _cloth(top)
	var bot_m := _cloth(bottom)
	var shoe_m := _flat(shoes, 0.45)
	var belt_m := _flat(Color(0.08, 0.07, 0.06), 0.5)

	var hips := _joint("hips", self, Vector3(0, 0.95, 0))
	_part(hips, _capsule(0.145, 0.36), bot_m, Vector3(0, -0.02, 0), Vector3(1.0, 0.7, 0.75), Vector3(0, 0, PI * 0.5))
	var spine := _joint("spine", hips, Vector3(0, 0.07, 0))
	_part(spine, _capsule(0.15, 0.34), top_m, Vector3(0, 0.1, 0), Vector3(1.15, 1.0, 0.72))
	_part(spine, _cyl(0.17, 0.17, 0.06), belt_m, Vector3(0, -0.02, 0), Vector3(1.0, 1.0, 0.68))
	var chest := _joint("chest", spine, Vector3(0, 0.22, 0))
	_part(chest, _capsule(0.17, 0.40), top_m, Vector3(0, 0.06, 0), Vector3(1.1, 1.0, 0.66))
	var neck := _joint("neck", chest, Vector3(0, 0.22, 0))
	_part(neck, _cyl(0.05, 0.058, 0.11), skin, Vector3(0, 0.03, 0))
	_part(neck, _cyl(0.07, 0.08, 0.05), top_m, Vector3(0, -0.02, 0), Vector3(1.1, 1, 1.0))  # collar
	var head := _joint("head", neck, Vector3(0, 0.07, 0))
	var head_c := Vector3(0, 0.11, 0)
	_part(head, _head_mesh(), _face_mat(face, String(outfit.get("face_path", ""))), head_c)
	_part(head, _box(Vector3(0.028, 0.05, 0.04)), skin, head_c + Vector3(0, -0.02, -0.112), Vector3.ONE, Vector3(0.35, 0, 0))  # nose
	for s: float in [-1.0, 1.0]:
		_part(head, _sphere(0.03), skin, head_c + Vector3(s * 0.097, 0.0, 0.01), Vector3(0.45, 1.0, 0.8))  # ears
	_build_hat(head, head_c, hair)
	if outfit.get("scarf", null) != null:
		_part(neck, _cyl(0.085, 0.095, 0.06), _cloth(outfit["scarf"]), Vector3(0, -0.01, 0))
		_part(chest, _box(Vector3(0.1, 0.12, 0.03)), _cloth(outfit["scarf"]), Vector3(0.03, 0.15, -0.12), Vector3.ONE, Vector3(0.3, 0, 0.3))

	# arms
	for s: float in [-1.0, 1.0]:
		var side := "l" if s < 0.0 else "r"
		var sh := _joint("shoulder_" + side, chest, Vector3(s * 0.215, 0.16, 0))
		_part(sh, _capsule(0.05, 0.32), top_m, Vector3(0, -0.15, 0))
		var el := _joint("elbow_" + side, sh, Vector3(0, -0.29, 0))
		_part(el, _capsule(0.044, 0.28), top_m, Vector3(0, -0.13, 0))
		_part(el, _cyl(0.046, 0.048, 0.05), top_m, Vector3(0, -0.24, 0))          # cuff
		var hand := _joint("hand_" + side, el, Vector3(0, -0.27, 0))
		_part(hand, _box(Vector3(0.075, 0.1, 0.035)), skin, Vector3(0, -0.04, 0), Vector3.ONE, Vector3.ZERO, false)
		_part(hand, _box(Vector3(0.025, 0.06, 0.025)), skin, Vector3(-s * 0.04, -0.02, -0.02), Vector3.ONE, Vector3(0.6, 0, 0), false)

	# legs
	for s: float in [-1.0, 1.0]:
		var side := "l" if s < 0.0 else "r"
		var hip := _joint("hip_" + side, hips, Vector3(s * 0.095, -0.04, 0))
		_part(hip, _capsule(0.082, 0.46), bot_m, Vector3(0, -0.21, 0))
		var knee := _joint("knee_" + side, hip, Vector3(0, -0.43, 0))
		_part(knee, _capsule(0.062, 0.44), bot_m, Vector3(0, -0.2, 0))
		if kind == "soldier" or kind == "officer":
			_part(knee, _cyl(0.068, 0.068, 0.26), shoe_m, Vector3(0, -0.27, 0))    # jackboots
		var foot := _joint("foot_" + side, knee, Vector3(0, -0.41, 0))
		_part(foot, _box(Vector3(0.105, 0.085, 0.26)), shoe_m, Vector3(0, -0.035, -0.05))

	# soldier gear
	if kind == "soldier" or kind == "officer":
		for s: float in [-1.0, 1.0]:
			_part(spine, _box(Vector3(0.08, 0.07, 0.05)), belt_m, Vector3(s * 0.12, -0.02, -0.11))   # ammo pouches
		_part(spine, _cyl(0.035, 0.035, 0.16), _flat(Color(0.25, 0.27, 0.22), 0.6), Vector3(0.12, -0.08, 0.12), Vector3.ONE, Vector3(0.2, 0, 0))  # canister
		_part(chest, _box(Vector3(0.03, 0.42, 0.012)), belt_m, Vector3(-0.08, 0.04, -0.125), Vector3.ONE, Vector3(0, 0, 0.35))  # strap
	gun_id = String(outfit.get("gun", ""))
	if gun_id != "":
		set_gun(gun_id)


func _build_hat(head: Node3D, c: Vector3, hair: Color) -> void:
	var hat: String = outfit.get("hat", "none")
	match hat:
		"helmet":
			var m := _flat(Color(0.30, 0.32, 0.27), 0.6, 0.15)
			_part(head, _sphere(0.126, true), m, c + Vector3(0, 0.085, 0.012), Vector3(1.0, 0.95, 1.08))
			_part(head, _cyl(0.127, 0.148, 0.05), m, c + Vector3(0, 0.072, 0.022), Vector3(1.0, 1.0, 1.08))
		"cap":
			var m := _cloth(outfit.get("top", Color(0.36, 0.38, 0.33)))
			_part(head, _cyl(0.13, 0.11, 0.07), m, c + Vector3(0, 0.1, 0.005))
			_part(head, _box(Vector3(0.17, 0.01, 0.07)), _flat(Color(0.05, 0.05, 0.05), 0.3), c + Vector3(0, 0.07, -0.12), Vector3.ONE, Vector3(0.25, 0, 0))
		"beret":
			_part(head, _sphere(0.12), _cloth(Color(0.12, 0.12, 0.13)), c + Vector3(0.02, 0.1, 0.01), Vector3(1.15, 0.38, 1.15))
		"fedora":
			var m := _cloth(outfit.get("hat_color", Color(0.22, 0.18, 0.14)))
			_part(head, _cyl(0.095, 0.11, 0.1), m, c + Vector3(0, 0.12, 0.005))
			_part(head, _cyl(0.19, 0.19, 0.012), m, c + Vector3(0, 0.075, 0.005))
			_part(head, _cyl(0.111, 0.111, 0.02), _flat(Color(0.05, 0.04, 0.03), 0.6), c + Vector3(0, 0.085, 0.005))
		_:
			# hair cap: a sphere shell over the top and back
			_part(head, _sphere(0.118, true), _cloth(hair), c + Vector3(0, 0.015, 0.012), Vector3(0.95, 1.0, 1.02))


## Hold a weapon. The gun hangs off the chest; the hands find it with IK.
func set_gun(id: String) -> void:
	if gun != null:
		gun.queue_free()
		gun = null
	gun_id = id
	if id == "":
		return
	gun = Weapons.build_model(id)
	joints["chest"].add_child(gun)


func shoot_kick() -> void:
	_recoil = 1.0


func flinch(from_dir: Vector3) -> void:
	_flinch = 1.0
	_flinch_side = 1.0 if global_transform.basis.x.dot(from_dir) > 0.0 else -1.0


# ================================================================== animation

func _process(delta: float) -> void:
	if not visible:
		return
	# far away: stop casting shadows (each part would be drawn into every shadow cascade)
	_lod_t -= delta
	if _lod_t <= 0.0 and shadow_lod:
		_lod_t = 0.5
		var cam := get_viewport().get_camera_3d()
		if cam:
			var near := cam.global_position.distance_to(global_position) < 30.0
			if near != _shadows_on:
				_shadows_on = near
				for n in find_children("*", "MeshInstance3D", true, false):
					(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if near else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_breath += delta * 1.6
	_recoil = move_toward(_recoil, 0.0, delta * 7.0)
	_flinch = move_toward(_flinch, 0.0, delta * 4.0)
	var spd := move_speed
	var run := clampf((spd - 3.0) / 4.0, 0.0, 1.0)
	_phase += delta * (spd * 1.55 + 0.001) / (1.0 + run * 0.25)
	var walk_amt := clampf(spd / 2.5, 0.0, 1.0)
	var hips: Node3D = joints["hips"]
	var spine: Node3D = joints["spine"]
	var chest: Node3D = joints["chest"]
	var head: Node3D = joints["head"]

	if pose == "climb" or pose == "ladder":
		_animate_climb(delta)
		return

	# legs: thigh swing, knee bend on the back-swing, a little foot roll
	var swing := deg_to_rad(28.0 + 14.0 * run) * walk_amt
	var crouch := 0.35 if pose == "crouch" else 0.0
	for s: float in [-1.0, 1.0]:
		var side := "l" if s < 0.0 else "r"
		var ph := _phase + (0.0 if s < 0.0 else PI)
		var thigh := sin(ph) * swing
		var knee_b := maxf(0.0, -cos(ph)) * deg_to_rad(55.0 + 25.0 * run) * walk_amt + 0.05
		(joints["hip_" + side] as Node3D).rotation = Vector3(thigh + crouch * 1.2, 0, s * 0.03)
		(joints["knee_" + side] as Node3D).rotation = Vector3(-knee_b - crouch * 2.0, 0, 0)
		(joints["foot_" + side] as Node3D).rotation = Vector3(-thigh * 0.4 + crouch * 0.8, 0, 0)
	var bob := absf(sin(_phase)) * 0.035 * walk_amt
	hips.position.y = 0.95 - 0.02 * walk_amt + bob - crouch * 0.3
	hips.rotation = Vector3(0, sin(_phase) * 0.08 * walk_amt, sin(_phase) * 0.03 * walk_amt)

	# torso: lean into a run, breathe, flinch when hit, kick back on recoil
	var lean := deg_to_rad(4.0 + 10.0 * run) * walk_amt
	spine.rotation = Vector3(-lean + crouch * 0.3 - _recoil * 0.05, -sin(_phase) * 0.06 * walk_amt + _flinch * 0.35 * _flinch_side, _flinch * 0.1 * _flinch_side)
	var breathe := sin(_breath) * 0.012
	chest.rotation = Vector3(breathe + (aim_pitch * 0.5 if aiming else 0.0) - _recoil * 0.06, 0, 0)
	head.rotation = Vector3((aim_pitch * 0.4 if aiming else -0.05) + _recoil * 0.05, 0, 0)

	# gun and arms
	if gun != null:
		var ready_pos: Vector3 = Weapons.carry_offset(gun_id, aiming)
		gun.position = ready_pos + Vector3(0, 0, _recoil * 0.06)
		gun.rotation = Vector3(Weapons.carry_pitch(gun_id, aiming) + _recoil * 0.12, 0, 0)
		var grip: Node3D = gun.get_node_or_null("grip")
		var fore: Node3D = gun.get_node_or_null("fore")
		if grip:
			_ik_arm("r", grip.global_position, chest.global_transform * Vector3(0.5, -0.6, 0.3))
		if fore:
			_ik_arm("l", fore.global_position, chest.global_transform * Vector3(-0.5, -0.6, 0.0))
		else:
			_swing_arm("l", walk_amt, run)
	else:
		_swing_arm("l", walk_amt, run)
		_swing_arm("r", walk_amt, run)


func _swing_arm(side: String, walk_amt: float, run: float) -> void:
	var s := -1.0 if side == "l" else 1.0
	var ph := _phase + (PI if side == "l" else 0.0)
	var sw := sin(ph) * deg_to_rad(24.0 + 20.0 * run) * walk_amt
	(joints["shoulder_" + side] as Node3D).rotation = Vector3(sw, 0, s * 0.1)
	(joints["elbow_" + side] as Node3D).rotation = Vector3(0.25 + run * 0.9, 0, 0)
	(joints["hand_" + side] as Node3D).rotation = Vector3.ZERO


func _animate_climb(delta: float) -> void:
	climb_phase += delta * 4.0
	var hips: Node3D = joints["hips"]
	var chest: Node3D = joints["chest"]
	hips.position.y = 0.95
	hips.rotation = Vector3.ZERO
	(joints["spine"] as Node3D).rotation = Vector3(0.15, 0, 0)
	chest.rotation = Vector3.ZERO
	for s: float in [-1.0, 1.0]:
		var side := "l" if s < 0.0 else "r"
		var ph := climb_phase + (0.0 if s < 0.0 else PI)
		(joints["hip_" + side] as Node3D).rotation = Vector3(0.5 + sin(ph) * 0.5, 0, 0)
		(joints["knee_" + side] as Node3D).rotation = Vector3(-0.9 - sin(ph) * 0.5, 0, 0)
		var reach := chest.global_transform * Vector3(s * 0.25, 0.55 + sin(ph) * 0.12, -0.3)
		_ik_arm(side, reach, chest.global_transform * Vector3(s * 0.6, -0.3, 0.2))
	if gun:
		gun.position = Vector3(0.0, 0.05, 0.2)
		gun.rotation = Vector3(-1.2, 0, 0.5)


## Two-bone IK: put the hand at `target`, elbow bending toward `pole` (both global).
func _ik_arm(side: String, target: Vector3, pole: Vector3) -> void:
	var sh: Node3D = joints["shoulder_" + side]
	var el: Node3D = joints["elbow_" + side]
	var hand: Node3D = joints["hand_" + side]
	var a := 0.29
	var b := 0.27
	var s := sh.global_position
	var to := target - s
	var d := clampf(to.length(), 0.05, a + b - 0.001)
	var dir := to.normalized()
	var pole_v := pole - s
	pole_v = (pole_v - dir * pole_v.dot(dir))
	if pole_v.length() < 0.001:
		pole_v = Vector3.DOWN
	pole_v = pole_v.normalized()
	var cos_a := clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0)
	var alpha := acos(cos_a)
	var elbow_pos := s + dir * cos(alpha) * a + pole_v * sin(alpha) * a
	var y1 := (s - elbow_pos).normalized()
	var x1 := y1.cross(pole_v).normalized()
	var z1 := x1.cross(y1)
	var scl := sh.global_transform.basis.get_scale()
	sh.global_transform = Transform3D(Basis(x1, y1, z1).scaled(scl), s)
	var hand_pos := s + dir * d
	var y2 := (elbow_pos - hand_pos).normalized()
	var x2 := y2.cross(pole_v).normalized()
	if x2.length() < 0.001:
		x2 = x1
	var z2 := x2.cross(y2)
	el.global_transform = Transform3D(Basis(x2, y2, z2).scaled(scl), elbow_pos)
	hand.rotation = Vector3(0.3, 0, 0)


# ================================================================== ragdoll

## Swap the animated body for a physics ragdoll. Returns the ragdoll root (already in the scene).
func die(impulse: Vector3, hit_point: Vector3) -> Node3D:
	var world := get_tree().current_scene if get_tree().current_scene else get_tree().root
	var rag := Node3D.new()
	rag.name = "Ragdoll"
	world.add_child(rag)
	# segment: [joint, child-joint-for-length, radius]
	var segs := [
		["hips", "spine", 0.15], ["spine", "chest", 0.16], ["chest", "neck", 0.17], ["head", "", 0.12],
		["shoulder_l", "elbow_l", 0.06], ["elbow_l", "hand_l", 0.055], ["shoulder_r", "elbow_r", 0.06], ["elbow_r", "hand_r", 0.055],
		["hip_l", "knee_l", 0.08], ["knee_l", "foot_l", 0.07], ["hip_r", "knee_r", 0.08], ["knee_r", "foot_r", 0.07],
	]
	var bodies := {}
	for sd in segs:
		var jn: String = sd[0]
		var j: Node3D = joints[jn]
		var rb := RigidBody3D.new()
		rb.collision_layer = 16
		rb.collision_mask = 1 | 16
		rb.mass = 6.0 if (jn == "hips" or jn == "chest" or jn == "spine") else 2.5
		rb.linear_damp = 0.4
		rb.angular_damp = 2.0
		rag.add_child(rb)
		rb.global_transform = j.global_transform.orthonormalized()
		var length := 0.25
		if sd[1] != "":
			length = maxf(0.12, (joints[sd[1]] as Node3D).global_position.distance_to(j.global_position))
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = sd[2]
		cap.height = maxf(length, cap.radius * 2.0 + 0.01)
		cs.shape = cap
		var local_mid := Vector3(0, -length * 0.5, 0)
		if jn == "hips" or jn == "spine" or jn == "chest":
			local_mid = Vector3(0, length * 0.5, 0)
		if jn == "head":
			local_mid = Vector3(0, 0.11, 0)
		cs.position = local_mid
		rb.add_child(cs)
		# move this joint's own meshes (not child joints) into the body
		for c in j.get_children():
			if c is MeshInstance3D or (c == gun):
				var gt: Transform3D = (c as Node3D).global_transform
				c.get_parent().remove_child(c)
				rb.add_child(c)
				(c as Node3D).global_transform = gt
		bodies[jn] = rb
	# the hands and feet ride on the forearms and shins
	for pair in [["hand_l", "elbow_l"], ["hand_r", "elbow_r"], ["foot_l", "knee_l"], ["foot_r", "knee_r"], ["neck", "chest"]]:
		var j: Node3D = joints[pair[0]]
		var rb: RigidBody3D = bodies[pair[1]]
		for c in j.get_children():
			if c is MeshInstance3D:
				var gt: Transform3D = (c as Node3D).global_transform
				j.remove_child(c)
				rb.add_child(c)
				(c as Node3D).global_transform = gt
	var links := [["spine", "hips"], ["chest", "spine"], ["head", "chest"], ["shoulder_l", "chest"], ["shoulder_r", "chest"],
		["elbow_l", "shoulder_l"], ["elbow_r", "shoulder_r"], ["hip_l", "hips"], ["hip_r", "hips"], ["knee_l", "hip_l"], ["knee_r", "hip_r"]]
	for l in links:
		var child: RigidBody3D = bodies[l[0]]
		var parent: RigidBody3D = bodies[l[1]]
		var jt := ConeTwistJoint3D.new()
		rag.add_child(jt)
		jt.global_position = (joints[l[0]] as Node3D).global_position
		jt.node_a = jt.get_path_to(parent)
		jt.node_b = jt.get_path_to(child)
		jt.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(50.0))
		jt.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(25.0))
	# push the body part nearest the hit
	var best: RigidBody3D = bodies["chest"]
	var bd := 1e9
	for k in bodies:
		var rb: RigidBody3D = bodies[k]
		var dd := rb.global_position.distance_to(hit_point)
		if dd < bd:
			bd = dd
			best = rb
	best.apply_central_impulse(impulse)
	(bodies["chest"] as RigidBody3D).apply_central_impulse(impulse * 0.4)
	# freeze after a while, remove later
	var t := rag.get_tree().create_timer(8.0)
	t.timeout.connect(func() -> void:
		if is_instance_valid(rag):
			for k in bodies:
				var rb: RigidBody3D = bodies[k]
				if is_instance_valid(rb):
					rb.freeze = true)
	var t2 := rag.get_tree().create_timer(45.0)
	t2.timeout.connect(func() -> void:
		if is_instance_valid(rag):
			rag.queue_free())
	visible = false
	return rag
