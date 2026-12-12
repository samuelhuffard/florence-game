class_name LandmarkBuilder
extends RefCounted
## Extra detail for the famous buildings, all drawn in a local frame (x across, y up, z out of the face) so
## the same few helpers dress any wall: the Duomo's facade, flanks and dome, Giotto's Campanile, the
## Baptistery, Orsanmichele, and the churches of Santa Croce, San Lorenzo and Santa Maria Novella.
## Almost everything here is decoration on top of the solid shapes florence_map.gd already built, so
## climbing and collision are unchanged.

const MARBLE := Color(0.93, 0.90, 0.84)
const GREEN := Color(0.27, 0.48, 0.37)
const PINK := Color(0.80, 0.58, 0.56)
const GOLD := Color(0.85, 0.65, 0.20)
const DARK := Color(0.16, 0.11, 0.08)
const STONE := Color(0.72, 0.64, 0.50)
const BRONZE := Color(0.42, 0.30, 0.18)
const BLUE := Color(0.16, 0.22, 0.45)
const TERRA := Color(0.74, 0.30, 0.18)

## Footprints reserved in the city plan (x, z, w, d) so no houses grow on them.
const SITES := {
	"orsanmichele": Rect2(-40, 72, 24, 24),
	"santa_croce": Rect2(88, 28, 32, 36),
	"san_lorenzo": Rect2(-112, -84, 20, 28),
	"santa_maria_novella": Rect2(-128, 52, 24, 32),
}

var m   # the map node (untyped on purpose: we call its _deco / _box_m / _mat helpers directly)


# ---------------------------------------------------------------- local-frame helpers

func _face(parent: Node3D, pos: Vector3, normal: Vector3) -> Node3D:
	var r := Node3D.new()
	r.position = pos
	r.rotation.y = atan2(normal.x, normal.z)
	parent.add_child(r)
	return r


func _b(root: Node3D, c: Vector3, size: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m._mat(col)
	mi.position = c
	root.add_child(mi)
	return mi


## A gable (triangle, apex up) `w` wide, `h` tall, `d` thick.
func _gable(root: Node3D, c: Vector3, w: float, h: float, d: float, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(w, h, d)
	mi.mesh = pm
	mi.material_override = m._mat(col)
	mi.position = c
	root.add_child(mi)
	return mi


func _ball(root: Node3D, c: Vector3, r: float, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 10
	sm.rings = 6
	mi.mesh = sm
	mi.material_override = m._mat(col)
	mi.position = c
	root.add_child(mi)


func _cone(root: Node3D, bottom: Vector3, r: float, h: float, col: Color, sides: int = 4) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.bottom_radius = r
	cm.top_radius = 0.0
	cm.height = h
	cm.radial_segments = sides
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = m._mat(col)
	mi.position = bottom + Vector3(0, h * 0.5, 0)
	root.add_child(mi)


## A small standing figure on a plinth, for niches.
func _statue(root: Node3D, base: Vector3, h: float, col: Color) -> void:
	_b(root, base + Vector3(0, 0.12, 0), Vector3(0.7, 0.24, 0.5), STONE)
	_b(root, base + Vector3(0, 0.24 + h * 0.34, 0), Vector3(0.42, h * 0.68, 0.3), col)
	_ball(root, base + Vector3(0, 0.24 + h * 0.78, 0), h * 0.11, col)
	_b(root, base + Vector3(0.26, 0.24 + h * 0.5, 0.04), Vector3(0.1, h * 0.4, 0.1), col)


## A Gothic tabernacle niche: dark recess, marble frame, pointed pediment, a statue inside.
func _niche(root: Node3D, x: float, y: float, w: float, h: float, statue_col: Color = BRONZE) -> void:
	_b(root, Vector3(x, y + h * 0.5, 0.04), Vector3(w + 0.5, h + 0.2, 0.08), MARBLE)
	_b(root, Vector3(x, y + h * 0.5, 0.09), Vector3(w, h, 0.06), DARK)
	for s in [-1.0, 1.0]:
		_b(root, Vector3(x + s * (w * 0.5 + 0.18), y + h * 0.5, 0.14), Vector3(0.16, h + 0.3, 0.2), GREEN if s > 0 else PINK)
	_gable(root, Vector3(x, y + h + 0.1 + w * 0.3, 0.1), w + 0.6, w * 0.6 + 0.4, 0.2, MARBLE)
	_gable(root, Vector3(x, y + h + 0.05 + w * 0.26, 0.2), w * 0.5, w * 0.4, 0.06, PINK)
	_cone(root, Vector3(x, y + h + w * 0.55 + 0.3, 0.1), 0.12, 0.7, MARBLE)
	_statue(root, Vector3(x, y, 0.18), h * 0.9, statue_col)


## Round window: ring, deep-blue glass, spokes, gold hub.
func _rose(root: Node3D, c: Vector3, r: float) -> void:
	var ring := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = 0.25
	ring.mesh = cm
	ring.material_override = m._mat(MARBLE)
	ring.rotation.x = PI * 0.5
	ring.position = c + Vector3(0, 0, 0.1)
	root.add_child(ring)
	var glass := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = r * 0.78
	gm.bottom_radius = r * 0.78
	gm.height = 0.3
	glass.mesh = gm
	glass.material_override = m._mat(BLUE)
	glass.rotation.x = PI * 0.5
	glass.position = c + Vector3(0, 0, 0.14)
	root.add_child(glass)
	for k in 6:
		var sp := _b(root, c + Vector3(0, 0, 0.3), Vector3(0.12, r * 1.55, 0.1), MARBLE)
		sp.rotation.z = k * PI / 6.0
	_ball(root, c + Vector3(0, 0, 0.32), r * 0.16, GOLD)
	for k in 8:
		var a := k * TAU / 8.0
		_ball(root, c + Vector3(sin(a) * r * 0.55, cos(a) * r * 0.55, 0.3), r * 0.07, GOLD)


## Pointed window: stone frame, dark opening, pediment, a mullion.
func _pointed_window(root: Node3D, x: float, y: float, w: float, h: float) -> void:
	_b(root, Vector3(x, y + h * 0.5, 0.05), Vector3(w + 0.5, h + 0.3, 0.1), MARBLE)
	_b(root, Vector3(x, y + h * 0.5, 0.11), Vector3(w, h, 0.06), DARK)
	_gable(root, Vector3(x, y + h + 0.15 + w * 0.32, 0.08), w + 0.5, w * 0.64 + 0.3, 0.16, MARBLE)
	_gable(root, Vector3(x, y + h + 0.05 + w * 0.25, 0.16), w, w * 0.5, 0.06, DARK)
	_b(root, Vector3(x, y + h * 0.5, 0.16), Vector3(0.1, h, 0.08), MARBLE)


# ---------------------------------------------------------------- the Duomo

func duomo() -> void:
	var hw := 11.5
	# --- west facade: portals, mosaics, rose window, arcade of apostles, spires
	var f := _face(m, Vector3(-41.2, 0, 0), Vector3(-1, 0, 0))
	# the three portals: stepped jambs, a deep-blue lunette with a gold star, a pointed gable
	for door in [[0.0, 2.5, 11.0, 5.0], [-7.5, 1.75, 8.0, 3.5], [7.5, 1.75, 8.0, 3.5]]:
		var dx: float = door[0]
		var dh: float = door[2]
		var dw: float = door[3]
		for s in [-1.0, 1.0]:
			for k in 3:
				_b(f, Vector3(dx + s * (dw * 0.5 + 0.2 + k * 0.22), dh * 0.5, 0.08 + k * 0.05), Vector3(0.2, dh, 0.16),
					[GREEN, MARBLE, PINK][k])
		_b(f, Vector3(dx, dh + 0.9, 0.12), Vector3(dw + 0.9, 1.8, 0.2), BLUE)
		_ball(f, Vector3(dx, dh + 0.9, 0.3), 0.28, GOLD)
		_gable(f, Vector3(dx, dh + 2.9, 0.1), dw + 1.8, 2.4, 0.22, MARBLE)
		_gable(f, Vector3(dx, dh + 2.75, 0.2), dw * 0.8, 1.6, 0.08, PINK)
	# the gilded mosaic in the main gable, the arcade of niches with apostles, pinnacles
	_gable(f, Vector3(0, 36.0, 0.2), 8.0, 3.6, 0.16, GOLD)
	for i in 11:
		var nx := -10.0 + i * 2.0
		if absf(nx) < 2.6:
			continue
		_niche(f, nx, 21.6, 0.7, 2.6, Color(0.82, 0.8, 0.74))
	for x in [-3.5, 3.5]:
		for y in [30.0, 33.0]:
			_b(f, Vector3(x, y, 0.1), Vector3(0.1, 2.0, 0.1), DARK)
	_rose_duomo(f)
	for s in [-1.0, 1.0]:
		for y in [28.2, 34.2]:
			var px: float = s * (4.4 if y > 30.0 else 11.0)
			_cone(f, Vector3(px, y, 0.1), 0.55, 3.6, MARBLE)
			_ball(f, Vector3(px, y + 3.7, 0.1), 0.16, GOLD)
	_cone(f, Vector3(0, 39.0, 0.1), 0.5, 3.2, MARBLE)
	_ball(f, Vector3(0, 42.4, 0.1), 0.2, GOLD)
	# --- flanks: tall pointed windows between marble buttresses, pinnacles along the roof edge
	for side in [-1.0, 1.0]:
		var fl := _face(m, Vector3(0, 0, side * (hw + 0.3)), Vector3(0, 0, side))
		var span := [-36.0, -28.0, -20.0, -12.0, -4.0]
		for xx in span:
			var lx: float = xx if side > 0 else -xx
			_pointed_window(fl, lx, 9.5, 1.5, 7.0)
			_pointed_window(fl, lx, 18.5, 1.1, 2.6)
		for xx in [-40.0, -32.0, -24.0, -16.0, -8.0, 0.0]:
			var bx: float = xx if side > 0 else -xx
			_b(fl, Vector3(bx, 11.5, 0.2), Vector3(0.9, 23.0, 0.5), MARBLE)
			_cone(fl, Vector3(bx, 23.0, 0.2), 0.5, 3.0, MARBLE)
	# --- the dome: ribs on each corner of the eight-sided shell, round windows in the drum
	var cx := 18.0
	var rib_root := Node3D.new()
	rib_root.position = Vector3(cx, 0, 0)
	m.add_child(rib_root)
	var r0 := 13.5
	var r1 := 2.6
	var y0 := 32.0
	var hh := 26.0
	var slant := Vector2(r0 - r1, hh).length()
	var tilt := atan2(r0 - r1, hh)
	for i in 8:
		var a := i * TAU / 8.0
		var out := Vector3(sin(a), 0, cos(a))
		var mid_r := (r0 + r1) * 0.5 + 0.15
		var rib := _b(rib_root, out * mid_r + Vector3(0, y0 + hh * 0.5, 0), Vector3(0.5, slant, 0.5), MARBLE)
		rib.rotation = Vector3(0, a, 0)
		rib.basis = Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, -tilt)
		var oc_a := (i + 0.5) * TAU / 8.0
		var apothem := r0 * cos(PI / 8.0)
		var o2 := Vector3(sin(oc_a), 0, cos(oc_a))
		var oc := _b(rib_root, o2 * (apothem + 0.12) + Vector3(0, 28.0, 0), Vector3(2.6, 2.6, 0.2), DARK)
		oc.basis = Basis(Vector3.UP, oc_a)
		var ring := _b(rib_root, o2 * (apothem + 0.06) + Vector3(0, 28.0, 0), Vector3(3.3, 3.3, 0.14), MARBLE)
		ring.basis = Basis(Vector3.UP, oc_a)


func _rose_duomo(f: Node3D) -> void:
	# the existing glass disc is at (x -41.95, y 21, z 0), r 2.3 and the ring r 3.0: add spokes and a hub over them
	for k in 6:
		var sp := _b(f, Vector3(0, 21.0, 0.9), Vector3(0.14, 4.6, 0.1), MARBLE)
		sp.rotation.z = k * PI / 6.0
	_ball(f, Vector3(0, 21.0, 0.95), 0.5, GOLD)
	for k in 12:
		var a := k * TAU / 12.0
		_ball(f, Vector3(sin(a) * 1.7, 21.0 + cos(a) * 1.7, 0.9), 0.14, GOLD)


# ---------------------------------------------------------------- Giotto's Campanile

func campanile() -> void:
	var c := Vector3(-34, 0, 22)
	var half := 4.35
	# corner buttresses with banded marble
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			m._deco(c + Vector3(sx * (half + 0.1), 25.5, sz * (half + 0.1)), Vector3(1.3, 51.0, 1.3), MARBLE)
			for k in 8:
				m._deco(c + Vector3(sx * (half + 0.1), 3.0 + k * 6.2, sz * (half + 0.1)), Vector3(1.36, 1.0, 1.36), GREEN if k % 2 == 0 else PINK)
	for normal in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var f := _face(m, c + normal * (half + 0.02), normal)
		# tier panels: white marble frames with green / pink inlays
		for tier in 4:
			var y0 := 1.0 + tier * 3.0
			_b(f, Vector3(0, y0 + 1.4, 0.05), Vector3(6.4, 2.6, 0.1), MARBLE)
			_b(f, Vector3(0, y0 + 1.4, 0.1), Vector3(5.7, 1.9, 0.06), GREEN if tier % 2 == 0 else PINK)
			_b(f, Vector3(0, y0 + 1.4, 0.14), Vector3(2.0, 1.4, 0.05), MARBLE)
		# hexagon reliefs in the second tier, a window higher up
		for k in 3:
			_b(f, Vector3(-1.9 + k * 1.9, 14.0, 0.08), Vector3(1.1, 1.4, 0.1), MARBLE)
			_b(f, Vector3(-1.9 + k * 1.9, 14.0, 0.14), Vector3(0.8, 1.0, 0.06), PINK)
		_pointed_window(f, 0.0, 19.0, 1.3, 4.2)
		for xx in [-1.1, 1.1]:
			_pointed_window(f, xx, 28.0, 0.8, 4.6)
		for xx in [-2.0, 0.0, 2.0]:
			_pointed_window(f, xx, 38.0, 0.9, 7.2)
		# the top: cornice on corbels and a balustrade
		_b(f, Vector3(0, 49.6, 0.35), Vector3(9.4, 0.5, 0.9), MARBLE)
		for k in 12:
			_b(f, Vector3(-4.1 + k * 0.75, 49.0, 0.25), Vector3(0.3, 0.9, 0.4), STONE)
		for k in 19:
			_b(f, Vector3(-4.3 + k * 0.48, 52.1, 0.35), Vector3(0.12, 1.3, 0.12), MARBLE)
		_b(f, Vector3(0, 52.8, 0.35), Vector3(9.4, 0.18, 0.3), MARBLE)


# ---------------------------------------------------------------- San Giovanni (the Baptistery)

func baptistery() -> void:
	var c := Vector3(-68, 0, 0)
	var root := Node3D.new()
	root.position = c
	root.rotation_degrees.y = 22.5
	m.add_child(root)
	var apothem := 7.7 * cos(PI / 8.0)
	for i in 8:
		var a := (i + 0.5) * TAU / 8.0
		var n := Vector3(sin(a), 0, cos(a))
		var f := _face(root, n * (apothem + 0.12), n)
		# two tiers: pilasters, a blind arcade below, windows with triangular pediments above
		for k in 4:
			_b(f, Vector3(-2.2 + k * 1.47, 4.5, 0.05), Vector3(0.28, 9.0, 0.16), PINK if k % 2 == 0 else GREEN)
		for k in 3:
			var ax := -1.47 + k * 1.47
			_b(f, Vector3(ax, 2.2, 0.06), Vector3(1.0, 3.2, 0.08), DARK) if i != 1 else null
			_b(f, Vector3(ax, 7.4, 0.06), Vector3(0.8, 1.9, 0.1), DARK)
			_gable(f, Vector3(ax, 8.8, 0.06), 1.2, 0.8, 0.14, MARBLE)
		_b(f, Vector3(0, 6.0, 0.1), Vector3(5.8, 0.18, 0.2), MARBLE)
	# the east door: the Gates of Paradise, ten bronze panels in a gilt frame
	var east_n := Vector3(sin(1.5 * TAU / 8.0), 0, cos(1.5 * TAU / 8.0))
	var g := _face(root, east_n * (apothem + 0.3), east_n)
	_b(g, Vector3(0, 3.4, 0.0), Vector3(3.8, 6.8, 0.12), GOLD)
	for col in 2:
		for row in 5:
			_b(g, Vector3(-0.8 + col * 1.6, 0.9 + row * 1.2, 0.08), Vector3(1.3, 1.0, 0.08), BRONZE)
			_b(g, Vector3(-0.8 + col * 1.6, 0.9 + row * 1.2, 0.13), Vector3(0.9, 0.6, 0.04), Color(0.62, 0.46, 0.22))
	_gable(g, Vector3(0, 7.6, 0.0), 4.6, 1.8, 0.2, MARBLE)
	# the pyramid roof's ribs and a lantern
	var yr := 12.0
	var r0 := 7.75
	var r1 := 2.2
	var slant := Vector2(r0 - r1, 6.0).length()
	var tilt := atan2(r0 - r1, 6.0)
	for i in 8:
		var a := i * TAU / 8.0
		var rib := _b(root, Vector3(sin(a), 0, cos(a)) * ((r0 + r1) * 0.5) + Vector3(0, yr + 3.0, 0), Vector3(0.25, slant, 0.25), MARBLE)
		rib.basis = Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, -tilt)


# ---------------------------------------------------------------- Orsanmichele

func orsanmichele() -> void:
	var r: Rect2 = SITES["orsanmichele"]
	var h := 26.0
	var stone := CityMaterials.triplanar("stone_ashlar", 4.0, 0.9, Color(0.95, 0.84, 0.68))
	m._box_m(Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5), Vector3(r.size.x, h, r.size.y), stone)
	# a shallow gabled roof, battlement-free, terracotta
	m._roof(Vector3(r.position.x + r.size.x * 0.5, h, r.position.y + r.size.y * 0.5), r.size.y + 1.0, r.size.x + 1.0, 4.0, true, TERRA)
	var cx := r.position.x + r.size.x * 0.5
	var cz := r.position.y + r.size.y * 0.5
	for normal in [Vector3(-1, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var half := (r.size.x if absf(normal.z) > 0.5 else r.size.y) * 0.5
		var depth := (r.size.y if absf(normal.z) > 0.5 else r.size.x) * 0.5
		var f := _face(m, Vector3(cx, 0, cz) + normal * depth, normal)
		# ground floor: three Gothic tabernacles with saints, a string course, upper windows
		for k in 3:
			_niche(f, -half * 0.55 + k * half * 0.55, 1.6, 1.8, 4.2, [BRONZE, Color(0.78, 0.76, 0.7), Color(0.5, 0.4, 0.25)][(k + int(absf(normal.x))) % 3])
		_b(f, Vector3(0, 8.4, 0.12), Vector3(half * 2.0, 0.5, 0.3), STONE)
		_b(f, Vector3(0, 25.5, 0.2), Vector3(half * 2.0 + 0.6, 0.7, 0.6), STONE)
		for k in 6:
			var wx := -half * 0.8 + k * half * 0.32
			_pointed_window(f, wx, 12.0, 0.9, 3.2)
			_pointed_window(f, wx, 18.5, 0.9, 3.2)


# ---------------------------------------------------------------- the churches

## A church facing `normal`: a stone nave behind a polychrome (or bare brick) facade.
func church(rect: Rect2, normal: Vector3, kind: String) -> void:
	var cx := rect.position.x + rect.size.x * 0.5
	var cz := rect.position.y + rect.size.y * 0.5
	var along := rect.size.y if absf(normal.z) > 0.5 else rect.size.x     # depth, front to back
	var across := rect.size.x if absf(normal.z) > 0.5 else rect.size.y    # width of the facade
	var nave_h := 21.0
	var nave_mat: Material
	if kind == "san_lorenzo":
		nave_mat = CityMaterials.triplanar("brick", 2.0, 0.95, Color(0.85, 0.7, 0.62))
	else:
		nave_mat = CityMaterials.triplanar("stone_ashlar", 4.0, 0.9, Color(1.0, 0.95, 0.88))
	var size := Vector3(across, nave_h, along) if absf(normal.z) > 0.5 else Vector3(along, nave_h, across)
	m._box_m(Vector3(cx, 0, cz), size, nave_mat)
	# gabled roof along the nave, ridge from front to back
	var roof_h := across * 0.28
	if absf(normal.z) > 0.5:
		m._roof(Vector3(cx, nave_h, cz), along, across + 0.8, roof_h, false, TERRA)
	else:
		m._roof(Vector3(cx, nave_h, cz), across, along + 0.8, roof_h, true, TERRA)
	var front := Vector3(cx, 0, cz) + normal * (along * 0.5)
	var f := _face(m, front, normal)
	var hw := across * 0.5
	match kind:
		"san_lorenzo":
			# the famous unfinished facade: bare brick with rough stone courses and a ragged top
			for k in 5:
				_b(f, Vector3(0, 3.5 + k * 4.0, 0.05), Vector3(across - 0.6, 0.35, 0.1), STONE)
			_pointed_window(f, 0.0, 10.0, 1.4, 5.0)
			_b(f, Vector3(0, 3.0, 0.1), Vector3(4.4, 6.0, 0.2), Color(0.3, 0.2, 0.12))
			for k in 4:
				_b(f, Vector3(-hw * 0.7 + k * hw * 0.47, 22.0, 0.1), Vector3(0.7, 1.6, 0.2), Color(0.55, 0.3, 0.22))
			# the Medici Chapels' dome behind the nave: drum, terracotta shell, lantern
			var back := Vector3(cx, 0, cz) - normal * (along * 0.5 - 6.0)
			m._cyl(back + Vector3(0, nave_h, 0), 6.5, 6.5, 6.0, 8, MARBLE, true, 0.0, true)
			m._cyl(back + Vector3(0, nave_h + 6.0, 0), 6.5, 1.2, 10.0, 8, TERRA, true, 0.0, true)
			m._cyl(back + Vector3(0, nave_h + 16.0, 0), 1.3, 1.1, 3.0, 8, MARBLE, false)
			m._ball(back + Vector3(0, nave_h + 19.5, 0), 0.7, GOLD)
		_:
			# polychrome marble: bands of green and pink, a central portal, a rose window, a gable with a mosaic
			for k in 4:
				_b(f, Vector3(0, 2.5 + k * 4.5, 0.08), Vector3(across - 0.4, 1.0, 0.16), GREEN if k % 2 == 0 else PINK)
			for s in [-1.0, 1.0]:
				_b(f, Vector3(s * (hw - 0.4), 10.5, 0.14), Vector3(0.8, 21.0, 0.3), MARBLE)
			_b(f, Vector3(0, 3.0, 0.1), Vector3(5.0, 6.0, 0.2), Color(0.24, 0.16, 0.1))
			_gable(f, Vector3(0, 7.8, 0.12), 7.0, 3.0, 0.24, MARBLE)
			_gable(f, Vector3(0, 7.7, 0.22), 5.4, 2.2, 0.08, PINK)
			for s in [-1.0, 1.0]:
				_b(f, Vector3(s * hw * 0.6, 3.0, 0.1), Vector3(2.4, 6.0, 0.14), Color(0.24, 0.16, 0.1))
				_gable(f, Vector3(s * hw * 0.6, 7.0, 0.12), 3.2, 1.8, 0.2, MARBLE)
			_rose(f, Vector3(0, 14.5, 0.1), 3.0)
			_gable(f, Vector3(0, nave_h + roof_h * 0.5 - 0.2, 0.15), across + 0.8, roof_h, 0.35, MARBLE)
			_gable(f, Vector3(0, nave_h + roof_h * 0.35, 0.34), across * 0.5, roof_h * 0.5, 0.08, GOLD)
			for s in [-1.0, 1.0]:
				_cone(f, Vector3(s * (hw + 0.2), nave_h - 0.2, 0.1), 0.6, 3.4, MARBLE)
			_cone(f, Vector3(0, nave_h + roof_h - 0.3, 0.1), 0.5, 3.0, MARBLE)
			if kind == "santa_maria_novella":
				# scrolls either side of the upper storey, and a bell tower rising behind
				for s in [-1.0, 1.0]:
					_b(f, Vector3(s * (hw * 0.55), 18.0, 0.3), Vector3(hw * 0.7, 0.6, 0.4), MARBLE)
					_ball(f, Vector3(s * (hw * 0.55 + hw * 0.34), 18.0, 0.3), 0.5, MARBLE)
				var tb := Vector3(cx, 0, cz) - normal * (along * 0.5 - 4.0) + Vector3(across * 0.3 * (1.0 if absf(normal.z) > 0.5 else 0.0), 0, across * 0.3 * (1.0 if absf(normal.x) > 0.5 else 0.0))
				m._box_m(tb, Vector3(6.0, 38.0, 6.0), CityMaterials.triplanar("stone_ashlar", 4.0, 0.9, Color(1.0, 0.92, 0.8)))
				m._cyl(tb + Vector3(0, 38.0, 0), 4.6, 0.2, 9.0, 4, TERRA, false, 45.0)
	# a dedicating sign on the piazza side
	var sign := Label3D.new()
	sign.text = kind.replace("_", " ").to_upper()
	sign.font_size = 40
	sign.pixel_size = 0.014
	sign.outline_size = 6
	sign.modulate = Color(0.95, 0.9, 0.75)
	sign.outline_modulate = Color(0.1, 0.1, 0.1)
	sign.shaded = false
	sign.position = Vector3(0, 7.2, 0.5)
	f.add_child(sign)
	if kind == "santa_croce":
		# a slim bell tower at the back corner
		var tb2 := Vector3(cx, 0, cz) - normal * (along * 0.5 - 3.0) + Vector3(hw - 3.0, 0, 0) * (1.0 if absf(normal.z) > 0.5 else 0.0)
		m._box_m(tb2, Vector3(4.2, 34.0, 4.2), CityMaterials.triplanar("stone_ashlar", 4.0, 0.9, Color(1.0, 0.93, 0.82)))
		m._cyl(tb2 + Vector3(0, 34.0, 0), 3.2, 0.2, 8.0, 4, TERRA, false, 45.0)


func build(map_node: Node3D) -> void:
	m = map_node
	duomo()
	campanile()
	baptistery()
	orsanmichele()
	church(SITES["santa_croce"], Vector3(0, 0, 1), "santa_croce")
	church(SITES["san_lorenzo"], Vector3(0, 0, -1), "san_lorenzo")
	church(SITES["santa_maria_novella"], Vector3(0, 0, -1), "santa_maria_novella")
