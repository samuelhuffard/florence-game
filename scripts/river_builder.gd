class_name RiverBuilder
extends RefCounted
## The ground, the Arno, its stone embankments and the three bridges (Ponte Santa Trinita, Ponte Vecchio
## with its jewellers, Ponte alle Grazie). Works from CityLayout's river curve so everything lines up
## with the streets and the lots.

const WATER_Y := -2.8
const BED_Y := -5.5       # top of the riverbed
const QUAY_WALL := 1.2
const PARAPET_H := 1.15

var map: Node3D
var L: CityLayout
var _stone_mat: Material
var _parapet_mat: Material
var _plaster := {}
var rng := RandomNumberGenerator.new()
var pv_info := {}


func build(map_node: Node3D, layout: CityLayout) -> void:
	map = map_node
	L = layout
	rng.seed = 1294
	_stone_mat = CityMaterials.triplanar("stone_ashlar", 3.0, 0.92, Color(0.80, 0.72, 0.60))
	_parapet_mat = CityMaterials.triplanar("stone_ashlar", 2.0, 0.9, Color(0.92, 0.85, 0.72))
	for c in ["ochre", "terracotta", "cream", "pink", "rust", "yellow", "gray"]:
		_plaster[c] = CityMaterials.triplanar("plaster_" + c, 4.0, 0.95)
	_ground()
	_water()
	_quays()
	for b in CityLayout.BRIDGES:
		var bx: float = b[0]
		if String(b[2]) == "pv":
			_ponte_vecchio(bx)
		else:
			_plain_bridge(bx, float(b[1]), String(b[2]))


# ---------------------------------------------------------------- helpers

func _col_x(i: int) -> float:
	return CityLayout.X0 + CityLayout.CELL * (i + 0.5)


func _north(x: float) -> float:
	return CityLayout.river_z(x) - CityLayout.river_hw(x)


func _south(x: float) -> float:
	return CityLayout.river_z(x) + CityLayout.river_hw(x)


## A box with collision only, no mesh (the invisible fence along the quays).
func _fence(center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = center
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	map.add_child(body)


func _mat_color(c: Color) -> Material:
	return map.call("_mat", c)


func _deco(center: Vector3, size: Vector3, c: Color) -> MeshInstance3D:
	return map.call("_deco", center, size, c)


func _solid(bottom: Vector3, size: Vector3, mat: Material) -> StaticBody3D:
	return map.call("_box_m", bottom, size, mat)


# ---------------------------------------------------------------- ground, water, quays

func _ground() -> void:
	var cobble := CityMaterials.triplanar("cobble", 4.0, 0.95)
	var zmin := CityLayout.Z0 - 6.0
	var zmax := CityLayout.Z0 + CityLayout.NZ * CityLayout.CELL + 6.0
	var lo := 1e9
	var hi := -1e9
	for i in CityLayout.NX:
		var x := _col_x(i)
		var zn := _north(x)
		var zs := _south(x)
		lo = minf(lo, zn)
		hi = maxf(hi, zs)
		_solid(Vector3(x, -1.0, (zmin + zn) * 0.5), Vector3(CityLayout.CELL + 0.02, 1.0, zn - zmin), cobble)
		_solid(Vector3(x, -1.0, (zs + zmax) * 0.5), Vector3(CityLayout.CELL + 0.02, 1.0, zmax - zs), cobble)
	# the riverbed
	var bed := _solid(Vector3(0, BED_Y - 1.0, (lo + hi) * 0.5), Vector3(280.0, 1.0, hi - lo + 4.0), _mat_color(Color(0.20, 0.17, 0.13)))
	bed.remove_from_group("handhold")


func _water() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var half := CityLayout.CELL
	for i in CityLayout.NX:
		var xa := CityLayout.X0 + CityLayout.CELL * i
		var xb := xa + CityLayout.CELL
		var za0 := _north(xa) - 0.4
		var zb0 := _north(xb) - 0.4
		var za1 := _south(xa) + 0.4
		var zb1 := _south(xb) + 0.4
		for v in [Vector3(xa, WATER_Y, za0), Vector3(xb, WATER_Y, zb0), Vector3(xb, WATER_Y, zb1),
				Vector3(xa, WATER_Y, za0), Vector3(xb, WATER_Y, zb1), Vector3(xa, WATER_Y, za1)]:
			st.add_vertex(v)
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/water.gdshader")
	mi.material_override = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	map.add_child(mi)
	half = 0.0


func _quays() -> void:
	for i in CityLayout.NX:
		var x := _col_x(i)
		if CityLayout.on_bridge(x):
			continue
		var len_x := CityLayout.CELL + 0.06
		for side in [-1, 1]:
			var z: float = _north(x) if side < 0 else _south(x)
			# the wall face, from the river bed up to street level
			var wall := _solid(Vector3(x, BED_Y, z + side * QUAY_WALL * 0.5), Vector3(len_x, -BED_Y, QUAY_WALL), _stone_mat)
			wall.remove_from_group("handhold")
			# the parapet on top, with a pale cap
			var par := _solid(Vector3(x, 0.0, z + side * 0.4), Vector3(len_x, PARAPET_H, 0.8), _parapet_mat)
			par.remove_from_group("handhold")
			_deco(Vector3(x, PARAPET_H + 0.06, z + side * 0.4), Vector3(len_x, 0.12, 1.0), Color(0.86, 0.80, 0.70))
			# nobody gets over it
			_fence(Vector3(x, 4.0, z + side * 0.6), Vector3(len_x, 8.0, 0.6))


# ---------------------------------------------------------------- bridges

## Stone deck on segmental arches, built as a block with the arches cut out. `width` along x, from the
## north bank to the south bank along z. Returns the span rectangle.
func _arched_deck(bx: float, width: float, extra: float, arches: int) -> Dictionary:
	var zn := _north(bx) - extra
	var zs := _south(bx) + extra
	var length := zs - zn
	var zc := (zn + zs) * 0.5
	var comb := CSGCombiner3D.new()
	comb.use_collision = true
	var block := CSGBox3D.new()
	block.size = Vector3(width, 5.6, length)
	block.position = Vector3(bx, -2.8, zc)
	block.material = _stone_mat
	comb.add_child(block)
	var abut := extra + 1.0
	var pier := 3.4
	var span := (length - 2.0 * abut - (arches - 1) * pier) / arches
	var z := zn + abut + span * 0.5
	for k in arches:
		var arch := CSGCylinder3D.new()
		arch.radius = 1.0
		arch.height = width + 2.0
		arch.sides = 28
		arch.operation = CSGShape3D.OPERATION_SUBTRACTION
		arch.rotation_degrees = Vector3(0, 0, 90)
		arch.scale = Vector3(3.9, 1.0, span * 0.5)
		arch.position = Vector3(bx, -5.4, z)
		comb.add_child(arch)
		z += span + pier
	map.add_child(comb)
	return {"zn": zn, "zs": zs, "zc": zc, "length": length}


func _plain_bridge(bx: float, half: float, _nm: String) -> void:
	var d := _arched_deck(bx, half * 2.0, 3.0, 3)
	var zc: float = d["zc"]
	var length: float = d["length"]
	for s in [-1.0, 1.0]:
		var par := _solid(Vector3(bx + s * (half - 0.45), 0.0, zc), Vector3(0.9, PARAPET_H, length), _parapet_mat)
		par.remove_from_group("handhold")
		_deco(Vector3(bx + s * (half - 0.45), PARAPET_H + 0.06, zc), Vector3(1.1, 0.12, length), Color(0.86, 0.80, 0.70))
		# lamps on the parapet
		var n := int(length / 14.0)
		for k in n + 1:
			var lz: float = d["zn"] + 3.0 + k * (length - 6.0) / maxf(n, 1)
			map.call("_lamp", Vector3(bx + s * (half - 0.45), PARAPET_H, lz))
		_fence(Vector3(bx + s * (half - 0.45), 4.0, zc), Vector3(0.6, 8.0, length))


func _ponte_vecchio(bx: float) -> void:
	var width := 24.0
	var d := _arched_deck(bx, width, 3.0, 3)
	var zn: float = d["zn"]
	var zs: float = d["zs"]
	var length: float = d["length"]
	pv_info = {"x": bx, "zn": zn, "zs": zs}
	var colors := ["ochre", "terracotta", "yellow", "cream", "rust", "pink", "ochre", "yellow"]
	var shutter_cols := [Color(0.20, 0.33, 0.24), Color(0.36, 0.22, 0.12), Color(0.24, 0.34, 0.50), Color(0.50, 0.17, 0.14)]
	var glass := Color(0.06, 0.07, 0.09)
	var wood := CityMaterials.triplanar("wood_planks", 1.5, 0.8, Color(0.75, 0.62, 0.48))
	var shop_depth := 8.0
	var road_half := 4.0
	var unit_count := int(length / 5.6)
	var unit_len := length / unit_count
	for side in [-1.0, 1.0]:
		var face_x: float = bx + side * road_half              # the face onto the roadway
		var centre_x: float = bx + side * (road_half + shop_depth * 0.5)
		var outer_x: float = bx + side * (road_half + shop_depth)
		for k in unit_count:
			var z0: float = zn + k * unit_len
			var zc: float = z0 + unit_len * 0.5
			var h := rng.randf_range(11.0, 14.5)
			var col: String = colors[(k * 3 + (0 if side < 0 else 2)) % colors.size()]
			var mass := _solid(Vector3(centre_x, 0.0, zc), Vector3(shop_depth, h, unit_len - 0.1), _plaster[col])
			mass.remove_from_group("handhold")
			# a low roof edge so the skyline isn't flat
			_deco(Vector3(centre_x, h + 0.25, zc), Vector3(shop_depth + 0.8, 0.5, unit_len + 0.3), Color(0.52, 0.30, 0.20))
			# shopfront: dark timber shutters, a stone counter, an awning
			var fx: float = face_x - side * 0.05
			_deco(Vector3(fx - side * 0.1, 1.8, zc), Vector3(0.25, 3.4, unit_len * 0.7), Color(0.22, 0.15, 0.10))
			_deco(Vector3(fx - side * 0.5, 1.0, zc), Vector3(0.9, 1.0, unit_len * 0.6), Color(0.78, 0.74, 0.66))
			var awn := _deco(Vector3(fx - side * 0.9, 3.9, zc), Vector3(2.0, 0.12, unit_len * 0.78), shutter_cols[(k + (0 if side < 0 else 1)) % shutter_cols.size()])
			awn.rotation.z = side * 0.28
			# windows on the upper floors, with shutters
			for fl in 2:
				var wy := 6.6 + fl * 3.6
				for wz in [-1.0, 1.0]:
					var zz: float = zc + wz * unit_len * 0.24
					_deco(Vector3(fx - side * 0.06, wy, zz), Vector3(0.14, 1.9, 1.1), glass)
					_deco(Vector3(fx - side * 0.1, wy, zz - 0.75), Vector3(0.12, 1.9, 0.45), shutter_cols[(k + fl) % shutter_cols.size()])
					_deco(Vector3(fx - side * 0.1, wy, zz + 0.75), Vector3(0.12, 1.9, 0.45), shutter_cols[(k + fl) % shutter_cols.size()])
			# the "retrobotteghe": wooden back rooms hanging out over the water
			if rng.randf() < 0.7:
				var ext := rng.randf_range(1.6, 2.6)
				var eh := rng.randf_range(4.0, 6.0)
				var ey := rng.randf_range(4.2, 6.5)
				var box := _solid(Vector3(outer_x + side * ext * 0.5, ey, zc), Vector3(ext, eh, unit_len * 0.7), wood)
				box.remove_from_group("handhold")
				for wy2 in [ey + eh * 0.5]:
					_deco(Vector3(outer_x + side * (ext + 0.03), wy2, zc), Vector3(0.1, 1.3, 1.0), glass)
		# the outer wall face of the whole row, so nothing floats
	# the Vasari Corridor: a covered passage running over the east row of shops
	var vx: float = bx + (road_half + shop_depth * 0.5)
	var vz0: float = zn + 0.5
	var vz1: float = zs - 0.5
	var vh := 14.6
	var corridor := _solid(Vector3(vx, vh, (vz0 + vz1) * 0.5), Vector3(3.4, 3.6, vz1 - vz0), _plaster["ochre"])
	corridor.remove_from_group("handhold")
	_deco(Vector3(vx, vh + 3.75, (vz0 + vz1) * 0.5), Vector3(4.0, 0.3, vz1 - vz0 + 0.4), Color(0.52, 0.30, 0.20))
	var wz := vz0 + 2.0
	while wz < vz1 - 1.0:
		for s in [-1.0, 1.0]:
			_deco(Vector3(vx + s * 1.72, vh + 2.0, wz), Vector3(0.1, 1.3, 1.0), glass)
		wz += 5.0
	# the invisible edge of the bridge: nobody steps off the deck except at the ends
	for side in [-1.0, 1.0]:
		_fence(Vector3(bx + side * (width * 0.5 - 0.2), 4.0, (zn + zs) * 0.5), Vector3(0.6, 8.0, length))
