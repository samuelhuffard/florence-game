extends Node3D
## Gray-box Florence, 1944: Piazza del Duomo and the streets around it.
## Landmarks are about 0.6x real size so the player (1.8 m) still feels small
## next to them. The map is a 256 m square: streets end in sandbag barricades
## and an invisible wall sits behind them, so you can't walk off the map.

const MAP_HALF := 128.0
const CELL := 4.0

# Palette
const MARBLE := Color(0.93, 0.90, 0.84)
const GREEN := Color(0.27, 0.48, 0.37)
const PINK := Color(0.80, 0.58, 0.56)
const TERRACOTTA := Color(0.74, 0.30, 0.18)
const DARK := Color(0.16, 0.11, 0.08)
const GOLD := Color(0.85, 0.65, 0.20)
const SANDBAG := Color(0.56, 0.49, 0.36)
const OLIVE := Color(0.28, 0.30, 0.20)
const PV_STONE := Color(0.68, 0.56, 0.40)
const PV_DARK := Color(0.52, 0.42, 0.30)
const LOGGIA_STONE := Color(0.80, 0.74, 0.62)
const BRONZE := Color(0.42, 0.30, 0.18)
const WATER := Color(0.30, 0.50, 0.65)
const LEAF := Color(0.25, 0.42, 0.20)
const BARK := Color(0.30, 0.20, 0.12)

# Dome / nave geometry
const NAVE_X0 := -40.0
const NAVE_X1 := 6.0
const NAVE_HALF_WIDTH := 11.5
const NAVE_HEIGHT := 24.0
const CROSSING_X := 18.0
const TRANSEPT_HALF := 15.0
const CHOIR_HEIGHT := 22.0
const WALL := 1.2  # thickness of the cathedral walls

var _mats := {}
var _wall_mats := {}
var _override := {}      # Color -> Material (textured stand-ins for palette colours)
var _override_ds := {}   # same, double-sided
var _lib := {}           # CityMaterials library
var L: CityLayout
var river: RiverBuilder
var _blocked_rects: Array[Rect2] = [Rect2(0, 96, 24, 24), Rect2(-32, 104, 24, 16)]
const HOME_LOT := Rect2(-104, 16, 8, 16)   # the safe house: 8 x 16 m, east door onto the piazza

var spawn_pos := Vector3(-86, 1, 22)
var spawn_yaw := 90.0   # degrees
var club_door := Vector3.INF
var club_floor := Vector3.INF
var club_ledger := Vector3.INF
var club_label_pos := Vector3.INF
var club_seats: Array = []
var buildings: Array = []   # {pos, size, info} for every generated building (tests, AI)


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	_lib = CityMaterials.build()
	_setup_overrides()
	L = CityLayout.new()
	L.build()
	_reserve_home()
	_reserve_landmarks()
	_build_ground()
	_build_duomo()
	_build_duomo_interior()
	_build_campanile()
	_build_baptistery()
	LandmarkBuilder.new().build(self)
	_build_city()
	ClubBuilder.build(self)
	_build_street_ends()
	_build_boundary()
	_build_cover()
	_build_signoria()
	_build_courtyards()
	_build_lamps()
	_build_occupation()
	_build_rubble()
	_build_laundry()
	_build_people()
	print("Florence built in %d ms" % (Time.get_ticks_msec() - t0))


# ---------------------------------------------------------------- layout

func _reserve_home() -> void:
	# the safe house lot is always building ground, even if an alley wandered through
	for i in CityLayout.NX:
		for j in CityLayout.NZ:
			if HOME_LOT.has_point(L.center(i, j)):
				L.t[L.idx(i, j)] = CityLayout.BLD


func _reserve_landmarks() -> void:
	# the church footprints are hand built: keep the lot packer off them
	for key in LandmarkBuilder.SITES:
		var r: Rect2 = LandmarkBuilder.SITES[key]
		for i in CityLayout.NX:
			for j in CityLayout.NZ:
				if r.has_point(L.center(i, j)):
					L.t[L.idx(i, j)] = CityLayout.SHOPS
		_blocked_rects.append(r)


var _plan_tex: ImageTexture


## The street plan as a texture (open ground pale, water blue, buildings dark), for the minimap and map screen.
func plan_texture() -> ImageTexture:
	if _plan_tex == null:
		_plan_tex = ImageTexture.create_from_image(L.make_image(4))
	return _plan_tex


func _is_open(p: Vector2) -> bool:
	return L.is_open(p)


# ---------------------------------------------------------------- helpers

func _mat(color: Color) -> Material:
	if _override.has(color):
		return _override[color]
	if _mats.has(color):
		return _mats[color]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	_mats[color] = m
	return m


## Visible from inside as well as outside (used for the dome, which you can look up into).
func _mat_two_sided(color: Color) -> Material:
	if _override_ds.has(color):
		return _override_ds[color]
	var key := Vector4(color.r, color.g, color.b, 99.0)
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[key] = m
	return m


func _wall_mat(color: Color) -> StandardMaterial3D:
	if _wall_mats.has(color):
		return _wall_mats[color]
	var m := CityMaterials.triplanar("stone_ashlar", 4.0, 0.9, color * 1.25)
	_wall_mats[color] = m
	return m


func _body(pos: Vector3, mesh: Mesh, shape: Shape3D, mat: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.add_to_group("handhold")
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	add_child(body)
	return body


## Solid box. `bottom` is the center of the bottom face.
func _box_m(bottom: Vector3, size: Vector3, mat: Material) -> StaticBody3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var shape := BoxShape3D.new()
	shape.size = size
	return _body(bottom + Vector3(0, size.y / 2.0, 0), mesh, shape, mat)


func _box(bottom: Vector3, size: Vector3, color: Color, yaw: float = 0.0) -> StaticBody3D:
	var b := _box_m(bottom, size, _mat(color))
	b.rotation_degrees.y = yaw
	return b


## Visual-only box (no collision). `center` is the middle of the box.
func _deco(center: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = _mat(color)
	mi.position = center
	add_child(mi)
	return mi


## Cylinder / cone / tapered tower with `seg` sides. `bottom` is the center of the bottom face.
func _cyl(bottom: Vector3, r_bottom: float, r_top: float, h: float, seg: int, color: Color,
		solid: bool = true, yaw: float = 0.0, two_sided: bool = false) -> Node3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = r_bottom
	mesh.top_radius = r_top
	mesh.height = h
	mesh.radial_segments = seg
	mesh.rings = 1
	var pos := bottom + Vector3(0, h / 2.0, 0)
	var mat := _mat_two_sided(color) if two_sided else _mat(color)
	var node: Node3D
	if solid:
		node = _body(pos, mesh, mesh.create_convex_shape(), mat)
	else:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.position = pos
		add_child(mi)
		node = mi
	node.rotation_degrees.y = yaw
	return node


func _ball(center: Vector3, radius: float, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mi.mesh = mesh
	mi.material_override = _mat(color)
	mi.position = center
	add_child(mi)


## Gable roof. Ridge runs along X when `ridge_x`, otherwise along Z.
func _roof(bottom: Vector3, along: float, across: float, h: float, ridge_x: bool,
		color: Color, parent: Node3D = null) -> void:
	var pm := PrismMesh.new()
	pm.size = Vector3(across, h, along)
	var pos := bottom + Vector3(0, h / 2.0, 0)
	if parent:
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		mi.material_override = _mat(color)
		if ridge_x:
			mi.rotation_degrees.y = 90.0
		mi.position = pos
		parent.add_child(mi)
	else:
		# landmark roofs are solid, so you can climb up and run along them
		var body := _body(pos, pm, pm.create_convex_shape(), _mat(color))
		if ridge_x:
			body.rotation_degrees.y = 90.0


# ---------------------------------------------------------------- textures & ground

func _setup_overrides() -> void:
	# The cathedral and landmarks are built from a handful of palette colours; swap
	# those for real textures so they read as marble, stone and terracotta.
	_override[MARBLE] = CityMaterials.triplanar("marble_white", 5.0, 0.35)
	_override[GREEN] = CityMaterials.triplanar("marble_green", 5.0, 0.35)
	_override[PINK] = CityMaterials.triplanar("marble_pink", 5.0, 0.35)
	_override[TERRACOTTA] = CityMaterials.triplanar("roof_tile", 3.0, 0.75)
	_override_ds[TERRACOTTA] = CityMaterials.triplanar("roof_tile", 3.0, 0.75)
	_override_ds[TERRACOTTA].cull_mode = BaseMaterial3D.CULL_DISABLED
	_override_ds[MARBLE] = CityMaterials.triplanar("marble_white", 5.0, 0.35)
	_override_ds[MARBLE].cull_mode = BaseMaterial3D.CULL_DISABLED
	_override[Color(0.45, 0.34, 0.22)] = CityMaterials.triplanar("wood_planks", 1.2, 0.7)
	_override[Color(0.40, 0.30, 0.20)] = CityMaterials.triplanar("wood_planks", 1.2, 0.7, Color(0.85, 0.8, 0.75))
	_override[RUBBLE_STONE] = CityMaterials.triplanar("stone_ashlar", 2.0, 0.95, Color(0.85, 0.8, 0.72))
	_override[RUBBLE_BRICK] = CityMaterials.triplanar("brick", 1.5, 0.95)
	_override[PV_STONE] = CityMaterials.triplanar("stone_ashlar", 4.0, 0.9, Color(0.98, 0.82, 0.64))
	_override[LOGGIA_STONE] = CityMaterials.triplanar("stone_ashlar", 4.0, 0.9, Color(1.1, 1.05, 0.95))
	_override[PV_DARK] = CityMaterials.triplanar("stone_ashlar", 4.0, 0.9, Color(0.8, 0.68, 0.52))
	_override[Color(0.78, 0.74, 0.68)] = CityMaterials.triplanar("stone_paving", 4.0, 0.8)
	_override[Color(0.82, 0.78, 0.72)] = CityMaterials.triplanar("stone_paving", 4.0, 0.7)
	_override[Color(0.38, 0.25, 0.15)] = CityMaterials.triplanar("wood_planks", 2.0, 0.7)


func _build_ground() -> void:
	river = RiverBuilder.new()
	river.build(self, L)
	# Pale paving slabs around the cathedral
	_deco(Vector3(10, 0.03, 0), Vector3(104, 0.06, 70), Color(0.78, 0.74, 0.68))
	_build_paving()


const PAVING := ["flagstone", "setts", "cobble_dark", "cobble_warm", ""]   # "" = the plain cobble underneath


## Every street gets its own surface: big irregular flagstones, running-bond setts, dark or warm cobbles. Each cell
## is tinted a little differently, so the lanes read as patched and worn instead of one repeating texture.
func _build_paving() -> void:
	var mats := {}
	var sts := {}
	for k in ["flagstone", "setts", "cobble_dark", "cobble_warm", "stone_paving"]:
		var m := CityMaterials.triplanar(k, 4.0, 0.9)
		m.vertex_color_use_as_albedo = true
		mats[k] = m
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		sts[k] = st
	var rng := RandomNumberGenerator.new()
	rng.seed = 1291
	for i in CityLayout.NX:
		for j in CityLayout.NZ:
			var k0 := L.idx(i, j)
			if L.t[k0] != CityLayout.OPEN:
				continue
			var sid: int = L.street_id[k0]
			var key: String
			if sid == 0:
				key = "flagstone"
			elif sid >= 250:
				key = ["cobble_dark", "setts"][sid % 2]
			else:
				key = PAVING[sid % PAVING.size()]
			if key == "":
				continue
			var x0 := L.X0 + CELL * i
			var z0 := L.Z0 + CELL * j
			var v := rng.randf_range(0.82, 1.08)
			var col := Color(v, v * rng.randf_range(0.96, 1.0), v * rng.randf_range(0.92, 1.0))
			var st: SurfaceTool = sts[key]
			st.set_normal(Vector3.UP)
			st.set_color(col)
			for p in [Vector3(x0, 0.02, z0), Vector3(x0 + CELL, 0.02, z0), Vector3(x0 + CELL, 0.02, z0 + CELL),
					Vector3(x0, 0.02, z0), Vector3(x0 + CELL, 0.02, z0 + CELL), Vector3(x0, 0.02, z0 + CELL)]:
				st.add_vertex(p)
	for k in sts:
		var mesh: ArrayMesh = (sts[k] as SurfaceTool).commit()
		if mesh.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mats[k]
		mi.name = "Paving_" + k
		add_child(mi)


# ---------------------------------------------------------------- the Duomo

## Solid wall slab from x0..x1, z0..z1, standing on y0 and `h` tall.
func _wall(x0: float, x1: float, z0: float, z1: float, h: float,
		color: Color = MARBLE, y0: float = 0.0) -> StaticBody3D:
	return _box(Vector3((x0 + x1) / 2.0, y0, (z0 + z1) / 2.0), Vector3(x1 - x0, h, z1 - z0), color)


func _build_duomo() -> void:
	var nave_len := NAVE_X1 - NAVE_X0
	var nave_cx := (NAVE_X0 + NAVE_X1) / 2.0
	var hw := NAVE_HALF_WIDTH
	var w := hw * 2.0
	var iw := hw - WALL
	var th := TRANSEPT_HALF
	var ceil_y := NAVE_HEIGHT - WALL
	var cx := CROSSING_X

	# --- Walls: the cathedral is hollow. Walk in through the three west doors.
	for s in [-1.0, 1.0]:
		# nave side walls
		_wall(NAVE_X0, NAVE_X1, minf(s * hw, s * iw), maxf(s * hw, s * iw), NAVE_HEIGHT)
		# transept west / east walls on either side of the nave and choir openings
		var a := minf(s * iw, s * (th - WALL))
		var b := maxf(s * iw, s * (th - WALL))
		_wall(NAVE_X1, NAVE_X1 + WALL, a, b, NAVE_HEIGHT)
		_wall(30.0 - WALL, 30.0, a, b, NAVE_HEIGHT)
		# transept end walls (the round tribunes sit behind them)
		_wall(NAVE_X1, 30.0, minf(s * (th - WALL), s * th), maxf(s * (th - WALL), s * th), NAVE_HEIGHT)
		# choir side walls
		_wall(30.0, 40.0, minf(s * hw, s * iw), maxf(s * hw, s * iw), CHOIR_HEIGHT)
	_wall(40.0, 40.0 + WALL, -hw, hw, CHOIR_HEIGHT)  # east end wall

	# --- Ceilings, with an opening under the dome
	_box(Vector3(nave_cx, ceil_y, 0), Vector3(nave_len, WALL, w), MARBLE)
	_box(Vector3(35, CHOIR_HEIGHT - WALL, 0), Vector3(10, WALL, w), MARBLE)
	_wall(NAVE_X1, 30.0, -th, -8.0, WALL, MARBLE, ceil_y)
	_wall(NAVE_X1, 30.0, 8.0, th, WALL, MARBLE, ceil_y)
	_wall(NAVE_X1, 10.0, -8.0, 8.0, WALL, MARBLE, ceil_y)
	_wall(26.0, 30.0, -8.0, 8.0, WALL, MARBLE, ceil_y)

	# --- Roofs
	_roof(Vector3(nave_cx, NAVE_HEIGHT, 0), nave_len + 1.0, w, 5.0, true, TERRACOTTA)
	_roof(Vector3(35, CHOIR_HEIGHT, 0), 11.0, w, 4.5, true, TERRACOTTA)
	for s in [-1.0, 1.0]:
		_deco(Vector3(cx, NAVE_HEIGHT + 0.2, s * 11.5), Vector3(24, 0.4, 7.0), TERRACOTTA)

	# --- Marble stripes along the nave sides
	var stripe_ys: Array[float] = [2.0, 5.0, 8.0, 11.0, 14.0, 17.0, 20.0]
	for i in stripe_ys.size():
		var col := GREEN if i % 2 == 0 else PINK
		for s in [-1.0, 1.0]:
			_deco(Vector3(nave_cx, stripe_ys[i], s * (hw + 0.15)), Vector3(nave_len, 1.1, 0.3), col)

	# --- Round tribunes behind the transept ends and the choir
	for s in [-1.0, 1.0]:
		var c := Vector3(cx, 0, s * 27.0)
		_cyl(c, 12.0, 12.0, 20.0, 8, MARBLE)
		_cyl(c + Vector3(0, 20, 0), 12.6, 0.4, 7.0, 8, TERRACOTTA)
	_cyl(Vector3(49, 0, 0), 9.0, 9.0, 18.0, 8, MARBLE)
	_cyl(Vector3(49, 18, 0), 9.6, 0.4, 6.5, 8, TERRACOTTA)

	# --- Brunelleschi's dome: hollow, so you can look up into it from the crossing
	_cyl(Vector3(cx, NAVE_HEIGHT, 0), 13.5, 13.5, 8.0, 8, MARBLE, true, 0.0, true)
	_cyl(Vector3(cx, 32, 0), 13.5, 2.6, 26.0, 8, TERRACOTTA, true, 0.0, true)
	_cyl(Vector3(cx, 58, 0), 2.6, 2.4, 8.0, 8, MARBLE)
	_cyl(Vector3(cx, 66, 0), 2.6, 0.3, 3.0, 8, MARBLE, false)
	_ball(Vector3(cx, 70.0, 0), 1.1, GOLD)
	_deco(Vector3(cx, 72.6, 0), Vector3(0.3, 3.0, 0.3), GOLD)
	_deco(Vector3(cx, 73.2, 0), Vector3(2.0, 0.3, 0.3), GOLD)

	# --- West facade with three open doorways (centre 5 m x 11 m, sides 3.5 m x 8 m)
	var fx := NAVE_X0 - WALL
	var fxc := NAVE_X0 - 0.6
	for s in [-1.0, 1.0]:
		_wall(fx, NAVE_X0, minf(s * 2.5, s * 4.5), maxf(s * 2.5, s * 4.5), 34.0)
		_wall(fx, NAVE_X0, minf(s * 4.5, s * 5.75), maxf(s * 4.5, s * 5.75), 28.0)
		_wall(fx, NAVE_X0, minf(s * 9.25, s * 11.5), maxf(s * 9.25, s * 11.5), 28.0)
		_wall(fx, NAVE_X0, minf(s * 5.75, s * 9.25), maxf(s * 5.75, s * 9.25), 20.0, MARBLE, 8.0)
		_roof(Vector3(fxc, 28.0, s * 8.0), 1.2, 7.0, 3.5, true, MARBLE)
	_wall(fx, NAVE_X0, -2.5, 2.5, 23.0, MARBLE, 11.0)
	_roof(Vector3(fxc, 34.0, 0), 1.2, 9.0, 5.0, true, MARBLE)
	var fy_bands: Array[float] = [12.5, 16.5, 25.5, 29.5]
	for i in fy_bands.size():
		var col := GREEN if i % 2 == 0 else PINK
		_deco(Vector3(fxc - 0.65, fy_bands[i], 0), Vector3(0.3, 1.0, w), col)
	# Rose window
	var ring := MeshInstance3D.new()
	var ring_mesh := CylinderMesh.new()
	ring_mesh.top_radius = 3.0
	ring_mesh.bottom_radius = 3.0
	ring_mesh.height = 0.3
	ring.mesh = ring_mesh
	ring.material_override = _mat(Color(0.92, 0.9, 0.85))
	ring.rotation_degrees.z = 90.0
	ring.position = Vector3(fxc - 0.7, 21.0, 0)
	add_child(ring)
	var glass := MeshInstance3D.new()
	var glass_mesh := CylinderMesh.new()
	glass_mesh.top_radius = 2.3
	glass_mesh.bottom_radius = 2.3
	glass_mesh.height = 0.4
	glass.mesh = glass_mesh
	glass.material_override = _mat(Color(0.20, 0.25, 0.42))
	glass.rotation_degrees.z = 90.0
	glass.position = Vector3(fxc - 0.75, 21.0, 0)
	add_child(glass)


func _build_duomo_interior() -> void:
	var floor_col := Color(0.82, 0.78, 0.72)
	_deco(Vector3(-17, 0.05, 0), Vector3(46, 0.1, 2.0 * (NAVE_HALF_WIDTH - WALL)), floor_col)
	_deco(Vector3(18, 0.05, 0), Vector3(24, 0.1, 2.0 * (TRANSEPT_HALF - WALL)), floor_col)
	_deco(Vector3(35, 0.05, 0), Vector3(10, 0.1, 2.0 * (NAVE_HALF_WIDTH - WALL)), Color(0.78, 0.60, 0.58))

	# Nave pillars (double as cover)
	for i in 5:
		for s in [-1.0, 1.0]:
			_box(Vector3(-34.0 + i * 8.0, 0, s * 6.5), Vector3(1.4, 22.8, 1.4), MARBLE)
	# Pews
	var wood := Color(0.38, 0.25, 0.15)
	for i in 14:
		for s in [-1.0, 1.0]:
			_box(Vector3(-36.0 + i * 2.2, 0, s * 3.9), Vector3(0.7, 0.95, 3.2), wood)
	# High altar under the dome, and the choir altar
	_box(Vector3(CROSSING_X, 0, 0), Vector3(3.0, 1.2, 3.0), MARBLE)
	_box(Vector3(35, 0, 0), Vector3(2.4, 1.2, 6.0), MARBLE)
	_deco(Vector3(37, 2.4, 0), Vector3(0.3, 2.4, 0.3), GOLD)
	_deco(Vector3(37, 3.0, 0), Vector3(0.3, 0.3, 1.4), GOLD)

	# Warm candle-ish light so the inside isn't black
	var spots: Array[Vector3] = [
		Vector3(-32, 12, 0), Vector3(-16, 12, 0), Vector3(0, 12, 0),
		Vector3(18, 16, 0), Vector3(36, 10, 0),
		Vector3(18, 12, -10), Vector3(18, 12, 10),
	]
	for p in spots:
		var lamp := OmniLight3D.new()
		lamp.position = p
		lamp.light_color = Color(1.0, 0.82, 0.55)
		lamp.light_energy = 2.5
		lamp.omni_range = 22.0
		add_child(lamp)




# ---------------------------------------------------------------- Giotto's bell tower

func _build_campanile() -> void:
	var c := Vector3(-34, 0, 22)
	var s := 8.7
	_box(c, Vector3(s, 51.0, s), MARBLE)
	var band_ys: Array[float] = [6.0, 12.0, 18.0, 24.0, 30.0, 36.0, 42.0]
	for i in band_ys.size():
		var col := GREEN if i % 2 == 0 else PINK
		_deco(Vector3(c.x, band_ys[i], c.z), Vector3(s + 0.3, 1.0, s + 0.3), col)
	var half := s / 2.0 + 0.05
	var win_ys: Array[float] = [14.0, 22.0, 30.0, 38.0, 46.0]
	for y in win_ys:
		_deco(Vector3(c.x + half, y, c.z), Vector3(0.3, 4.5, 2.0), DARK)
		_deco(Vector3(c.x - half, y, c.z), Vector3(0.3, 4.5, 2.0), DARK)
		_deco(Vector3(c.x, y, c.z + half), Vector3(2.0, 4.5, 0.3), DARK)
		_deco(Vector3(c.x, y, c.z - half), Vector3(2.0, 4.5, 0.3), DARK)
	_deco(Vector3(c.x, 51.5, c.z), Vector3(s + 1.0, 1.0, s + 1.0), Color(0.45, 0.42, 0.40))


# ---------------------------------------------------------------- San Giovanni

func _build_baptistery() -> void:
	var c := Vector3(-68, 0, 0)
	var yaw := 22.5  # rotate so a flat face points east at the cathedral
	_cyl(c, 7.7, 7.7, 12.0, 8, MARBLE, true, yaw)
	for y in [2.5, 6.0, 9.5]:
		_cyl(c + Vector3(0, y, 0), 7.85, 7.85, 0.8, 8, GREEN, false, yaw)
	_cyl(c + Vector3(0, 12, 0), 7.75, 2.2, 6.0, 8, Color(0.50, 0.53, 0.50), true, yaw)
	_cyl(c + Vector3(0, 18, 0), 1.8, 1.6, 3.0, 8, MARBLE, false, yaw)
	_ball(c + Vector3(0, 21.8, 0), 0.8, GOLD)
	# Gates of Paradise, facing the Duomo
	_deco(c + Vector3(7.2, 3.2, 0), Vector3(0.4, 6.4, 3.4), GOLD)


# ---------------------------------------------------------------- the surrounding city

func _cell_center(ix: int, iz: int) -> Vector2:
	return L.center(ix, iz)


## True if (ix, iz) is open ground a door can open onto: a street, square or quay, not a landmark's footprint.
func _door_open(ix: int, iz: int) -> bool:
	if L.type_at(ix, iz) != CityLayout.OPEN:
		return false
	var c := L.center(ix, iz)
	for r in _blocked_rects:
		if r.has_point(c):
			return false
	return true


## Special districts get bigger, grander buildings.
func _district(c: Vector2) -> String:
	if Rect2(-112, 316, 148, 28).has_point(c):
		return "pitti"
	if Rect2(-48, 120, 28, 72).has_point(c) or Rect2(-4, 120, 24, 70).has_point(c):
		return "uffizi"
	return ""


func _merge_spans(spans: Array, lo: float, hi: float) -> Array:
	var out: Array = []
	spans.sort_custom(func(a, b): return a.x < b.x)
	for sp in spans:
		var v := Vector2(maxf(lo, sp.x), minf(hi, sp.y))
		if not out.is_empty() and v.x <= (out[out.size() - 1] as Vector2).y + 0.01:
			var prev: Vector2 = out[out.size() - 1]
			out[out.size() - 1] = Vector2(prev.x, maxf(prev.y, v.y))
		else:
			out.append(v)
	return out


func _lot_free(taken: PackedByteArray, ix: int, iz: int, lw: int, ld: int) -> bool:
	for a in lw:
		for b in ld:
			if L.type_at(ix + a, iz + b) != CityLayout.BLD or taken[L.idx(ix + a, iz + b)] == 1:
				return false
	return true


func _build_city() -> void:
	var factory := BuildingFactory.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1944
	var taken := PackedByteArray()
	taken.resize(CityLayout.NX * CityLayout.NZ)
	var plasters: Array[String] = ["ochre", "terracotta", "cream", "pink", "sage", "rust", "gray", "yellow"]
	var shutters: Array[String] = ["shutter_green", "shutter_green", "shutter_brown", "shutter_gray", "shutter_blue", "shutter_red"]
	var count := 0
	var hollow_count := 0
	var churches := 0
	var home_cell := L.cell_of(HOME_LOT.position + Vector2(0.5, 0.5))
	# the safe house lot (2 x 4 cells from its corner) is never eaten by a neighbour's lot
	for a in 2:
		for b in 4:
			taken[L.idx(home_cell.x + a, home_cell.y + b)] = 1
	for ix in CityLayout.NX:
		for iz in CityLayout.NZ:
			var is_home := ix == home_cell.x and iz == home_cell.y
			if L.type_at(ix, iz) != CityLayout.BLD or (taken[L.idx(ix, iz)] == 1 and not is_home):
				continue
			var cpos := L.center(ix, iz)
			var district := _district(cpos)
			var lw := 2
			var ld := 2
			if is_home:
				lw = 2
				ld = 4
			else:
				match district:
					"pitti":
						lw = 8
						ld = 7
					"uffizi":
						lw = 7
						ld = rng.randi_range(4, 6)
					_:
						lw = [2, 2, 3, 3, 4, 4, 5][rng.randi() % 7]
						ld = [2, 2, 3, 3, 4, 5][rng.randi() % 6]
				# shrink until it fits; the home lot is reserved so it can't be eaten by a neighbour
				while not _lot_free(taken, ix, iz, lw, ld):
					if lw >= ld and lw > 2:
						lw -= 1
					elif ld > 2:
						ld -= 1
					elif lw > 1:
						lw -= 1
					elif ld > 1:
						ld -= 1
					else:
						break
			for a in lw:
				for b in ld:
					taken[L.idx(ix + a, iz + b)] = 1

			# which stretches of each face look onto open ground (in that face's own u coordinate)
			var fw := CELL * lw - 0.2
			var fd := CELL * ld - 0.2
			var open := {"n": false, "s": false, "e": false, "w": false}
			var raw := {"n": [], "s": [], "e": [], "w": []}
			for a in lw:
				if _door_open(ix + a, iz - 1):
					open["n"] = true
					raw["n"].append(Vector2(fw - (a + 1) * CELL, fw - a * CELL))
				if _door_open(ix + a, iz + ld):
					open["s"] = true
					raw["s"].append(Vector2(a * CELL, (a + 1) * CELL))
			for b in ld:
				if _door_open(ix - 1, iz + b):
					open["w"] = true
					raw["w"].append(Vector2(b * CELL, (b + 1) * CELL))
				if _door_open(ix + lw, iz + b):
					open["e"] = true
					raw["e"].append(Vector2(fd - (b + 1) * CELL, fd - b * CELL))
			var open_u := {
				"n": _merge_spans(raw["n"], 0.0, fw), "s": _merge_spans(raw["s"], 0.0, fw),
				"e": _merge_spans(raw["e"], 0.0, fd), "w": _merge_spans(raw["w"], 0.0, fd),
			}
			var any_open: bool = open["n"] or open["s"] or open["e"] or open["w"]
			var hollow: bool = any_open and lw >= 2 and ld >= 2
			if not hollow:
				open = {"n": false, "s": false, "e": false, "w": false}
				open_u = {"n": [], "s": [], "e": [], "w": []}

			var w := fw
			var d := fd
			var style := "casa"
			var rr := rng.randf()
			var longest := maxi(lw, ld)
			var shortest := mini(lw, ld)
			if hollow:
				if district == "pitti" or district == "uffizi":
					style = "palazzo"
				elif longest >= 4:
					if rr < 0.14 and churches < 12 and shortest >= 3:
						style = "chiesa"
						churches += 1
					else:
						style = "palazzo" if rr < 0.55 else ("bottega" if rr < 0.8 else "casa")
				else:
					if rr < 0.50:
						style = "casa"
					elif rr < 0.72:
						style = "bottega"
					elif rr < 0.82:
						style = "torre"
					else:
						style = "palazzo"
			var floors := 3
			match style:
				"casa", "palazzo":
					floors = rng.randi_range(3, 4)
				"torre":
					floors = rng.randi_range(5, 6)
			if district == "pitti":
				floors = 4
			elif district == "uffizi":
				floors = 4
			if not hollow:
				floors = rng.randi_range(3, 5)
			if absf(cpos.x) > 100.0 or cpos.y < -100.0 or cpos.y > 300.0:
				floors += 1  # taller skyline at the edge of the map

			var roof := "gable"
			var rf := rng.randf()
			match style:
				"chiesa":
					roof = "gable"
				"palazzo":
					roof = "gable" if rf < 0.45 else "flat"
				"torre":
					roof = "flat"
				"bottega":
					roof = "gable" if rf < 0.7 else "flat"
				_:
					roof = "gable" if rf < 0.7 else "flat"
			if district == "pitti" or district == "uffizi":
				roof = "flat"

			var spec := {
				"w": w, "d": d, "floors": floors, "style": style,
				"color": ("cream" if style == "chiesa" else plasters[rng.randi() % plasters.size()]),
				"shutter": shutters[rng.randi() % shutters.size()],
				"roof": roof, "open": open, "open_u": open_u, "hollow": hollow,
				"balcony": hollow and rng.randf() < (0.6 if style == "palazzo" else (0.0 if style == "bottega" else 0.35)),
				"pilasters": rng.randf() < (0.9 if style == "palazzo" or style == "torre" else 0.35),
				"ridge_x": (w > d) or (w == d and rng.randf() < 0.5),
				"seed": rng.randi(),
			}
			if district == "pitti":
				spec["color"] = "gray"
			elif district == "uffizi":
				spec["color"] = "cream"
			if is_home:
				style = "casa"
				spec["style"] = "casa"
				spec["floors"] = 3
				spec["roof"] = "gable"
				spec["home"] = true
				spec["force_door"] = "e"
				spec["balcony"] = false
				spec["pilasters"] = true
				spec["color"] = "ochre"
				spec["ridge_x"] = false
			var node := factory.build(spec, _lib)
			node.position = Vector3(L.X0 + CELL * ix + 0.1, 0, L.Z0 + CELL * iz + 0.1)
			add_child(node)
			var binfo := factory.info()
			binfo["pos"] = node.position
			binfo["style"] = style
			binfo["hollow"] = hollow
			binfo["node"] = node
			buildings.append(binfo)
			if hollow:
				_spawn_extras(node, binfo, rng)
			if is_home:
				_furnish_home(node, binfo)
			count += 1
			if hollow:
				hollow_count += 1
	print("Buildings: %d (%d with interiors)" % [count, hollow_count])








func _build_street_ends() -> void:
	# sandbag barricades where a street runs into the edge of the map
	var runs: Array = []
	for edge in 4:
		var run_start := -1
		var n := CityLayout.NX if edge < 2 else CityLayout.NZ
		for k in n + 1:
			var i := k if edge < 2 else (0 if edge == 2 else CityLayout.NX - 1)
			var j := (0 if edge == 0 else CityLayout.NZ - 1) if edge < 2 else k
			var open := k < n and L.type_at(i, j) == CityLayout.OPEN
			if open and run_start < 0:
				run_start = k
			elif not open and run_start >= 0:
				runs.append([edge, run_start, k - 1])
				run_start = -1
	for r in runs:
		var edge: int = r[0]
		var len_m: float = (int(r[2]) - int(r[1]) + 1) * CELL
		var mid: float = (int(r[1]) + int(r[2]) + 1) * 0.5 * CELL
		var pos := Vector3.ZERO
		var size := Vector3.ZERO
		match edge:
			0:
				pos = Vector3(CityLayout.X0 + mid, 0, CityLayout.Z0 + 0.6)
				size = Vector3(len_m, 3.4, 1.2)
			1:
				pos = Vector3(CityLayout.X0 + mid, 0, CityLayout.Z0 + CityLayout.NZ * CELL - 0.6)
				size = Vector3(len_m, 3.4, 1.2)
			2:
				pos = Vector3(CityLayout.X0 + 0.6, 0, CityLayout.Z0 + mid)
				size = Vector3(1.2, 3.4, len_m)
			_:
				pos = Vector3(CityLayout.X0 + CityLayout.NX * CELL - 0.6, 0, CityLayout.Z0 + mid)
				size = Vector3(1.2, 3.4, len_m)
		_box(pos, size, SANDBAG)
		_deco(pos + Vector3(0, 4.0, 0), Vector3(size.x, 1.2, size.z) if edge < 2 else Vector3(size.x, 1.2, size.z), DARK)


func _build_boundary() -> void:
	# Invisible walls so nobody leaves the map, however they get over a barricade.
	var cx := CityLayout.X0 + CityLayout.NX * CELL * 0.5
	var cz := CityLayout.Z0 + CityLayout.NZ * CELL * 0.5
	var hx := CityLayout.NX * CELL * 0.5
	var hz := CityLayout.NZ * CELL * 0.5
	var walls := [
		[Vector3(cx, 40, cz + hz + 2.0), Vector3(2.0 * hx + 8, 80, 4)],
		[Vector3(cx, 40, cz - hz - 2.0), Vector3(2.0 * hx + 8, 80, 4)],
		[Vector3(cx + hx + 2.0, 40, cz), Vector3(4, 80, 2.0 * hz + 8)],
		[Vector3(cx - hx - 2.0, 40, cz), Vector3(4, 80, 2.0 * hz + 8)],
	]
	for w in walls:
		var body := StaticBody3D.new()
		body.position = w[0]
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = w[1]
		cs.shape = shape
		body.add_child(cs)
		add_child(body)


# ---------------------------------------------------------------- cover for the fights to come

func _build_cover() -> void:
	# [x, z, length, yaw]: sandbag walls ringing the piazza
	var walls: Array = [
		[-84.0, 10.0, 5.0, 0.0], [-84.0, -10.0, 5.0, 0.0],
		[-56.0, 20.0, 4.0, 0.0], [-56.0, -20.0, 4.0, 0.0],
		[-30.0, -34.0, 6.0, 0.0], [0.0, -34.0, 6.0, 0.0], [36.0, -34.0, 6.0, 0.0],
		[-20.0, 34.0, 6.0, 0.0], [4.0, 36.0, 6.0, 0.0], [36.0, 34.0, 6.0, 0.0],
		[61.0, 10.0, 5.0, 90.0], [61.0, -10.0, 5.0, 90.0],
		# Signoria and the courtyards
		[-70.0, 102.0, 5.0, 0.0], [-34.0, 102.0, 5.0, 0.0], [10.0, 112.0, 4.0, 90.0],
		[78.0, -60.0, 3.0, 90.0], [90.0, -60.0, 3.0, 90.0], [68.0, 54.0, 4.0, 0.0],
	]
	for wl in walls:
		_box(Vector3(wl[0], 0, wl[1]), Vector3(wl[2], 1.3, 1.1), SANDBAG, wl[3])
	# Crates and a wrecked truck
	_box(Vector3(-60, 0, 26), Vector3(1.6, 1.6, 1.6), Color(0.45, 0.34, 0.22), 15.0)
	_box(Vector3(-58, 0, 27.5), Vector3(1.6, 1.6, 1.6), Color(0.45, 0.34, 0.22), -10.0)
	_box(Vector3(-59, 1.6, 26.5), Vector3(1.4, 1.4, 1.4), Color(0.40, 0.30, 0.20), 35.0)
	_box(Vector3(-70, 0, -30), Vector3(6.0, 2.6, 2.4), OLIVE, 20.0)
	_box(Vector3(-73.6, 0, -31.3), Vector3(2.2, 2.2, 2.4), OLIVE, 20.0)


# ---------------------------------------------------------------- Piazza della Signoria

## Ring of battlements around a square. `y` is the center height of each merlon.
func _crenellate(center: Vector3, half: float, y: float, color: Color) -> void:
	var step := 2.4
	var n := int(2.0 * half / step)
	for i in n + 1:
		var t := -half + i * step
		var offsets: Array[Vector3] = [
			Vector3(t, 0, -half), Vector3(t, 0, half),
			Vector3(-half, 0, t), Vector3(half, 0, t),
		]
		for o in offsets:
			_deco(center + o + Vector3(0, y, 0), Vector3(1.2, 1.4, 1.2), color)


func _fountain(pos: Vector3, r: float) -> void:
	_cyl(pos, r, r, 0.9, 16, LOGGIA_STONE)
	_cyl(pos + Vector3(0, 0.85, 0), r - 0.3, r - 0.3, 0.1, 16, WATER, false)
	_cyl(pos, r * 0.3, r * 0.22, r * 1.1, 12, LOGGIA_STONE)
	_deco(pos + Vector3(0, r * 1.1 + 0.8, 0), Vector3(0.8, 1.6, 0.8), MARBLE)


func _build_signoria() -> void:
	# Palazzo Vecchio: a fortress-palace with a battlemented top and the Arnolfo tower
	var c := Vector3(12, 0, 108)
	_box_m(c, Vector3(24, 22, 24), _wall_mat(PV_STONE))
	_deco(c + Vector3(0, 22.4, 0), Vector3(25.2, 0.8, 25.2), PV_DARK)
	_crenellate(c, 12.1, 23.5, PV_STONE)
	var t := Vector3(3.2, 0, 101.2)
	_deco(t + Vector3(0, 32.8, 0), Vector3(5.4, 20.0, 5.4), PV_STONE)
	_deco(t + Vector3(0, 44.0, 0), Vector3(8.0, 2.4, 8.0), PV_DARK)
	_crenellate(t, 3.9, 45.9, PV_STONE)
	_deco(t + Vector3(0, 49.2, 0), Vector3(4.4, 8.0, 4.4), PV_STONE)
	_cyl(t + Vector3(0, 53.2, 0), 3.4, 0.2, 5.0, 4, TERRACOTTA, false, 45.0)
	# A David by the door
	_box(Vector3(-1.6, 0, 104), Vector3(1.2, 1.8, 1.2), LOGGIA_STONE)
	_box(Vector3(-1.6, 1.8, 104), Vector3(0.7, 2.8, 0.5), MARBLE)
	# Fountain of Neptune
	_fountain(Vector3(-10, 0, 100), 4.0)

	# Loggia dei Lanzi: open arcade with statues, front facing north
	var xs: Array[float] = []
	for i in 4:
		xs.append(-26.3 + i * (17.7 / 3.0))
	for x in xs:
		_box(Vector3(x, 0, 109), Vector3(1.4, 8.0, 1.4), LOGGIA_STONE)
	for z in [113.5, 118.0]:
		_box(Vector3(xs[0], 0, z), Vector3(1.4, 8.0, 1.4), LOGGIA_STONE)
		_box(Vector3(xs[3], 0, z), Vector3(1.4, 8.0, 1.4), LOGGIA_STONE)
	_box(Vector3(-17.5, 0, 119.2), Vector3(19.4, 8.0, 1.2), LOGGIA_STONE)
	_box(Vector3(-17.5, 8.0, 114.2), Vector3(19.4, 1.2, 11.6), LOGGIA_STONE)
	_crenellate(Vector3(-17.5, 0, 114.2), 5.6, 9.9, LOGGIA_STONE)
	for x in [-23.0, -17.5, -12.0]:
		_box(Vector3(x, 0, 116.5), Vector3(1.0, 1.0, 1.0), LOGGIA_STONE)
		_box(Vector3(x, 1.0, 116.5), Vector3(0.6, 2.2, 0.6), BRONZE)


# ---------------------------------------------------------------- courtyards, bridges, lamps

func _tree(pos: Vector3) -> void:
	_cyl(pos, 0.25, 0.32, 3.6, 6, BARK)
	_ball(pos + Vector3(0, 5.0, 0), 2.3, LEAF)


func _stall(pos: Vector3, canopy: Color) -> void:
	_box(pos, Vector3(2.6, 1.0, 1.2), Color(0.45, 0.34, 0.22))
	for dx in [-1.2, 1.2]:
		_deco(pos + Vector3(dx, 1.2, -0.5), Vector3(0.12, 2.4, 0.12), DARK)
	_deco(pos + Vector3(0, 2.45, -0.2), Vector3(3.0, 0.12, 1.8), canopy)


func _build_courtyards() -> void:
	# Market courtyard off Via dei Calzaiuoli
	_fountain(Vector3(-76, 0, 60), 1.4)
	var canopies: Array[Color] = [Color(0.75, 0.2, 0.18), Color(0.9, 0.88, 0.8), Color(0.25, 0.45, 0.35)]
	for i in 3:
		_stall(Vector3(-82.0 + i * 6.0, 0, 54), canopies[i])
		_stall(Vector3(-82.0 + i * 6.0, 0, 66), canopies[(i + 1) % 3])
	# Cloister off Via dei Servi
	_fountain(Vector3(84, 0, -60), 1.4)
	for p in [Vector2(76, -68), Vector2(92, -68), Vector2(76, -52), Vector2(92, -52)]:
		_tree(Vector3(p.x, 0, p.y))
	# Fountain square off Via del Proconsolo
	_fountain(Vector3(68, 0, 60), 3.0)
	for p in [Vector2(60, 52), Vector2(76, 52), Vector2(60, 68), Vector2(76, 68)]:
		_tree(Vector3(p.x, 0, p.y))





func _lamp(pos: Vector3) -> void:
	_cyl(pos, 0.12, 0.12, 4.2, 6, DARK)
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.3
	mesh.height = 0.6
	mi.mesh = mesh
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.9, 0.6)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.8, 0.45)
	m.emission_energy_multiplier = 2.0
	mi.material_override = m
	mi.position = pos + Vector3(0, 4.4, 0)
	add_child(mi)


func _build_lamps() -> void:
	for x in [-76.0, -52.0, -20.0, 12.0, 44.0]:
		_lamp(Vector3(x, 0, -37))
	for x in [-76.0, -52.0, -12.0, 28.0, 52.0]:
		_lamp(Vector3(x, 0, 37))
	for z in [52.0, 68.0, 92.0]:
		_lamp(Vector3(-55.3, 0, z))
		_lamp(Vector3(-40.7, 0, z))
	for x in [-74.0, -36.0, -6.0]:
		_lamp(Vector3(x, 0, 100.5))


# ---------------------------------------------------------------- 1944: the occupation

const BANNER_RED := Color(0.55, 0.07, 0.07)
const PANZER_GRAY := Color(0.30, 0.31, 0.30)
const CAR_GRAY := Color(0.36, 0.38, 0.37)


## A hanging banner on a wall face. `face_x` true means the wall faces along X.
func _banner(pos: Vector3, face_x: bool) -> void:
	var size := Vector3(0.2, 8.0, 2.6) if face_x else Vector3(2.6, 8.0, 0.2)
	_deco(pos, size, BANNER_RED)
	var band := Vector3(0.24, 1.2, 2.6) if face_x else Vector3(2.6, 1.2, 0.24)
	_deco(pos + Vector3(0, -2.4, 0), band, DARK)


## Striped barrier across a street, guard hut and sandbags. `along_z`: the street runs north-south.
func _checkpoint(center: Vector3, street_w: float, along_z: bool) -> void:
	# the pole stops 1.2 m short of each kerb, so it never blocks a doorway on the street edge
	var span := street_w - 2.4
	var segs := 6
	var seg_len := span / segs
	for i in segs:
		var col := BANNER_RED if i % 2 == 0 else Color(0.9, 0.9, 0.88)
		var off := -span / 2.0 + seg_len * (i + 0.5)
		if along_z:
			_box(center + Vector3(off, 1.0, 0), Vector3(seg_len, 0.2, 0.2), col)
		else:
			_box(center + Vector3(0, 1.0, off), Vector3(0.2, 0.2, seg_len), col)
	# Posts at each end
	for s in [-1.0, 1.0]:
		var p := Vector3(s * span / 2.0, 0, 0) if along_z else Vector3(0, 0, s * span / 2.0)
		_box(center + p, Vector3(0.4, 1.6, 0.4), DARK)
	# Guard hut and sandbag nest to one side
	if along_z:
		_box(center + Vector3(-street_w / 2.0 + 1.8, 0, 3.0), Vector3(2.4, 2.6, 2.4), Color(0.45, 0.47, 0.42))
		_box(center + Vector3(street_w / 2.0 - 2.0, 0, 3.0), Vector3(3.5, 1.2, 1.0), SANDBAG)
	else:
		_box(center + Vector3(3.0, 0, -street_w / 2.0 + 1.8), Vector3(2.4, 2.6, 2.4), Color(0.45, 0.47, 0.42))
		_box(center + Vector3(3.0, 0, street_w / 2.0 - 2.0), Vector3(1.0, 1.2, 3.5), SANDBAG)


func _car(pos: Vector3, yaw: float) -> void:
	var body := _box(pos + Vector3(0, 0.4, 0), Vector3(3.6, 0.9, 1.7), CAR_GRAY, yaw)
	var cabin := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(1.7, 0.8, 1.5)
	cabin.mesh = cm
	cabin.material_override = _mat(Color(0.30, 0.32, 0.31))
	cabin.position = Vector3(-0.2, 0.85, 0)
	body.add_child(cabin)
	for dx in [-1.2, 1.2]:
		for dz in [-0.9, 0.9]:
			var wheel := MeshInstance3D.new()
			var wm := BoxMesh.new()
			wm.size = Vector3(0.7, 0.7, 0.2)
			wheel.mesh = wm
			wheel.material_override = _mat(DARK)
			wheel.position = Vector3(dx, -0.2, dz)
			body.add_child(wheel)


## A tank facing +X. Hull and turret are solid, so it works as big cover.
func _tank(pos: Vector3) -> void:
	_box(pos + Vector3(0, 0.5, 0), Vector3(7.0, 1.4, 3.0), PANZER_GRAY)
	for s in [-1.0, 1.0]:
		_box(pos + Vector3(0, 0, s * 1.8), Vector3(7.4, 1.1, 0.8), Color(0.18, 0.18, 0.17))
	_cyl(pos + Vector3(-0.3, 1.9, 0), 1.6, 1.4, 1.2, 8, PANZER_GRAY)
	_deco(pos + Vector3(3.2, 2.5, 0), Vector3(5.0, 0.35, 0.35), Color(0.22, 0.23, 0.22))


func _searchlight_tower(pos: Vector3) -> void:
	for dx in [-1.2, 1.2]:
		for dz in [-1.2, 1.2]:
			_box(pos + Vector3(dx, 0, dz), Vector3(0.3, 12.0, 0.3), BARK)
	_box(pos + Vector3(0, 12.0, 0), Vector3(3.4, 0.3, 3.4), DARK)
	_cyl(pos + Vector3(0, 12.3, 0), 0.9, 0.9, 1.3, 8, Color(0.35, 0.36, 0.34), false)


func _build_occupation() -> void:
	# Banners on Palazzo Vecchio's west face and the Loggia
	for z in [110.0, 116.0]:
		_banner(Vector3(-0.15, 15.0, z), true)
	_banner(Vector3(-17.5, 6.0, 119.2 - 0.7), false)
	# Checkpoints at the street mouths into the piazza
	_checkpoint(Vector3(-48, 0, 46), 16.0, true)
	_checkpoint(Vector3(44, 0, -46), 8.0, true)
	_checkpoint(Vector3(44, 0, 46), 8.0, true)
	# Vehicles
	_car(Vector3(20, 0, -32), 15.0)
	_car(Vector3(-62, 0, 34), -10.0)
	_car(Vector3(44, 0, 24), 20.0)
	_tank(Vector3(-52, 0, 108))
	_tank(Vector3(-50, 0, -22))
	_searchlight_tower(Vector3(-84, 0, -34))


# ---------------------------------------------------------------- bomb damage and street life

const RUBBLE_STONE := Color(0.55, 0.50, 0.44)
const RUBBLE_BRICK := Color(0.50, 0.25, 0.18)


func _rubble_pile(c: Vector3, rng: RandomNumberGenerator) -> void:
	# a mound of fallen masonry: bottom layers wide, top layers narrow, plus loose blocks
	var base_w := rng.randf_range(2.6, 3.8)
	var base_d := rng.randf_range(2.2, 3.2)
	var yaw := rng.randf_range(0.0, 180.0)
	var layers := rng.randi_range(2, 3)
	var y := 0.0
	var w := base_w
	var d := base_d
	for i in layers:
		var h := rng.randf_range(0.5, 0.8)
		var col := RUBBLE_BRICK if rng.randf() < 0.4 else RUBBLE_STONE
		_box(c + Vector3(rng.randf_range(-0.2, 0.2), y, rng.randf_range(-0.2, 0.2)), Vector3(w, h, d), col, yaw + rng.randf_range(-12.0, 12.0))
		y += h * 0.9
		w *= rng.randf_range(0.55, 0.75)
		d *= rng.randf_range(0.55, 0.75)
	for i in rng.randi_range(2, 5):
		var s := rng.randf_range(0.3, 0.8)
		var off := Vector3(rng.randf_range(-2.4, 2.4), 0, rng.randf_range(-2.4, 2.4))
		var col := RUBBLE_BRICK if rng.randf() < 0.5 else RUBBLE_STONE
		_box(c + off, Vector3(s * rng.randf_range(1.0, 2.0), s * 0.8, s), col, rng.randf_range(0.0, 180.0))
	# a fallen timber beam
	if rng.randf() < 0.6:
		_box(c + Vector3(0, y * 0.7, 0), Vector3(rng.randf_range(3.0, 4.5), 0.25, 0.3), BARK, yaw + 40.0)


func _build_rubble() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1943
	var placed := 0
	var tries := 0
	while placed < 60 and tries < 1500:
		tries += 1
		var x := rng.randf_range(-118.0, 118.0)
		var z := rng.randf_range(-118.0, 340.0)
		var p := Vector2(x, z)
		if not _is_open(p):
			continue
		# keep the Duomo, Signoria landmarks and spawn area clear
		var courtyard := Rect2(-88, 48, 24, 24).has_point(p) or Rect2(72, -72, 24, 24).has_point(p) or Rect2(56, 48, 24, 24).has_point(p)
		if courtyard or Rect2(-48, -34, 112, 68).has_point(p) or Rect2(-84, 94, 110, 24).has_point(p) or p.distance_to(Vector2(-100, 24)) < 16.0:
			continue
		# only where the ground right around is open (don't sit in a doorway)
		var ok := true
		for off in [Vector2(3.5, 0), Vector2(-3.5, 0), Vector2(0, 3.5), Vector2(0, -3.5)]:
			if not _is_open(p + off):
				ok = false
		if not ok:
			continue
		var near_door := false
		for b in buildings:
			if b.has("door_pos"):
				var dp: Vector3 = (b["pos"] as Vector3) + (b["door_pos"] as Vector3)
				if Vector2(dp.x, dp.z).distance_to(p) < 6.0:
					near_door = true
					break
		if near_door:
			continue
		_rubble_pile(Vector3(x, 0, z), rng)
		placed += 1
	print("Rubble piles: %d" % placed)


func _build_laundry() -> void:
	# washing lines strung across the narrow streets
	var rng := RandomNumberGenerator.new()
	rng.seed = 1946
	var cloths: Array[Color] = [Color(0.9, 0.9, 0.85), Color(0.35, 0.45, 0.65), Color(0.7, 0.25, 0.2), Color(0.85, 0.8, 0.55), Color(0.3, 0.5, 0.35)]
	var placed := 0
	for ix in CityLayout.NX:
		for iz in CityLayout.NZ:
			var c := _cell_center(ix, iz)
			if not _is_open(c) or rng.randf() > 0.03:
				continue
			var span_x := (not _is_open(c + Vector2(CELL, 0))) == false and false
			# a street running north-south has buildings to its east and west
			var walls_ew := (not _is_open(c + Vector2(CELL, 0))) and (not _is_open(c - Vector2(CELL, 0)))
			var walls_ns := (not _is_open(c + Vector2(0, CELL))) and (not _is_open(c - Vector2(0, CELL)))
			if not (walls_ew or walls_ns) or span_x:
				continue
			var y := rng.randf_range(8.0, 11.0)
			var half := CELL * 0.5
			var along_x := walls_ew
			var a := Vector3(c.x - half, y, c.y) if along_x else Vector3(c.x, y, c.y - half)
			var b := Vector3(c.x + half, y - 0.4, c.y) if along_x else Vector3(c.x, y - 0.4, c.y + half)
			var mid := (a + b) * 0.5
			var line := _deco(mid, Vector3(CELL, 0.03, 0.03) if along_x else Vector3(0.03, 0.03, CELL), DARK)
			line.rotation.z = atan2(b.y - a.y, CELL) if along_x else 0.0
			line.rotation.x = -atan2(b.y - a.y, CELL) if not along_x else 0.0
			for i in rng.randi_range(2, 5):
				var t := rng.randf_range(0.15, 0.85)
				var pos := a.lerp(b, t) - Vector3(0, 0.45, 0)
				_deco(pos, Vector3(0.55, 0.85, 0.03) if along_x else Vector3(0.03, 0.85, 0.55), cloths[rng.randi() % cloths.size()])
			placed += 1
	print("Laundry lines: %d" % placed)


# ---------------------------------------------------------------- things you can use

const SHOP_NAMES := {
	"armeria": ["Sergio", "Aldo", "Bruno"],
	"ferramenta": ["Piero", "Nello", "Gino"],
	"panetteria": ["Rosa", "Carla", "Pina"],
	"farmacia": ["Dottor Bassi", "Signora Neri", "Dottor Conti"],
}


## Ladders, roof hatches, shopkeepers and loot crates a building asked for, plus rooftop coins.
func _spawn_extras(node: Node3D, info: Dictionary, rng: RandomNumberGenerator) -> void:
	var ladder: Ladder = null
	var hatch: Trapdoor = null
	for e in info["extras"]:
		match String(e["type"]):
			"ladder":
				ladder = Ladder.create(e["base"], e["normal"], e["height"], e["exit"])
				node.add_child(ladder)
			"hatch":
				hatch = Trapdoor.create(e["pos"], e["basis"], e["length"], e["width"])
				# about two in five hatches are bolted: deterministic, and without touching the layout rng
				var hp: Vector3 = e["pos"]
				hatch.locked = (int(absf(hp.x + node.position.x) * 7.0) + int(absf(hp.z + node.position.z) * 3.0)) % 5 < 2
				node.add_child(hatch)
			"loot":
				node.add_child(LootCrate.create(e["pos"], e["size"]))
			"shop":
				var kind: String = e["kind"]
				var names: Array = SHOP_NAMES[kind]
				var shirt := Color(0.35 + rng.randf() * 0.3, 0.3 + rng.randf() * 0.2, 0.25 + rng.randf() * 0.2)
				var keeper := Person.create(names[rng.randi() % names.size()], e["keeper"], e["face"], shirt, [], kind, rng.randf() < 0.4)
				node.add_child(keeper)
			"light":
				var lt := OmniLight3D.new()
				lt.position = e["pos"]
				lt.light_color = Color(1.0, 0.82, 0.55)
				lt.light_energy = 1.4
				lt.omni_range = 7.5
				lt.shadow_enabled = false
				lt.distance_fade_enabled = true
				lt.distance_fade_begin = 22.0
				lt.distance_fade_length = 8.0
				node.add_child(lt)
			"label":
				var lab := Label3D.new()
				lab.text = String(e["text"])
				lab.font_size = 44
				lab.pixel_size = 0.0105
				lab.outline_size = 5
				lab.modulate = Color(0.95, 0.88, 0.7)
				lab.outline_modulate = (e["color"] as Color).darkened(0.4)
				lab.double_sided = false
				lab.shaded = false
				lab.position = e["pos"]
				var nn: Vector3 = e["normal"]
				lab.basis = Basis.looking_at(-nn, Vector3.UP)
				node.add_child(lab)
	if ladder != null:
		ladder.hatch = hatch
	# a coin or two on the roof as a reward for getting up there
	if bool(info["is_flat"]) and rng.randf() < 0.5:
		var w: float = info["w"]
		var d: float = info["d"]
		var h: float = info["h"]
		add_child(Coin.create(node.position + Vector3(w * rng.randf_range(0.45, 0.8), h + 0.9, d * rng.randf_range(0.3, 0.7)), 10 if rng.randf() < 0.7 else 25))


## The player's safe house: briefing boards, a map table, a supply chest, a radio and a contact.
func _furnish_home(node: Node3D, info: Dictionary) -> void:
	var w: float = info["w"]
	var d: float = info["d"]
	var east := Vector3(1, 0, 0)
	# the west wall has barred windows at 2, 6, 10 and 14 m; hang the boards between them
	node.add_child(Board.create(Vector3(0.56, 1.75, d * 0.5), east, Vector2(2.0, 1.45),
		"Briefing: Florence, 1944",
		HOME_BRIEFING, "FLORENCE\nSEPTEMBER 1944\n\nThe city is occupied.\nPress E to read."))
	node.add_child(Board.create(Vector3(0.56, 1.75, d * 0.5 + 3.95), east, Vector2(2.0, 1.45),
		"How to play",
		HOME_HOWTO, "HOW TO PLAY\n\nClimb. Trade. Fight.\nPress E to read."))
	node.add_child(Board.create(Vector3(0.56, 1.75, d * 0.5 - 3.95), east, Vector2(2.0, 1.45),
		"Rumours and rewards",
		HOME_RUMOURS, "RUMOURS\n\nWho is paying, who is\nwatching.\nPress E to read."))
	node.add_child(Board.create_table(Vector3(3.0, 0, d * 0.5 - 0.3), "Map of the district", HOME_MAP))
	node.add_child(_make_radio(Vector3(3.0, 0.86, d * 0.5 - 0.5)))
	node.add_child(LootCrate.create(Vector3(1.25, 0.4, d - 3.4), Vector3(1.1, 0.8, 0.7), true))
	node.add_child(Person.create("Marta", Vector3(4.7, 0.0, d * 0.5 + 2.6), Vector3(-1, 0, 0), Color(0.55, 0.2, 0.18),
		MARTA_LINES, "", false))
	spawn_pos = node.position + Vector3(4.9, 0.05, d * 0.5)
	spawn_yaw = 90.0


func _make_radio(pos: Vector3) -> Interactable:
	var r := Interactable.new(true)
	r.position = pos
	r.prompt = "Listen to the radio"
	r.action = func(player) -> void:
		var hud: Object = player.get("hud")
		if hud != null:
			hud.show_text("Resistance radio", HOME_RADIO)
	var dark := CityMaterials.flat(Color(0.16, 0.10, 0.06), 0.6)
	r.add_box_mesh(Vector3(0.5, 0.3, 0.22), dark, Vector3(0, 0.15, 0))
	r.add_box_mesh(Vector3(0.3, 0.16, 0.02), CityMaterials.flat(Color(0.8, 0.7, 0.4), 0.5), Vector3(0, 0.15, 0.12))
	r.add_box_shape(Vector3(0.5, 0.3, 0.22), Vector3(0, 0.15, 0))
	return r


const HOME_BRIEFING := "[b]FLORENCE, SEPTEMBER 1944[/b]\n\nThe Wehrmacht holds the city. Bridges are mined, the Duomo is a command post, and the Piazza della Signoria is a parade ground for tanks.\n\nYou are [b]Chaz[/b]. This house belongs to the partisans, and so, now, do you.\n\n[b]The plan[/b]\n- Liberate Florence one district at a time.\n- Each district is a [b]round[/b]: an objective (hold the cathedral, free the Signoria, cut the supply road) defended in waves. Every wave is harder than the last.\n- Between rounds you can resupply, climb, explore, and trade.\n\n[b]Coming soon[/b]: weapons you can fire, soldiers to fight, friends to fight beside.\n\n[i]Take the supplies from the chest by the stairs. Check the map. Then go and look around.[/i]"

const HOME_HOWTO := "[b]HOW TO PLAY[/b]\n\n[b]Move[/b]  WASD, Shift to sprint, Space to jump.\n\n[b]Climb[/b]  You can't climb blank wall, only things you could actually hold: window sills and bars, balconies, string-course ledges, drainpipes, pilasters, door frames.\n- Jump at one to grab it.\n- W / S up and down, A / D shimmy.\n- Space plus a direction hops to the next hold.\n- W pulls you up over a ledge, a sill (that's how you get in through a window) or a roof edge.\n- S plus Space lets go.\n\n[b]Inside[/b]  Every house is hollow from cellar to attic. Stairs between floors; a ladder and a hatch lead out onto the roof. You can come in through the roof, too: open a hatch (E) and drop in.\n\n[b]Use things[/b]  Look at something and press [b]E[/b]: doors, hatches, ladders, crates, people, shopkeepers, boards.\n\n[b]Money[/b]  Lire. Found in crates, on rooftops (look for the gold coins), and soon as rewards for winning rounds. Spend it at the shops: [b]armeria[/b] (arms), [b]ferramenta[/b] (tools), [b]panetteria[/b] (food), [b]farmacia[/b] (medicine)."

const HOME_RUMOURS := "[b]RUMOURS AND REWARDS[/b]\n\n- A tank sits in front of Palazzo Vecchio. Nobody has tried it yet.\n- The Duomo is being used as a command post. The doors are open; the officers think no one would dare.\n- Coins are being left on the rooftops by friends who can't deliver them any other way. Look up.\n- Hatches on the roofs are never locked. The attics connect to the rooms below.\n- Sergio will sell you a gun. Rosa will sell you the gossip for free.\n\n[i]Rewards for completing rounds will be paid in lire. (Not built yet.)[/i]"

const HOME_MAP := "[b]THE DISTRICT[/b]\n\n[b]Piazza del Duomo[/b], at the centre. The cathedral, with Brunelleschi's dome, the Campanile (Giotto's bell tower) and the Baptistery, all enterable or climbable.\n[b]Via dei Calzaiuoli[/b] runs south from the cathedral to the [b]Piazza della Signoria[/b]: Palazzo Vecchio and the Loggia dei Lanzi, with a German tank parked in front.\n\n[b]Quiet corners[/b]  A market courtyard west of Calzaiuoli, a cloister off Via dei Servi, a fountain square off Via del Proconsolo.\n\n[b]Checkpoints[/b] block the street mouths. Sandbags, wrecks and rubble give cover. The rooftops are connected, so use them.\n\n[b]Safe house[/b]  This is it: the west side of the piazza, door facing the Duomo."

const HOME_RADIO := "[i]...static...[/i]\n\n\"This is a message for the friends in Florence. The weather is changing. Repeat: the weather is changing.\"\n\n[i]...static...[/i]\n\nThe Allies are close, but the Germans are digging in. A first operation is being planned. Until it is ready: get supplies, learn the rooftops, and find out who your friends are in this city.\n\n[b]Objective 1 (coming soon)[/b]: round one, the Piazza del Duomo."

const MARTA_LINES := [
	"Marta: You're the new one. Chaz, yes? Good. There's bread in the chest and a knife; the rest you'll have to earn.",
	"Marta: The shops will sell you what you need, if you have lire. Sergio's armeria is in the fountain square, off Proconsolo. Don't ask where he gets it.",
	"Marta: Don't walk down the streets if you can use the roofs. Find a drainpipe, hop between the window ledges, and pull yourself over the cornice. Hatches on the roofs lead right down into the houses.",
	"Marta: The Germans have a tank at the Signoria and sentries at the street mouths. They're not looking up. Use that.",
]


# ---------------------------------------------------------------- people

func _build_people() -> void:
	var specs: Array = [
		# name, position, facing, shirt, lines, shop, hat
		["Giovanni", Vector3(-74, 0, 14), Vector3(1, 0, 0.3), Color(0.30, 0.34, 0.45), [
			"Giovanni: Keep your voice down. The sentries at the Calzaiuoli checkpoint change at the hour.",
			"Giovanni: The Baptistery doors are gold. The Germans haven't dared touch them, which is the only reason I still like them."], "", true],
		["Rosa", Vector3(-62, 0, 112), Vector3(0, 0, -1), Color(0.55, 0.35, 0.20), [
			"Rosa: Do you want to know what a lire is worth these days? Half what it was in spring. Spend it before it's worth nothing.",
			"Rosa: That tank has been there for three days. They bring it a coffee at noon. I'm not joking."], "", false],
		["Enzo", Vector3(-79.5, 0, 57.5), Vector3(1, 0, 0), Color(0.55, 0.45, 0.25), [], "panetteria", true],
		["Padre Tommaso", Vector3(86.5, 0, -63), Vector3(-1, 0, 0), Color(0.08, 0.08, 0.08), [
			"Padre Tommaso: The cloister is quiet. Quiet is a gift in these times. Take your time, my son.",
			"Padre Tommaso: Some of the old bell-ringers still know how to climb the Campanile. If the war ever lets them."], "", true],
		["Sergio", Vector3(68, 0, 66.5), Vector3(0, 0, -1), Color(0.25, 0.2, 0.18), [], "armeria", true],
		["Lucia", Vector3(-44, 0, 36), Vector3(0, 0, 1), Color(0.40, 0.25, 0.45), [
			"Lucia: The market's over there, behind the alley. They still have bread, if you know who to ask.",
			"Lucia: I used to sell flowers on this corner. Now I sell directions."], "", false],
		["Dottor Bassi", Vector3(-24, 0, 99), Vector3(0, 0, 1), Color(0.85, 0.85, 0.82), [], "farmacia", false],
		["Piero", Vector3(-48, 0, 70), Vector3(0, 0, -1), Color(0.35, 0.30, 0.28), [], "ferramenta", true],
	]
	for sp in specs:
		var pos: Vector3 = sp[1]
		var p := Person.create(sp[0], pos, sp[2], sp[3], sp[4], sp[5], sp[6])
		add_child(p)
