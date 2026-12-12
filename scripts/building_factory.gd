class_name BuildingFactory
extends RefCounted
## Builds one Florentine building from a spec dictionary:
##   w, d        outer footprint in metres (local origin = north-west corner)
##   floors      number of storeys (3..6 for houses)
##   style       "casa" | "palazzo" | "bottega" | "torre" | "chiesa"
##   color       plaster colour name ("ochre", "cream", ...)
##   shutter     material key ("shutter_green", ...)
##   roof        "gable" | "flat"
##   open        {n,s,e,w: bool}  which faces look onto open ground (streets / squares)
##   hollow      true = walkable interior; false = solid mass (inner blocks nobody can reach)
##   balcony     bool, pilasters bool, seed int
##   home        (optional) true = the player's safe house: no random clutter, door forced to `force_door`
##
## Hollow houses are rooms from the cellar floor to the roof: every storey is a real
## room, joined by a switchback staircase, with an attic (or roof deck) reached by a
## ladder and a roof hatch. Windows on every storey are real openings.
##
## Climbing: the wall slabs are NOT climbable. Only the "holds" (sills, lintels, window
## jambs, balconies, string courses, drainpipes, pilasters, door surrounds) are, and they are
## exported as a separate collision body in group "handhold", so you can only climb where
## there is something to grab.
##
## After build(), `extras` lists things the map must instantiate as real nodes
## (ladders, hatches, shops, loot crates), in the building's local coordinates.

const T := 0.5            # wall thickness
const FLOOR1 := 5.0       # top of the first-floor slab
const SLAB := 0.4
const UPPER_FH := 4.2
const INV := 0.25         # 4 m texture tile
const UP := Vector3.UP
const WHITE := Color(1, 1, 1)
const ROOF_SLOPE := 0.6   # rise over run of a gable roof

var _mb: MeshBuilder
var _rng := RandomNumberGenerator.new()
var _s: Dictionary
var _W := 8.0
var _D := 8.0
var _H := 13.4
var _floors := 3
var _plaster := "plaster_ochre"
var _lo_key := "stone"
var _split_y := 1.1
var _hollow := true
var _style := "casa"
var _shutter := "shutter_green"
var _shop_kind := ""
var _shop_signs: Array = []   # [{pos, n}] sign boards on the street front, to letter once the shop is real
var _balcony := false
var _door_side := ""
var _door_u := 0.0
var _stair_side := ""
var _stair_plus_x := true
var _stair_rect := Rect2()
var _flights: Array = []
var _ridge_x := true
var _hatch_hole := Rect2()
var _lad_wall := "w"
var _is_flat := false
var _used_bounds: Array = []

## Things for the map to instantiate: [{type, ...}] in local coordinates.
var extras: Array = []
## Climbable holds: [{mn, mx, n, plane}] in local coordinates.
var holds: Array = []
## Drainpipes: [{side, u}] so tests (and later AI) know where the easy way up is.
var pipes: Array = []


# ================================================================== entry

func build(spec: Dictionary, mats: Dictionary) -> Node3D:
	_s = spec
	_rng.seed = int(spec["seed"])
	extras = []
	holds = []
	pipes = []
	_flights = []
	_used_bounds = []
	_stair_rect = Rect2()
	_hatch_hole = Rect2()
	_W = spec["w"]
	_D = spec["d"]
	_floors = spec["floors"]
	_hollow = spec["hollow"]
	_style = spec["style"]
	_shop_signs = []
	_shop_kind = ""
	if _style == "bottega":
		var kr := RandomNumberGenerator.new()
		kr.seed = int(spec["seed"]) + 77
		_shop_kind = ["armeria", "ferramenta", "panetteria", "farmacia"][kr.randi_range(0, 3)]
	_plaster = "plaster_" + String(spec["color"])
	_shutter = String(spec["shutter"])
	_balcony = spec["balcony"]
	_is_flat = String(spec["roof"]) == "flat"
	_H = _ly(_floors)
	if _style == "chiesa":
		_floors = 1
		_H = 13.0
	_ridge_x = spec.get("ridge_x", _W >= _D)
	_mb = MeshBuilder.new()
	var open: Dictionary = spec["open"]

	match _style:
		"palazzo", "torre", "chiesa":
			_split_y = FLOOR1
		"bottega":
			_split_y = 0.6
		_:
			_split_y = 1.1

	if _hollow:
		_choose_door_and_stairs(open)
		if _style == "chiesa":
			_stair_side = ""
			_ridge_x = (_door_side == "e" or _door_side == "w")
		elif _door_side != "":
			_ridge_x = (_door_side == "n" or _door_side == "s")
	for side in ["n", "s", "e", "w"]:
		_make_wall(side, open[side])
	if _hollow:
		_interior()
	_make_roof(open)
	return _assemble(mats)


## Top of the floor of level k (0 = ground). Level `floors` is the attic / roof deck at _H.
func _ly(k: int) -> float:
	return 0.0 if k <= 0 else FLOOR1 + (k - 1) * UPPER_FH


## Where the front door is, where the stairs run, and everything else tests / the map need.
func info() -> Dictionary:
	var out := {"door_side": _door_side, "stair_side": _stair_side, "stair_plus_x": _stair_plus_x,
		"stair_rect": _stair_rect, "w": _W, "d": _D, "h": _H, "floors": _floors,
		"flights": _flights, "extras": extras, "hatch_hole": _hatch_hole,
		"style": _style, "is_flat": _is_flat, "pipes": pipes, "ridge_x": _ridge_x}
	if _door_side != "":
		var si := _side_info(_door_side)
		var o: Vector3 = si["o"]
		var n: Vector3 = si["n"]
		out["door_pos"] = o + _ud(n) * _door_u
		out["door_n"] = n
	return out


func _assemble(mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = _mb.to_mesh(mats)
	mi.visibility_range_end = 300.0
	root.add_child(mi)
	# the walls themselves: solid, but nothing to grab
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(_mb.col_tris)
	shape.backface_collision = true
	cs.shape = shape
	body.add_child(cs)
	root.add_child(body)
	# the holds
	if not holds.is_empty():
		var hb := StaticBody3D.new()
		hb.name = "Handholds"
		hb.add_to_group("handhold")
		var normals := PackedVector3Array()
		var planes := PackedFloat32Array()
		var boxes: Array = []
		for h in holds:
			var mn: Vector3 = h["mn"]
			var mx: Vector3 = h["mx"]
			var hs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = mx - mn
			hs.shape = bs
			hs.position = (mn + mx) * 0.5
			hb.add_child(hs)
			normals.append(h["n"])
			planes.append(h["plane"])
			boxes.append(AABB(mn, mx - mn))
		hb.set_meta("normals", normals)
		hb.set_meta("planes", planes)
		hb.set_meta("boxes", boxes)
		root.add_child(hb)
	return root


# ================================================================== helpers

func _ud(n: Vector3) -> Vector3:
	return (-n).cross(UP).normalized()


func _p(o: Vector3, ud: Vector3, n: Vector3, u: float, y: float, d: float) -> Vector3:
	return o + ud * u + Vector3(0, y, 0) + n * d


func _ao(y: float) -> Color:
	var v := lerpf(0.58, 1.0, smoothstep(0.0, 2.6, y))
	return Color(v, v, v, 1.0)


## Box in wall space: u along the wall, y up, d = distance out from the wall face.
## `hold` also registers it as something the player can grab.
func _wbox(o: Vector3, n: Vector3, key: String, u0: float, u1: float, y0: float, y1: float,
		d0: float, d1: float, collide: bool = false, hold: bool = false) -> void:
	var ud := _ud(n)
	var p1 := _p(o, ud, n, u0, y0, d0)
	var p2 := _p(o, ud, n, u1, y1, d1)
	var mn := Vector3(minf(p1.x, p2.x), minf(p1.y, p2.y), minf(p1.z, p2.z))
	var mx := Vector3(maxf(p1.x, p2.x), maxf(p1.y, p2.y), maxf(p1.z, p2.z))
	var mask := 63
	if n.x > 0.5:
		mask &= ~2
	elif n.x < -0.5:
		mask &= ~1
	elif n.z > 0.5:
		mask &= ~32
	else:
		mask &= ~16
	_mb.box(key, mn, mx, INV, collide, mask)
	if hold:
		holds.append({"mn": mn, "mx": mx, "n": n, "plane": n.dot(o)})


## A hold with no visible mesh (e.g. the bars of a window).
func _hold_only(o: Vector3, n: Vector3, u0: float, u1: float, y0: float, y1: float, d0: float, d1: float) -> void:
	var ud := _ud(n)
	var p1 := _p(o, ud, n, u0, y0, d0)
	var p2 := _p(o, ud, n, u1, y1, d1)
	holds.append({"mn": Vector3(minf(p1.x, p2.x), minf(p1.y, p2.y), minf(p1.z, p2.z)),
		"mx": Vector3(maxf(p1.x, p2.x), maxf(p1.y, p2.y), maxf(p1.z, p2.z)), "n": n, "plane": n.dot(o)})


## Flat rectangle parallel to the wall at distance d, facing outward.
func _wquad(o: Vector3, n: Vector3, key: String, u0: float, u1: float, y0: float, y1: float,
		d: float, collide: bool = false) -> void:
	var ud := _ud(n)
	_mb.quad(key, _p(o, ud, n, u0, y0, d), _p(o, ud, n, u1, y0, d), _p(o, ud, n, u1, y1, d),
		_p(o, ud, n, u0, y1, d), u0, -y0, INV, n, WHITE, WHITE, collide)


func _wquad_full_uv(o: Vector3, n: Vector3, key: String, u0: float, u1: float, y0: float, y1: float,
		d: float, collide: bool = false) -> void:
	# whole texture stretched over the rectangle (iron bars, glass, ivy)
	var ud := _ud(n)
	_mb.quad_uv(key, _p(o, ud, n, u0, y0, d), _p(o, ud, n, u1, y0, d), _p(o, ud, n, u1, y1, d),
		_p(o, ud, n, u0, y1, d), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), n, collide)


func _side_info(side: String) -> Dictionary:
	match side:
		"n":
			return {"o": Vector3(_W, 0, 0), "n": Vector3(0, 0, -1), "len": _W}
		"s":
			return {"o": Vector3(0, 0, _D), "n": Vector3(0, 0, 1), "len": _W}
		"e":
			return {"o": Vector3(_W, 0, _D), "n": Vector3(1, 0, 0), "len": _D}
	return {"o": Vector3(0, 0, 0), "n": Vector3(-1, 0, 0), "len": _D}


func _hole(holes: Array, u0: float, u1: float, y0: float, y1: float) -> void:
	holes.append({"u0": u0, "u1": u1, "y0": y0, "y1": y1})


# ================================================================== doors & stairs choice

## Does the ground outside this face, around position u, actually lead somewhere? (A long face can
## be open at one end and shut against a neighbour at the other.)
func _u_open(side: String, u: float, margin: float) -> bool:
	var spans: Array = _s.get("open_u", {}).get(side, [])
	if spans.is_empty():
		return true
	for sp in spans:
		var v: Vector2 = sp
		if u - margin >= v.x - 0.01 and u + margin <= v.y + 0.01:
			return true
	return false


func _choose_door_and_stairs(open: Dictionary) -> void:
	var street: Array[String] = []
	for k in ["n", "s", "e", "w"]:
		if open[k]:
			street.append(k)
	if street.is_empty():
		_door_side = ""
	else:
		_door_side = street[_rng.randi_range(0, street.size() - 1)]
		var forced := String(_s.get("force_door", ""))
		if forced != "" and open.get(forced, false):
			_door_side = forced
	var cands: Array[String] = []
	for k in ["n", "s"]:
		if k != _door_side:
			cands.append(k)
	var quiet: Array[String] = []
	for k in cands:
		if not open[k]:
			quiet.append(k)
	var pool: Array[String] = quiet if not quiet.is_empty() else cands
	_stair_side = ""
	if not pool.is_empty():
		_stair_side = pool[_rng.randi_range(0, pool.size() - 1)]
	_stair_plus_x = _rng.randf() < 0.5


# ================================================================== walls

func _make_wall(side: String, street: bool) -> void:
	var info := _side_info(side)
	var o: Vector3 = info["o"]
	var n: Vector3 = info["n"]
	var L: float = info["len"]
	var holes: Array = []
	if _hollow and street:
		_street_layout(side, o, n, L, holes)
	_emit_wall(o, n, L, holes, street, side)


func _emit_wall(o: Vector3, n: Vector3, L: float, holes: Array, street: bool, side: String) -> void:
	var ud := _ud(n)
	var split := _split_y if street else 0.0
	var us: Array = [0.0, L]
	for h in holes:
		us.append(h["u0"])
		us.append(h["u1"])
	us.sort()
	for i in range(us.size() - 1):
		var ua: float = us[i]
		var ub: float = us[i + 1]
		if ub - ua < 0.01:
			continue
		var mid := (ua + ub) * 0.5
		var cuts: Array = []
		for h in holes:
			if h["u0"] <= mid and mid <= h["u1"]:
				cuts.append(Vector2(h["y0"], h["y1"]))
		cuts.sort_custom(func(p, q): return p.x < q.x)
		var y := 0.0
		for c in cuts:
			if c.x > y + 0.001:
				_wall_strip(o, ud, n, ua, ub, y, c.x, L, split)
			y = maxf(y, c.y)
		if y < _H - 0.001:
			_wall_strip(o, ud, n, ua, ub, y, _H, L, split)
	if _hollow:
		for h in holes:
			_reveals(o, ud, n, h)
	if street and _hollow:
		_facade_trim(o, n, L, side)


func _wall_strip(o: Vector3, ud: Vector3, n: Vector3, ua: float, ub: float, ya: float, yb: float,
		L: float, split: float) -> void:
	var bps: Array = [ya]
	for b in [split, 2.5]:
		if b > ya + 0.01 and b < yb - 0.01:
			bps.append(b)
	bps.append(yb)
	bps.sort()
	for i in range(bps.size() - 1):
		var s0: float = bps[i]
		var s1: float = bps[i + 1]
		var key := _lo_key if (split > 0.0 and s1 <= split + 0.001) else _plaster
		_mb.quad(key, _p(o, ud, n, ua, s0, 0), _p(o, ud, n, ub, s0, 0), _p(o, ud, n, ub, s1, 0),
			_p(o, ud, n, ua, s1, 0), ua, -s0, INV, n, _ao(s0), _ao(s1), true)
		if _hollow:
			_mb.quad("wash", _p(o, ud, n, ub, s0, -T), _p(o, ud, n, ua, s0, -T), _p(o, ud, n, ua, s1, -T),
				_p(o, ud, n, ub, s1, -T), L - ub, -s0, INV, -n, WHITE, WHITE, true)


func _reveals(o: Vector3, ud: Vector3, n: Vector3, h: Dictionary) -> void:
	var u0: float = h["u0"]
	var u1: float = h["u1"]
	var y0: float = h["y0"]
	var y1: float = h["y1"]
	var key := _plaster
	_mb.quad(key, _p(o, ud, n, u0, y0, 0), _p(o, ud, n, u0, y0, -T), _p(o, ud, n, u0, y1, -T),
		_p(o, ud, n, u0, y1, 0), 0.0, -y0, INV, ud, WHITE, WHITE, true)
	_mb.quad(key, _p(o, ud, n, u1, y0, 0), _p(o, ud, n, u1, y0, -T), _p(o, ud, n, u1, y1, -T),
		_p(o, ud, n, u1, y1, 0), 0.0, -y0, INV, -ud, WHITE, WHITE, true)
	_mb.quad(key, _p(o, ud, n, u0, y1, 0), _p(o, ud, n, u1, y1, 0), _p(o, ud, n, u1, y1, -T),
		_p(o, ud, n, u0, y1, -T), u0, 0.0, INV, -UP, WHITE, WHITE, true)
	if y0 > 0.001:
		_mb.quad("stone", _p(o, ud, n, u0, y0, 0), _p(o, ud, n, u1, y0, 0), _p(o, ud, n, u1, y0, -T),
			_p(o, ud, n, u0, y0, -T), u0, 0.0, INV, UP, WHITE, WHITE, true)


# ================================================================== street facades

func _street_layout(side: String, o: Vector3, n: Vector3, L: float, holes: Array) -> void:
	if _style == "chiesa":
		_church_layout(side, o, n, L, holes)
		return
	var bay_w := 3.6
	var ww := 1.3
	var wh := 2.3
	match _style:
		"palazzo":
			bay_w = 4.4
			ww = 1.5
			wh = 2.7
		"torre":
			bay_w = 5.0
			ww = 0.95
			wh = 2.0
		"bottega":
			bay_w = 3.8
	var nb := maxi(1, roundi(L / bay_w))
	var bw := L / nb
	var door_k := -1
	if side == _door_side:
		var ok: Array[int] = []
		# prefer a bay with room to spare, then settle for a tighter fit (a door must open onto open ground)
		for margin in [1.3, 0.9, 0.5]:
			for k in nb:
				if _u_open(side, (k + 0.5) * bw, margin):
					ok.append(k)
			if not ok.is_empty():
				break
		if ok.is_empty():
			for k in nb:
				ok.append(k)
		door_k = ok[_rng.randi_range(0, ok.size() - 1)]
	var balc_k := nb / 2
	for k in nb:
		var uc := (k + 0.5) * bw
		if k == door_k:
			_door(o, n, uc, holes)
			if side == _door_side:
				_door_u = uc
		elif _style == "bottega" and side == _door_side:
			_shop_window(o, n, uc, holes)
		else:
			_barred_window(o, n, uc, 1.1, ww, holes)
		if _balcony and k == balc_k:
			_balcony_door(o, n, uc, holes)
		else:
			_window_real(o, n, uc, FLOOR1 + 0.9, ww, wh, holes)
		for f in range(2, _floors):
			_window_real(o, n, uc, _ly(f) + 0.9, ww, wh, holes)
	if _style == "bottega" and side == _door_side and door_k >= 0 and _rng.randf() < 0.6:
		var cu := (door_k + 0.5) * bw + (1.7 if door_k < nb - 1 else -2.6)
		var cs := _rng.randf_range(0.7, 1.0)
		_wbox(o, n, "wood", cu, cu + cs, 0.0, cs, 0.25, 0.25 + cs, true)
		if _rng.randf() < 0.5:
			_wbox(o, n, "wood", cu + 0.05, cu + cs - 0.05, cs, cs + 0.6, 0.3, 0.2 + cs, true)
	_facade_extras(o, n, L, side, nb, bw)


## Ivy, wall lanterns, hanging shop signs, plinth: the small things that make a facade feel lived in.
func _facade_extras(o: Vector3, n: Vector3, L: float, side: String, nb: int, bw: float) -> void:
	_wbox(o, n, "stone", 0.0, L, 0.0, 0.32, 0.0, 0.07)
	var bounds: Array[float] = []
	for k in range(1, nb):
		bounds.append(k * bw)
	for i in range(bounds.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp: float = bounds[i]
		bounds[i] = bounds[j]
		bounds[j] = tmp
	var bi := 0
	# ivy
	if bi < bounds.size() and _rng.randf() < 0.28:
		var u: float = bounds[bi]
		bi += 1
		var top := _rng.randf_range(3.5, 9.5)
		_wquad_full_uv(o, n, "ivy", u - 0.8, u + 0.8, 0.0, top, 0.045)
	# lantern on an iron bracket
	if bi < bounds.size() and _rng.randf() < 0.45:
		var u: float = bounds[bi]
		bi += 1
		var y := 3.6
		_wbox(o, n, "pipe", u - 0.03, u + 0.03, y, y + 0.05, 0.0, 0.5)
		_wbox(o, n, "pipe", u - 0.03, u + 0.03, y - 0.3, y + 0.05, 0.0, 0.05)
		_wbox(o, n, "lamp", u - 0.1, u + 0.1, y - 0.3, y - 0.02, 0.32, 0.52)
	# hanging shop sign, perpendicular to the wall
	if _style == "bottega" and side == _door_side and bi < bounds.size():
		var u: float = bounds[bi]
		bi += 1
		_wbox(o, n, "pipe", u - 0.03, u + 0.03, 4.15, 4.2, 0.0, 1.05)
		_wbox(o, n, "sign", u - 0.04, u + 0.04, 3.45, 4.15, 0.25, 1.0)


func _facade_trim(o: Vector3, n: Vector3, L: float, side: String) -> void:
	# string courses (continuous ledges you can shimmy along)
	if _style != "chiesa":
		_wbox(o, n, "stone", 0.0, L, FLOOR1 - 0.2, FLOOR1 + 0.12, 0.0, 0.12, false, true)
	if _style == "palazzo" or _style == "torre":
		for f in range(2, _floors):
			_wbox(o, n, "stone", 0.0, L, _ly(f) - 0.15, _ly(f) + 0.1, 0.0, 0.1, false, true)
	# cornice (+ dentils on palazzi)
	_wbox(o, n, "stone", -0.15, L + 0.15, _H - 0.25, _H + 0.4, 0.0, 0.55)
	_wbox(o, n, "stone", -0.05, L + 0.05, _H - 0.55, _H - 0.25, 0.0, 0.2)
	if _style == "palazzo":
		var u := 0.4
		while u < L - 0.3:
			_wbox(o, n, "stone", u, u + 0.22, _H - 0.55, _H - 0.25, 0.2, 0.34)
			u += 0.55
	# corner pilasters
	if _s["pilasters"]:
		_wbox(o, n, "stone", 0.0, 0.55, 0.0, _H, 0.0, 0.07, false, true)
		_wbox(o, n, "stone", L - 0.55, L, 0.0, _H, 0.0, 0.07, false, true)
	# drainpipe: the reliable way up to the roof
	if side == _door_side or _rng.randf() < 0.7:
		var pu := 0.8 if _rng.randf() < 0.5 else L - 0.8
		pipes.append({"side": side, "u": pu})
		var top := _H + (0.95 if _is_flat else -0.3)
		_wbox(o, n, "pipe", pu - 0.07, pu + 0.07, 0.0, top, 0.04, 0.2, false, true)
		var by := 1.2
		while by < top:
			_wbox(o, n, "pipe", pu - 0.1, pu + 0.1, by, by + 0.06, 0.0, 0.25)
			by += 2.3


func _door(o: Vector3, n: Vector3, uc: float, holes: Array) -> void:
	var hw := 0.85
	var dh := 3.0
	_hole(holes, uc - hw, uc + hw, 0.0, dh)
	_wbox(o, n, "stone", uc - hw - 0.4, uc - hw, 0.0, dh + 0.2, 0.0, 0.14, false, true)
	_wbox(o, n, "stone", uc + hw, uc + hw + 0.4, 0.0, dh + 0.2, 0.0, 0.14, false, true)
	_wbox(o, n, "stone", uc - hw - 0.4, uc + hw + 0.4, dh, dh + 0.45, 0.0, 0.18, false, true)
	_wbox(o, n, "stone", uc - 0.28, uc + 0.28, dh + 0.45, dh + 0.62, 0.0, 0.24)
	_wbox(o, n, "stone", uc - hw - 0.15, uc + hw + 0.15, 0.0, 0.09, 0.0, 0.4)
	# the open door leaf, swung back against the left jamb
	var ud := _ud(n)
	var hinge := uc - hw
	var th := deg_to_rad(80.0)
	var lw := 0.85
	var fu := hinge + lw * cos(th)
	var fd := lw * sin(th)
	_mb.quad_uv("wood", _p(o, ud, n, hinge, 0.0, 0.05), _p(o, ud, n, fu, 0.0, fd),
		_p(o, ud, n, fu, dh - 0.1, fd), _p(o, ud, n, hinge, dh - 0.1, 0.05),
		Vector2(0, 1), Vector2(0.2, 1), Vector2(0.2, 0), Vector2(0, 0), n)


func _barred_window(o: Vector3, n: Vector3, uc: float, sill: float, ww: float, holes: Array) -> void:
	var h := 1.8
	var u0 := uc - ww * 0.5
	var u1 := uc + ww * 0.5
	_hole(holes, u0, u1, sill, sill + h)
	_wbox(o, n, "stone", u0 - 0.15, u1 + 0.15, sill - 0.14, sill, 0.0, 0.16, false, true)
	_wbox(o, n, "stone", u0 - 0.2, u1 + 0.2, sill + h, sill + h + 0.25, 0.0, 0.14, false, true)
	_wquad_full_uv(o, n, "iron", u0, u1, sill, sill + h, -0.25)
	_hold_only(o, n, u0, u1, sill, sill + h, -0.4, -0.15)   # grip the bars
	var ud := _ud(n)
	var p1 := _p(o, ud, n, u0, sill, -0.36)
	var p2 := _p(o, ud, n, u1, sill + h, -0.2)
	_mb.collision_box(Vector3(minf(p1.x, p2.x), minf(p1.y, p2.y), minf(p1.z, p2.z)),
		Vector3(maxf(p1.x, p2.x), maxf(p1.y, p2.y), maxf(p1.z, p2.z)))


func _shop_window(o: Vector3, n: Vector3, uc: float, holes: Array) -> void:
	var u0 := uc - 1.1
	var u1 := uc + 1.1
	_hole(holes, u0, u1, 0.5, 2.9)
	_wquad(o, n, "glass", u0, u1, 0.5, 2.9, -0.2, true)
	_wbox(o, n, "wood", u0 - 0.12, u0, 0.4, 3.0, 0.0, 0.1, false, true)
	_wbox(o, n, "wood", u1, u1 + 0.12, 0.4, 3.0, 0.0, 0.1, false, true)
	_wbox(o, n, "wood", u0 - 0.12, u1 + 0.12, 2.9, 3.05, 0.0, 0.1)
	_wbox(o, n, "stone", u0 - 0.12, u1 + 0.12, 0.3, 0.5, 0.0, 0.14)
	_wbox(o, n, "sign", uc - 1.4, uc + 1.4, 3.2, 3.8, 0.0, 0.1, false, true)
	_shop_signs.append({"pos": _p(o, _ud(n), n, uc, 3.5, 0.11), "n": n})
	# striped awning (no collision: it can poke into a neighbour built hard against the shop)
	var ud := _ud(n)
	var key := "awning_" + String(["red", "green", "cream", "blue"][_rng.randi_range(0, 3)])
	_mb.quad(key, _p(o, ud, n, uc - 1.5, 3.0, 0.05), _p(o, ud, n, uc + 1.5, 3.0, 0.05),
		_p(o, ud, n, uc + 1.5, 2.45, 1.5), _p(o, ud, n, uc - 1.5, 2.45, 1.5), 0.0, 0.0, 0.25, n + UP, WHITE, WHITE, false)
	_mb.quad(key, _p(o, ud, n, uc - 1.5, 2.45, 1.5), _p(o, ud, n, uc + 1.5, 2.45, 1.5),
		_p(o, ud, n, uc + 1.5, 2.15, 1.5), _p(o, ud, n, uc - 1.5, 2.15, 1.5), 0.0, 0.0, 0.25, n)


func _window_real(o: Vector3, n: Vector3, uc: float, y0: float, ww: float, wh: float, holes: Array) -> void:
	var u0 := uc - ww * 0.5
	var u1 := uc + ww * 0.5
	_hole(holes, u0, u1, y0, y0 + wh)
	_wbox(o, n, "stone", u0 - 0.15, u1 + 0.15, y0 - 0.14, y0, 0.0, 0.2, false, true)
	_wbox(o, n, "stone", u0 - 0.2, u1 + 0.2, y0 + wh, y0 + wh + 0.28, 0.0, 0.16, false, true)
	if _style == "palazzo":
		# small pediment over the window
		_wbox(o, n, "stone", uc - 0.45, uc + 0.45, y0 + wh + 0.28, y0 + wh + 0.5, 0.0, 0.2)
	_wbox(o, n, "stone", u0 - 0.1, u0, y0, y0 + wh, 0.0, 0.07, false, true)
	_wbox(o, n, "stone", u1, u1 + 0.1, y0, y0 + wh, 0.0, 0.07, false, true)
	_shutters(o, n, uc, y0, ww, wh, 0 if _rng.randf() < 0.55 else 2)
	if _rng.randf() < 0.3:
		_wbox(o, n, "wood", u0 - 0.05, u1 + 0.05, y0 - 0.3, y0 - 0.05, 0.12, 0.42)
		_wbox(o, n, "leaf", u0 - 0.02, u1 + 0.02, y0 - 0.05, y0 + 0.12, 0.14, 0.4)


func _window_fake(o: Vector3, n: Vector3, uc: float, y0: float, ww: float, wh: float) -> void:
	var u0 := uc - ww * 0.5
	var u1 := uc + ww * 0.5
	_wquad(o, n, "glass", u0, u1, y0, y0 + wh, 0.03)
	_wbox(o, n, "stone", u0 - 0.12, u1 + 0.12, y0 - 0.12, y0, 0.0, 0.14)
	_wbox(o, n, "stone", u0 - 0.15, u1 + 0.15, y0 + wh, y0 + wh + 0.22, 0.0, 0.12)
	_wbox(o, n, "stone", u0 - 0.08, u0, y0, y0 + wh, 0.0, 0.06)
	_wbox(o, n, "stone", u1, u1 + 0.08, y0, y0 + wh, 0.0, 0.06)
	_shutters(o, n, uc, y0, ww, wh, _rng.randi_range(0, 2))


## state 0: leaves open flat against the wall, 1: closed over the window, 2: swung out at an angle
func _shutters(o: Vector3, n: Vector3, uc: float, y0: float, ww: float, wh: float, state: int) -> void:
	var ud := _ud(n)
	var lw := ww * 0.5
	var uv_a := Vector2(0.0, 0.5)
	var uv_b := Vector2(0.25, 0.5)
	var uv_c := Vector2(0.25, 0.0)
	var uv_d := Vector2(0.0, 0.0)
	for side: float in [-1.0, 1.0]:
		var hinge := uc + side * ww * 0.5
		var pa: Vector3
		var pb: Vector3
		var pc: Vector3
		var pd: Vector3
		if state == 0:
			var ub := hinge + side * lw
			pa = _p(o, ud, n, hinge, y0, 0.05)
			pb = _p(o, ud, n, ub, y0, 0.05)
			pc = _p(o, ud, n, ub, y0 + wh, 0.05)
			pd = _p(o, ud, n, hinge, y0 + wh, 0.05)
		elif state == 1:
			var ub := hinge - side * lw
			pa = _p(o, ud, n, hinge, y0, 0.07)
			pb = _p(o, ud, n, ub, y0, 0.07)
			pc = _p(o, ud, n, ub, y0 + wh, 0.07)
			pd = _p(o, ud, n, hinge, y0 + wh, 0.07)
		else:
			var th := deg_to_rad(62.0)
			var fu := hinge - side * lw * cos(th)
			var fd := lw * sin(th) + 0.05
			pa = _p(o, ud, n, hinge, y0, 0.05)
			pb = _p(o, ud, n, fu, y0, fd)
			pc = _p(o, ud, n, fu, y0 + wh, fd)
			pd = _p(o, ud, n, hinge, y0 + wh, 0.05)
		_mb.quad_uv(_shutter, pa, pb, pc, pd, uv_a, uv_b, uv_c, uv_d, n)


func _balcony_door(o: Vector3, n: Vector3, uc: float, holes: Array) -> void:
	var u0 := uc - 0.65
	var u1 := uc + 0.65
	_hole(holes, u0, u1, FLOOR1, FLOOR1 + 2.6)
	_wbox(o, n, "stone", u0 - 0.2, u1 + 0.2, FLOOR1 + 2.6, FLOOR1 + 2.88, 0.0, 0.16, false, true)
	_wbox(o, n, "stone", uc - 1.2, uc + 1.2, FLOOR1 - 0.32, FLOOR1, 0.0, 1.05, true, true)
	_wbox(o, n, "stone", uc - 1.05, uc - 0.75, FLOOR1 - 1.0, FLOOR1 - 0.32, 0.0, 0.75, false, true)
	_wbox(o, n, "stone", uc + 0.75, uc + 1.05, FLOOR1 - 1.0, FLOOR1 - 0.32, 0.0, 0.75, false, true)
	# wrought-iron railing: front and both sides
	_wquad_full_uv(o, n, "iron", uc - 1.2, uc + 1.2, FLOOR1, FLOOR1 + 1.05, 1.03)
	var ud := _ud(n)
	for side: float in [-1.0, 1.0]:
		var u := uc + side * 1.2
		_mb.quad_uv("iron", _p(o, ud, n, u, FLOOR1, 0.0), _p(o, ud, n, u, FLOOR1, 1.03),
			_p(o, ud, n, u, FLOOR1 + 1.05, 1.03), _p(o, ud, n, u, FLOOR1 + 1.05, 0.0),
			Vector2(0, 1), Vector2(0.45, 1), Vector2(0.45, 0), Vector2(0, 0), ud * side)
	# potted plants on the balcony
	for side: float in [-1.0, 1.0]:
		var pu := uc + side * 0.9
		_wbox(o, n, "wood", pu - 0.18, pu + 0.18, FLOOR1, FLOOR1 + 0.32, 0.55, 0.9)
		_wbox(o, n, "leaf", pu - 0.22, pu + 0.22, FLOOR1 + 0.32, FLOOR1 + 0.75, 0.52, 0.93)
	_shutters(o, n, uc, FLOOR1, 1.3, 2.6, 0)


# ================================================================== interior (every storey)

func _door_xz(t: float, s: float) -> Vector2:
	## depth t in from the door wall, lateral s along it, to local x, z
	match _door_side:
		"n":
			return Vector2(s, T + t)
		"s":
			return Vector2(s, _D - T - t)
		"e":
			return Vector2(_W - T - t, s)
	return Vector2(T + t, s)


func _interior() -> void:
	if _style == "chiesa":
		_church_interior()
		return
	var x0 := T
	var x1 := _W - T
	var z0 := T
	var z1 := _D - T
	# ground floor boards (visual; the ground itself collides)
	_mb.quad("wood", Vector3(x0, 0.03, z1), Vector3(x1, 0.03, z1), Vector3(x1, 0.03, z0),
		Vector3(x0, 0.03, z0), x0, z1, 0.5, UP)

	var n := _floors
	_flights = []
	var has_stairs := _stair_side != "" and n >= 2
	if has_stairs:
		var run := minf(7.0, x1 - x0 - 0.2)
		for k in range(n - 1):
			var side := _stair_side if k % 2 == 0 else ("s" if _stair_side == "n" else "n")
			var plus := _stair_plus_x if k % 2 == 0 else (not _stair_plus_x)
			var sx0 := 0.0
			var sx1 := 0.0
			if plus:
				sx0 = x0 + 0.1
				sx1 = sx0 + run
			else:
				sx1 = x1 - 0.1
				sx0 = sx1 - run
			var sz0 := z0 if side == "n" else z1 - 1.5
			_flights.append({"side": side, "plus": plus, "rect": Rect2(sx0, sz0, sx1 - sx0, 1.5),
				"y0": _ly(k), "y1": _ly(k + 1)})
		_stair_rect = _flights[0]["rect"]
	_plan_roof_access()

	# floors / ceilings: slab k carries level k; slab `n` is the attic floor (roof deck on flat roofs)
	for lvl in range(1, n + 1):
		var holes: Array = []
		if lvl <= n - 1 and has_stairs:
			holes.append(_flights[lvl - 1]["rect"])
		if lvl == n:
			holes.append(_hatch_hole)
		_slab_holes(_ly(lvl), holes)
	for f in _flights:
		_stairs(f)
	_props_ground(x0, x1, z0, z1)
	for lvl in range(1, n):
		_props_level(lvl, x0, x1, z0, z1)
	_roof_access_extras()


func _rect_sub(r: Rect2, h: Rect2) -> Array:
	if not r.intersects(h):
		return [r]
	var x0 := r.position.x
	var x1 := r.end.x
	var z0 := r.position.y
	var z1 := r.end.y
	var hx0 := maxf(h.position.x, x0)
	var hx1 := minf(h.end.x, x1)
	var hz0 := maxf(h.position.y, z0)
	var hz1 := minf(h.end.y, z1)
	var out: Array = []
	if hx0 - x0 > 0.01:
		out.append(Rect2(x0, z0, hx0 - x0, z1 - z0))
	if x1 - hx1 > 0.01:
		out.append(Rect2(hx1, z0, x1 - hx1, z1 - z0))
	if hz0 - z0 > 0.01:
		out.append(Rect2(hx0, z0, hx1 - hx0, hz0 - z0))
	if z1 - hz1 > 0.01:
		out.append(Rect2(hx0, hz1, hx1 - hx0, z1 - hz1))
	return out


func _slab_holes(yt: float, holes: Array) -> void:
	var rects: Array = [Rect2(T, T, _W - 2.0 * T, _D - 2.0 * T)]
	for h in holes:
		var next: Array = []
		for r in rects:
			next.append_array(_rect_sub(r, h))
		rects = next
	for r in rects:
		_slab_rect(yt, r)
	for h in holes:
		_hole_edges(yt, h)


func _slab_rect(yt: float, r: Rect2) -> void:
	var xa := r.position.x
	var xb := r.end.x
	var za := r.position.y
	var zb := r.end.y
	if xb - xa < 0.01 or zb - za < 0.01:
		return
	_mb.quad("wood", Vector3(xa, yt, zb), Vector3(xb, yt, zb), Vector3(xb, yt, za),
		Vector3(xa, yt, za), xa, zb, 0.5, UP, WHITE, WHITE, true)
	_mb.quad("wood", Vector3(xa, yt - SLAB, za), Vector3(xb, yt - SLAB, za),
		Vector3(xb, yt - SLAB, zb), Vector3(xa, yt - SLAB, zb), xa, -za, 0.5, -UP, WHITE, WHITE, true)


func _hole_edges(yt: float, h: Rect2) -> void:
	var yl := yt - SLAB
	var x0 := T
	var x1 := _W - T
	var z0 := T
	var z1 := _D - T
	var hx0 := maxf(h.position.x, x0)
	var hx1 := minf(h.end.x, x1)
	var hz0 := maxf(h.position.y, z0)
	var hz1 := minf(h.end.y, z1)
	if hx0 > x0 + 0.01:
		_mb.quad("wood", Vector3(hx0, yl, hz0), Vector3(hx0, yl, hz1), Vector3(hx0, yt, hz1), Vector3(hx0, yt, hz0), 0, 0, 0.5, Vector3(1, 0, 0), WHITE, WHITE, true)
	if hx1 < x1 - 0.01:
		_mb.quad("wood", Vector3(hx1, yl, hz0), Vector3(hx1, yl, hz1), Vector3(hx1, yt, hz1), Vector3(hx1, yt, hz0), 0, 0, 0.5, Vector3(-1, 0, 0), WHITE, WHITE, true)
	if hz0 > z0 + 0.01:
		_mb.quad("wood", Vector3(hx0, yl, hz0), Vector3(hx1, yl, hz0), Vector3(hx1, yt, hz0), Vector3(hx0, yt, hz0), 0, 0, 0.5, Vector3(0, 0, 1), WHITE, WHITE, true)
	if hz1 < z1 - 0.01:
		_mb.quad("wood", Vector3(hx0, yl, hz1), Vector3(hx1, yl, hz1), Vector3(hx1, yt, hz1), Vector3(hx0, yt, hz1), 0, 0, 0.5, Vector3(0, 0, -1), WHITE, WHITE, true)


func _stairs(f: Dictionary) -> void:
	# Collision is a smooth ramp; the visible treads are boxes whose tops lie on that ramp.
	var r: Rect2 = f["rect"]
	var plus: bool = f["plus"]
	var y0: float = f["y0"]
	var y1: float = f["y1"]
	var sx0 := r.position.x
	var sx1 := r.end.x
	var sz0 := r.position.y
	var sz1 := r.end.y
	var steps := roundi((y1 - y0) / 0.225)
	var tread := (sx1 - sx0) / steps
	if plus:
		_mb.collision_quad(Vector3(sx0, y0, sz0), Vector3(sx1, y1, sz0), Vector3(sx1, y1, sz1), Vector3(sx0, y0, sz1))
	else:
		_mb.collision_quad(Vector3(sx1, y0, sz0), Vector3(sx0, y1, sz0), Vector3(sx0, y1, sz1), Vector3(sx1, y0, sz1))
	for i in steps:
		var top := y0 + (y1 - y0) * (i + 0.5) / steps
		var xa: float
		var xb: float
		if plus:
			xa = sx0 + i * tread
			xb = xa + tread
		else:
			xb = sx1 - i * tread
			xa = xb - tread
		_mb.box("wood", Vector3(xa, y0, sz0), Vector3(xb, top, sz1), 0.5, false, 63 & ~8)


func _door_zone() -> Rect2:
	# keep the space in front of the door clear (local coordinates)
	var u := _door_u
	match _door_side:
		"n":
			return Rect2(_W - u - 1.4, 0.0, 2.8, 2.6)
		"s":
			return Rect2(u - 1.4, _D - 2.6, 2.8, 2.6)
		"e":
			return Rect2(_W - 2.6, _D - u - 1.4, 2.6, 2.8)
		"w":
			return Rect2(0.0, u - 1.4, 2.6, 2.8)
	return Rect2()


## Rectangles props must stay out of on level `lvl` (stairwell openings, stair strips, ladder).
func _avoid_rects(lvl: int) -> Array:
	var out: Array = []
	for f in _flights:
		if f["y0"] == _ly(lvl) or f["y1"] == _ly(lvl):
			out.append((f["rect"] as Rect2).grow(0.55))
	if lvl == _floors - 1:
		out.append(_hatch_hole.grow(0.8))
	if lvl == 0 and _door_side != "":
		out.append(_door_zone())
	return out


func _place(placed: Array, avoid: Array, mn: Vector3, mx: Vector3, key: String, collide: bool = true, draw: bool = true) -> bool:
	var r := Rect2(mn.x, mn.z, mx.x - mn.x, mx.z - mn.z).grow(0.15)
	if r.position.x < T or r.position.y < T or r.end.x > _W - T or r.end.y > _D - T:
		return false
	for a in avoid:
		if r.intersects(a):
			return false
	for p in placed:
		if r.intersects(p):
			return false
	placed.append(r)
	if draw:
		_mb.box(key, mn, mx, 0.5, collide)
	return true


func _props_ground(x0: float, x1: float, z0: float, z1: float) -> void:
	var placed: Array = []
	var avoid := _avoid_rects(0)
	if _s.get("home", false):
		return
	if _style == "bottega" and _door_side != "" and _rng.randf() < 0.75:
		_shop_setup(placed)
	# a table, crates, a shelf
	for i in 14:
		var kind := _rng.randi_range(0, 3)
		var px := _rng.randf_range(x0 + 0.6, x1 - 1.6)
		var pz := _rng.randf_range(z0 + 0.6, z1 - 1.6)
		match kind:
			0:
				_place(placed, avoid, Vector3(px, 0, pz), Vector3(px + 1.7, 0.8, pz + 0.9), "wood")
			1:
				var s := _rng.randf_range(0.7, 1.1)
				if _place(placed, avoid, Vector3(px, 0, pz), Vector3(px + s, s, pz + s), "wood"):
					if _rng.randf() < 0.4:
						_mb.box("wood", Vector3(px + 0.1, s, pz + 0.1), Vector3(px + s - 0.1, s + 0.6, pz + s - 0.1), 0.5, true)
			2:
				_place(placed, avoid, Vector3(px, 0, pz), Vector3(px + 0.8, 1.0, pz + 0.8), "wood")
			3:
				_place(placed, avoid, Vector3(x0, 0, pz), Vector3(x0 + 0.5, 2.0, pz + 1.8), "wood")
	# a loot crate you can open
	if _rng.randf() < 0.45:
		for i in 10:
			var px := _rng.randf_range(x0 + 0.6, x1 - 1.6)
			var pz := _rng.randf_range(z0 + 0.6, z1 - 1.6)
			if _place(placed, avoid, Vector3(px, 0, pz), Vector3(px + 0.9, 0.9, pz + 0.9), "wood", false, false):
				extras.append({"type": "loot", "pos": Vector3(px + 0.45, 0.45, pz + 0.45), "size": Vector3(0.9, 0.9, 0.9)})
				break


func _props_level(lvl: int, x0: float, x1: float, z0: float, z1: float) -> void:
	var y := _ly(lvl)
	var placed: Array = []
	var avoid := _avoid_rects(lvl)
	if _s.get("home", false) and lvl == 1:
		_home_bedroom(placed, avoid, y)
		return
	for i in 8:
		var px := _rng.randf_range(x0 + 0.6, x1 - 2.4)
		var pz := _rng.randf_range(z0 + 0.6, z1 - 1.6)
		var kind := _rng.randi_range(0, 3)
		match kind:
			0:
				_place(placed, avoid, Vector3(px, y, pz), Vector3(px + 2.0, y + 0.55, pz + 1.0), "wood")
			1:
				_place(placed, avoid, Vector3(px, y, pz), Vector3(px + 1.0, y + 2.0, pz + 0.55), "wood")
			2:
				_place(placed, avoid, Vector3(px, y, pz), Vector3(px + 1.6, y + 0.8, pz + 0.9), "wood")
			3:
				var s := _rng.randf_range(0.6, 0.9)
				_place(placed, avoid, Vector3(px, y, pz), Vector3(px + s, y + s, pz + s), "wood")


func _home_bedroom(placed: Array, avoid: Array, y: float) -> void:
	# simple bunk and table so the safe house reads as lived in
	_place(placed, avoid, Vector3(T + 0.2, y, T + 2.6), Vector3(T + 2.2, y + 0.55, T + 3.6), "wood")
	_place(placed, avoid, Vector3(_W - 2.6, y, _D * 0.5), Vector3(_W - T - 0.2, y + 0.8, _D * 0.5 + 0.9), "wood")


# ---- shops

func _shop_setup(placed: Array) -> void:
	var kind := _shop_kind if _shop_kind != "" else "armeria"
	var door_ns := _door_side == "n" or _door_side == "s"
	var lat_len := (_W if door_ns else _D)
	var centre := lat_len * 0.5
	# counter across the room, leaving a passage either side
	var a := _door_xz(3.3, centre - 1.5)
	var b := _door_xz(4.1, centre + 1.5)
	var mn := Vector3(minf(a.x, b.x), 0.0, minf(a.y, b.y))
	var mx := Vector3(maxf(a.x, b.x), 1.0, maxf(a.y, b.y))
	_mb.box("wood", mn, mx, 0.5, true)
	_mb.box("stone", Vector3(mn.x - 0.05, 1.0, mn.z - 0.05), Vector3(mx.x + 0.05, 1.08, mx.z + 0.05), 0.5, true)
	placed.append(Rect2(mn.x, mn.z, mx.x - mn.x, mx.z - mn.z).grow(0.3))
	# shelves on the back wall
	var depth_len := (_D if door_ns else _W) - 2.0 * T
	var s0 := _door_xz(depth_len - 0.5, 0.9)
	var s1 := _door_xz(depth_len, lat_len - 0.9)
	var smn := Vector3(minf(s0.x, s1.x), 0.0, minf(s0.y, s1.y))
	var smx := Vector3(maxf(s0.x, s1.x), 2.2, maxf(s0.y, s1.y))
	var shelf_ok := _place(placed, _avoid_rects(0), smn, smx, "wood")
	var keeper := _door_xz(4.9, centre)
	var counter_c := _door_xz(3.7, centre)
	var n := Vector3.ZERO
	match _door_side:
		"n":
			n = Vector3(0, 0, -1)
		"s":
			n = Vector3(0, 0, 1)
		"e":
			n = Vector3(1, 0, 0)
		_:
			n = Vector3(-1, 0, 0)
	if _shop_signs.is_empty():
		# a one-bay shop with just a door: letter the board above it
		var si := _side_info(_door_side)
		var dn: Vector3 = si["n"]
		_shop_signs.append({"pos": _p(si["o"], _ud(dn), dn, _door_u, 3.55, 0.12), "n": dn})
		_wbox(si["o"], dn, "sign", _door_u - 1.3, _door_u + 1.3, 3.25, 3.85, 0.0, 0.1, false, true)
	_shop_decor(kind, placed, shelf_ok, lat_len, depth_len, centre)
	for sg in _shop_signs:
		extras.append({"type": "label", "pos": sg["pos"], "normal": sg["n"], "text": SHOP_TITLES[kind],
			"color": SHOP_SIGN_COLORS[kind]})
	extras.append({"type": "shop", "kind": kind, "counter": Vector3(counter_c.x, 1.0, counter_c.y),
		"keeper": Vector3(keeper.x, 0.0, keeper.y), "face": n,
		"counter_size": Vector3(mx.x - mn.x, 1.0, mx.z - mn.z)})


# ---- shop dressing: shelves of goods, counter items, rug, lantern. All in (depth t, lateral s, height y) from the door.

const SHOP_TITLES := {
	"armeria": "ARMERIA", "ferramenta": "FERRAMENTA", "panetteria": "PANETTERIA", "farmacia": "FARMACIA",
}
const SHOP_SIGN_COLORS := {
	"armeria": Color(0.45, 0.10, 0.08), "ferramenta": Color(0.20, 0.24, 0.28),
	"panetteria": Color(0.45, 0.28, 0.10), "farmacia": Color(0.12, 0.34, 0.20),
}


func _tbox(t0: float, t1: float, s0: float, s1: float, y0: float, y1: float) -> Array:
	var a := _door_xz(t0, s0)
	var b := _door_xz(t1, s1)
	return [Vector3(minf(a.x, b.x), y0, minf(a.y, b.y)), Vector3(maxf(a.x, b.x), y1, maxf(a.y, b.y))]


## A coloured box that is just a picture (no collision): goods on shelves, items on the counter.
func _gbox(t0: float, t1: float, s0: float, s1: float, y0: float, y1: float, col: Color) -> void:
	var b := _tbox(t0, t1, s0, s1, y0, y1)
	_mb.box("paint", b[0], b[1], 0.25, false, 63, col, col)


## A coloured box standing on the floor: solid, and only placed where it doesn't block a door or stairs.
func _fbox(placed: Array, avoid: Array, t0: float, t1: float, s0: float, s1: float, y1: float, col: Color) -> bool:
	var b := _tbox(t0, t1, s0, s1, 0.0, y1)
	var mn: Vector3 = b[0]
	var mx: Vector3 = b[1]
	var r := Rect2(mn.x, mn.z, mx.x - mn.x, mx.z - mn.z).grow(0.15)
	if r.position.x < T or r.position.y < T or r.end.x > _W - T or r.end.y > _D - T:
		return false
	for a in avoid:
		if r.intersects(a):
			return false
	for p in placed:
		if r.intersects(p):
			return false
	placed.append(r)
	_mb.box("paint", mn, mx, 0.25, true, 63, col, col)
	return true


func _shop_decor(kind: String, placed: Array, shelf_ok: bool, lat_len: float, depth_len: float, centre: float) -> void:
	var avoid := _avoid_rects(0)
	var tb := depth_len - (0.5 if shelf_ok else 0.02)     # the plane the goods stand against
	var s_lo := 1.0
	var s_hi := lat_len - 1.0
	var r := _rng
	# a rug in front of the counter, a hanging lantern, a lamp that lights the room
	_gbox(1.2, 3.0, centre - 1.3, centre + 1.3, 0.0, 0.07, Color(0.42, 0.14, 0.12))
	_gbox(1.35, 2.85, centre - 1.15, centre + 1.15, 0.07, 0.085, Color(0.62, 0.50, 0.28))
	_mb.box("pipe", _tbox(3.0, 3.03, centre - 0.01, centre + 0.01, 4.2, 4.62)[0], _tbox(3.0, 3.03, centre - 0.01, centre + 0.01, 4.2, 4.62)[1], 0.25)
	var lb := _tbox(2.9, 3.15, centre - 0.12, centre + 0.12, 3.8, 4.2)
	_mb.box("lamp", lb[0], lb[1], 0.25)
	var lp := _door_xz(3.0, centre)
	extras.append({"type": "light", "pos": Vector3(lp.x, 3.7, lp.y)})
	# shelf planks
	if shelf_ok:
		for y in [0.55, 1.1, 1.65]:
			_gbox(tb - 0.42, tb, s_lo - 0.1, s_hi + 0.1, y, y + 0.05, Color(0.30, 0.20, 0.12))
	match kind:
		"armeria":
			# rifles in a rack, ammunition crates below, pistols and a box on the counter
			var s := s_lo + 0.1
			var i := 0
			while s < s_hi - 0.1:
				_gbox(tb - 0.2, tb - 0.12, s, s + 0.045, 0.6, 2.0, Color(0.16, 0.16, 0.17))
				_gbox(tb - 0.22, tb - 0.1, s - 0.02, s + 0.07, 0.6, 1.25, Color(0.34, 0.20, 0.10) if i % 2 == 0 else Color(0.26, 0.15, 0.08))
				s += 0.3
				i += 1
			var sc := s_lo + 0.2
			while sc < s_hi - 0.5:
				_gbox(tb - 0.55, tb - 0.22, sc, sc + 0.4, 0.0, 0.28, Color(0.30, 0.32, 0.18))
				if r.randf() < 0.6:
					_gbox(tb - 0.5, tb - 0.27, sc + 0.04, sc + 0.34, 0.28, 0.5, Color(0.36, 0.38, 0.2))
				sc += 0.75
			for k in 2:
				var cs := centre - 0.9 + k * 1.1
				_gbox(3.5, 3.72, cs, cs + 0.06, 1.08, 1.115, Color(0.1, 0.1, 0.1))
				_gbox(3.5, 3.6, cs - 0.04, cs + 0.04, 1.08, 1.16, Color(0.14, 0.1, 0.08))
			_gbox(3.7, 3.98, centre + 0.5, centre + 1.0, 1.08, 1.3, Color(0.3, 0.32, 0.18))
		"ferramenta":
			# tools hanging on a peg-board, coils of rope and tins on the planks, barrels on the floor
			_gbox(tb - 0.05, tb - 0.02, s_lo, s_hi, 1.75, 2.3, Color(0.35, 0.25, 0.15))
			var s2 := s_lo + 0.15
			while s2 < s_hi - 0.15:
				match r.randi() % 3:
					0:
						_gbox(tb - 0.1, tb - 0.06, s2, s2 + 0.035, 1.8, 2.2, Color(0.4, 0.26, 0.12))
						_gbox(tb - 0.12, tb - 0.04, s2 - 0.07, s2 + 0.1, 2.1, 2.2, Color(0.3, 0.3, 0.32))
					1:
						_gbox(tb - 0.1, tb - 0.07, s2, s2 + 0.35, 1.9, 2.15, Color(0.5, 0.5, 0.52))
					_:
						_gbox(tb - 0.1, tb - 0.06, s2, s2 + 0.03, 1.8, 2.25, Color(0.22, 0.22, 0.24))
						_gbox(tb - 0.1, tb - 0.06, s2 + 0.14, s2 + 0.17, 1.8, 2.25, Color(0.22, 0.22, 0.24))
				s2 += 0.34
			var s3 := s_lo + 0.1
			while s3 < s_hi - 0.5:
				_gbox(tb - 0.4, tb - 0.04, s3, s3 + 0.36, 1.1, 1.3, Color(0.72, 0.6, 0.38))   # rope coil
				_gbox(tb - 0.38, tb - 0.1, s3 + 0.42, s3 + 0.62, 1.1, 1.4, Color(0.5, 0.52, 0.54))  # tin
				_gbox(tb - 0.4, tb - 0.04, s3, s3 + 0.36, 0.55, 0.75, Color(0.68, 0.56, 0.34))
				s3 += 0.9
			_fbox(placed, avoid, 0.3, 1.0, s_lo, s_lo + 0.7, 0.9, Color(0.36, 0.22, 0.12))
			_fbox(placed, avoid, 0.3, 1.0, s_hi - 0.7, s_hi, 0.9, Color(0.32, 0.2, 0.11))
			_gbox(3.55, 3.95, centre - 0.7, centre - 0.2, 1.08, 1.16, Color(0.55, 0.55, 0.58))   # a saw
			_gbox(3.6, 3.7, centre + 0.3, centre + 0.6, 1.08, 1.2, Color(0.3, 0.3, 0.32))      # a tin
		"panetteria":
			# loaves on every shelf, flour sacks, a brick oven, salami hanging from the beams
			for y in [0.6, 1.15, 1.7]:
				var s4 := s_lo + 0.05
				while s4 < s_hi - 0.3:
					var w := r.randf_range(0.22, 0.4)
					var tone := r.randf_range(0.0, 1.0)
					_gbox(tb - 0.36, tb - 0.06, s4, s4 + w, y + 0.05, y + 0.05 + r.randf_range(0.12, 0.2), Color(0.72 - 0.15 * tone, 0.5 - 0.12 * tone, 0.24 - 0.06 * tone))
					s4 += w + 0.05
			for k in 3:
				_fbox(placed, avoid, 0.4 + k * 0.1, 1.0 + k * 0.1, s_lo + k * 0.55, s_lo + 0.5 + k * 0.55, 0.6 + 0.12 * k, Color(0.86, 0.82, 0.68))
			if _fbox(placed, avoid, tb - 1.5, tb - 0.55, s_hi - 1.5, s_hi, 1.6, Color(0.48, 0.22, 0.14)):
				_gbox(tb - 0.56, tb - 0.5, s_hi - 1.1, s_hi - 0.4, 0.4, 1.0, Color(0.04, 0.03, 0.03))
			for k in 5:
				var hs := centre - 1.2 + k * 0.6
				_gbox(2.4, 2.43, hs, hs + 0.02, 4.4, 4.62, Color(0.2, 0.15, 0.1))
				_gbox(2.35, 2.5, hs - 0.03, hs + 0.08, 3.9, 4.4, Color(0.42, 0.14, 0.1) if k % 2 == 0 else Color(0.82, 0.78, 0.6))
			_gbox(3.55, 3.95, centre - 1.0, centre - 0.4, 1.08, 1.4, Color(0.55, 0.38, 0.18))   # a basket
			for k in 3:
				_gbox(3.6, 3.85, centre - 0.95 + k * 0.17, centre - 0.82 + k * 0.17, 1.4, 1.52, Color(0.7, 0.48, 0.22))
		"farmacia":
			# glass jars on the shelves, a wall of little drawers, scales and a green cross
			for y in [0.6, 1.15, 1.7]:
				var s5 := s_lo + 0.05
				var jar := 0
				while s5 < s_hi - 0.3:
					var jc: Color = [Color(0.25, 0.5, 0.3), Color(0.2, 0.35, 0.6), Color(0.7, 0.5, 0.16), Color(0.82, 0.82, 0.78), Color(0.5, 0.18, 0.16)][(jar + int(y * 10)) % 5]
					_gbox(tb - 0.3, tb - 0.1, s5, s5 + 0.14, y + 0.05, y + 0.05 + r.randf_range(0.2, 0.32), jc)
					s5 += 0.2
					jar += 1
			# drawers on the left wall near the back (lateral s small = the wall at s = 0)
			var d0 := T
			_gbox(tb - 3.2, tb - 0.55, d0, d0 + 0.3, 0.0, 2.3, Color(0.28, 0.18, 0.1))
			for row in 6:
				for col in 5:
					var tt := tb - 3.1 + col * 0.5
					var yy := 0.1 + row * 0.35
					_gbox(tt, tt + 0.44, d0 + 0.3, d0 + 0.34, yy, yy + 0.3, Color(0.5, 0.36, 0.2))
					_gbox(tt + 0.17, tt + 0.27, d0 + 0.34, d0 + 0.37, yy + 0.12, yy + 0.18, Color(0.8, 0.65, 0.25))
			_gbox(tb - 0.04, tb - 0.01, centre - 0.55, centre + 0.55, 2.75, 2.95, Color(0.1, 0.45, 0.22))
			_gbox(tb - 0.04, tb - 0.01, centre - 0.12, centre + 0.12, 2.4, 3.3, Color(0.1, 0.45, 0.22))
			_gbox(3.6, 3.9, centre - 0.2, centre + 0.2, 1.08, 1.12, Color(0.75, 0.6, 0.2))   # scale base
			_gbox(3.7, 3.8, centre - 0.02, centre + 0.02, 1.12, 1.5, Color(0.75, 0.6, 0.2))
			_gbox(3.65, 3.85, centre - 0.35, centre + 0.35, 1.5, 1.53, Color(0.75, 0.6, 0.2))
			_gbox(3.55, 3.7, centre + 0.6, centre + 0.74, 1.08, 1.4, Color(0.3, 0.5, 0.32))     # a bottle


# ================================================================== roof access (ladder + hatch)

## Where the ladder stands and the matching hole in the roof, chosen so it never sits over a stairwell.
func _plan_roof_access() -> void:
	var arrive := ""
	if not _flights.is_empty():
		arrive = _flights[_flights.size() - 1]["side"]
	var rz := _D * 0.5
	var rxm := _W * 0.5
	if _ridge_x:
		_lad_wall = "w"
		var zc := rz + (1.7 if arrive == "n" else -1.7)
		_hatch_hole = Rect2(T, zc - 0.7, 1.4, 1.4)
	else:
		_lad_wall = "s" if arrive == "n" else "n"
		var z0 := T if _lad_wall == "n" else _D - T - 1.4
		_hatch_hole = Rect2(rxm - 1.7 - 0.7, z0, 1.4, 1.4)


## Rise over run of the gable roof: 0.6 normally, flatter on very deep buildings so the ridge stays sane.
func _roof_slope() -> float:
	var span := _D if _ridge_x else _W
	return minf(ROOF_SLOPE, 3.2 / (span * 0.5))


func _roof_y(x: float, z: float) -> float:
	if _is_flat:
		return _H + 0.03
	if _ridge_x:
		return _H + minf(z, _D - z) * _roof_slope()
	return _H + minf(x, _W - x) * _roof_slope()


func _roof_normal(x: float, z: float) -> Vector3:
	if _is_flat:
		return UP
	var sl := _roof_slope()
	if _ridge_x:
		return Vector3(0, 1, -sl if z < _D * 0.5 else sl).normalized()
	return Vector3(-sl if x < _W * 0.5 else sl, 1, 0).normalized()


func _roof_access_extras() -> void:
	var h := _hatch_hole
	var cx := h.position.x + h.size.x * 0.5
	var cz := h.position.y + h.size.y * 0.5
	var level_y := _ly(_floors - 1)
	var rail := Vector3.ZERO
	var nrm := Vector3.ZERO
	var exit := Vector3.ZERO
	var hinge_pos := Vector3.ZERO
	var e_dir := Vector3.ZERO
	var length := 1.4
	if _ridge_x:
		rail = Vector3(T + 0.06, level_y, cz)
		nrm = Vector3(1, 0, 0)
		var ex := h.end.x + 0.9
		exit = Vector3(ex, _roof_y(ex, cz) + 0.05, cz)
		var hx := h.position.x
		hinge_pos = Vector3(hx, _roof_y(hx, cz) + 0.05, cz)
		e_dir = Vector3(1, 0, 0)
	elif _lad_wall == "n":
		rail = Vector3(cx, level_y, T + 0.06)
		nrm = Vector3(0, 0, 1)
		var ez := h.end.y + 0.9
		exit = Vector3(cx, _roof_y(cx, ez) + 0.05, ez)
		hinge_pos = Vector3(cx, _roof_y(cx, h.position.y) + 0.05, h.position.y)
		e_dir = Vector3(0, 0, 1)
	else:
		rail = Vector3(cx, level_y, _D - T - 0.06)
		nrm = Vector3(0, 0, -1)
		var ez := h.position.y - 0.9
		exit = Vector3(cx, _roof_y(cx, ez) + 0.05, ez)
		hinge_pos = Vector3(cx, _roof_y(cx, h.end.y) + 0.05, h.end.y)
		e_dir = Vector3(0, 0, -1)
	var top_y := _roof_y(cx, cz) + 0.35
	extras.append({"type": "ladder", "base": rail, "normal": nrm, "top_y": top_y, "exit": exit,
		"height": top_y - level_y})
	var n_up := _roof_normal(cx, cz)
	var a_dir := e_dir.cross(n_up).normalized()
	# panel width runs along the hinge axis (the slope direction on a pitched roof)
	var width := h.size.y if _ridge_x else h.size.x
	if not _is_flat:
		width *= sqrt(1.0 + _roof_slope() * _roof_slope())
	extras.append({"type": "hatch", "pos": hinge_pos, "basis": Basis(e_dir, n_up, a_dir),
		"length": (h.size.x if _ridge_x else h.size.y), "width": width})


# ================================================================== roofs

func _make_roof(open: Dictionary) -> void:
	var kind: String = _s["roof"]
	var oN := 0.6 if open["n"] else 0.04
	var oS := 0.6 if open["s"] else 0.04
	var oE := 0.5 if open["e"] else 0.04
	var oW := 0.5 if open["w"] else 0.04
	if kind == "flat":
		_roof_flat()
	else:
		_roof_gable(oN, oS, oE, oW)


func _v(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y, z)


## A planar roof slope a-b-c-d (a->b along s, a->d along t), with an optional rectangular hole (plan coords).
func _slope(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, want_n: Vector3, hole: Rect2, with_hole: bool) -> void:
	var ab := b - a
	var ad := d - a
	var len_s := ab.length()
	var len_t := ad.length()
	if not with_hole:
		_mb.quad(key, a, b, c, d, 0.0, 0.0, 0.25, want_n, WHITE, WHITE, true)
		return
	var det := ab.x * ad.z - ad.x * ab.z
	var st := func(x: float, z: float) -> Vector2:
		var dx := x - a.x
		var dz := z - a.z
		return Vector2((ad.z * dx - ad.x * dz) / det, (-ab.z * dx + ab.x * dz) / det)
	var p0: Vector2 = st.call(hole.position.x, hole.position.y)
	var p1: Vector2 = st.call(hole.end.x, hole.end.y)
	var s0 := clampf(minf(p0.x, p1.x), 0.0, 1.0)
	var s1 := clampf(maxf(p0.x, p1.x), 0.0, 1.0)
	var t0 := clampf(minf(p0.y, p1.y), 0.0, 1.0)
	var t1 := clampf(maxf(p0.y, p1.y), 0.0, 1.0)
	var rects := [
		[0.0, s0, 0.0, 1.0], [s1, 1.0, 0.0, 1.0],
		[s0, s1, 0.0, t0], [s0, s1, t1, 1.0],
	]
	for r in rects:
		var sa: float = r[0]
		var sb: float = r[1]
		var ta: float = r[2]
		var tb: float = r[3]
		if sb - sa < 0.005 or tb - ta < 0.005:
			continue
		var pa := a + ab * sa + ad * ta
		var pb := a + ab * sb + ad * ta
		var pc := a + ab * sb + ad * tb
		var pd := a + ab * sa + ad * tb
		_mb.quad(key, pa, pb, pc, pd, sa * len_s, ta * len_t, 0.25, want_n, WHITE, WHITE, true)


func _roof_gable(oN: float, oS: float, oE: float, oW: float) -> void:
	var span := _D if _ridge_x else _W
	var slope := _roof_slope()
	var rise := slope * span * 0.5
	var ex0 := -oW
	var ex1 := _W + oE
	var ez0 := -oN
	var ez1 := _D + oS
	var rz := _D * 0.5
	var rxm := _W * 0.5
	var ry := _H + rise
	var hole := _hatch_hole
	var has := _hollow and _style != "chiesa"
	if _ridge_x:
		var yN := _H - oN * slope
		var yS := _H - oS * slope
		var hole_on_n := hole.position.y + hole.size.y * 0.5 < rz
		_slope("roof", _v(ex0, yN, ez0), _v(ex1, yN, ez0), _v(ex1, ry, rz), _v(ex0, ry, rz), _v(0, 1, -1), hole, has and hole_on_n)
		_slope("roof", _v(ex1, yS, ez1), _v(ex0, yS, ez1), _v(ex0, ry, rz), _v(ex1, ry, rz), _v(0, 1, 1), hole, has and not hole_on_n)
		_gable_tri(0.0, rz, ry, _v(-1, 0, 0), true)
		_gable_tri(_W, rz, ry, _v(1, 0, 0), true)
		_add_chimneys(ex0 + 1.0, ex1 - 1.0, rz, ry, true)
	else:
		var xW := _H - oW * slope
		var xE := _H - oE * slope
		_slope("roof", _v(ex0, xW, ez1), _v(ex0, xW, ez0), _v(rxm, ry, ez0), _v(rxm, ry, ez1), _v(-1, 1, 0), hole, has)
		_slope("roof", _v(ex1, xE, ez0), _v(ex1, xE, ez1), _v(rxm, ry, ez1), _v(rxm, ry, ez0), _v(1, 1, 0), hole, false)
		_gable_tri(0.0, rxm, ry, _v(0, 0, -1), false)
		_gable_tri(_D, rxm, ry, _v(0, 0, 1), false)
		_add_chimneys(ez0 + 1.0, ez1 - 1.0, rxm, ry, false)


func _gable_tri(at: float, mid: float, ry: float, nrm: Vector3, ridge_x: bool) -> void:
	var a: Vector3
	var b: Vector3
	var c: Vector3
	var uv_a: Vector2
	var uv_b: Vector2
	var uv_c: Vector2
	if ridge_x:
		a = _v(at, _H, 0)
		b = _v(at, _H, _D)
		c = _v(at, ry, mid)
		uv_a = Vector2(0, -_H) * INV
		uv_b = Vector2(_D, -_H) * INV
		uv_c = Vector2(mid, -ry) * INV
	else:
		a = _v(0, _H, at)
		b = _v(_W, _H, at)
		c = _v(mid, ry, at)
		uv_a = Vector2(0, -_H) * INV
		uv_b = Vector2(_W, -_H) * INV
		uv_c = Vector2(mid, -ry) * INV
	_mb.tri(_plaster, a, b, c, uv_a, uv_b, uv_c, nrm, true)
	if _hollow:
		_mb.tri("wash", a, b, c, uv_a, uv_b, uv_c, -nrm)


func _add_chimneys(a: float, b: float, cross: float, ry: float, along_x: bool) -> void:
	var n := _rng.randi_range(0, 2)
	if b - a < 1.0:
		return
	for i in n:
		var p := _rng.randf_range(a, b)
		var cx := p if along_x else cross
		var cz := cross if along_x else p
		_mb.box("brick", _v(cx - 0.4, ry - 0.5, cz - 0.4), _v(cx + 0.4, ry + 1.6, cz + 0.4), 0.5, true)
		_mb.box("stone", _v(cx - 0.55, ry + 1.6, cz - 0.55), _v(cx + 0.55, ry + 1.8, cz + 0.55), 0.5, true)


func _roof_flat() -> void:
	var y := _H
	var has := _hollow and _style != "chiesa"
	var deck: Array = [Rect2(0, 0, _W, _D)]
	if has:
		deck = _rect_sub_full(Rect2(0, 0, _W, _D), _hatch_hole)
	for r in deck:
		var rr: Rect2 = r
		_mb.quad("paving", _v(rr.position.x, y + 0.03, rr.end.y), _v(rr.end.x, y + 0.03, rr.end.y),
			_v(rr.end.x, y + 0.03, rr.position.y), _v(rr.position.x, y + 0.03, rr.position.y),
			rr.position.x, rr.end.y, 0.25, UP, WHITE, WHITE, true)
	var ph := 1.0
	var pt := 0.35
	var key := _plaster
	_mb.box(key, _v(0, y, 0), _v(_W, y + ph, pt), 0.25, true)
	_mb.box(key, _v(0, y, _D - pt), _v(_W, y + ph, _D), 0.25, true)
	_mb.box(key, _v(0, y, pt), _v(pt, y + ph, _D - pt), 0.25, true)
	_mb.box(key, _v(_W - pt, y, pt), _v(_W, y + ph, _D - pt), 0.25, true)
	_mb.box("stone", _v(-0.08, y + ph, -0.08), _v(_W + 0.08, y + ph + 0.12, pt + 0.08), 0.25, false)
	if _style == "torre":
		# battlements
		var step := 1.4
		var nx := int(_W / step)
		for i in nx:
			var x := 0.35 + i * step
			_mb.box("stone", _v(x, y + ph + 0.12, 0.0), _v(x + 0.7, y + ph + 1.0, pt), 0.25, false)
			_mb.box("stone", _v(x, y + ph + 0.12, _D - pt), _v(x + 0.7, y + ph + 1.0, _D), 0.25, false)
		var nz := int(_D / step)
		for i in nz:
			var z := 0.35 + i * step
			_mb.box("stone", _v(0.0, y + ph + 0.12, z), _v(pt, y + ph + 1.0, z + 0.7), 0.25, false)
			_mb.box("stone", _v(_W - pt, y + ph + 0.12, z), _v(_W, y + ph + 1.0, z + 0.7), 0.25, false)
	elif _rng.randf() < 0.45 and _W > 6.0 and _D > 6.0:
		var ax := _W * 0.5 - 1.6 + 0.8
		var az := _D * 0.5 - 1.6
		if not Rect2(ax - 0.5, az - 0.5, 4.2, 4.2).intersects(_hatch_hole.grow(0.6)):
			_altana(ax, az, y)
	if _rng.randf() < 0.5:
		var cx := _rng.randf_range(1.2, _W - 1.2)
		var cz := _rng.randf_range(1.2, _D - 1.2)
		if not Rect2(cx - 0.6, cz - 0.6, 1.2, 1.2).intersects(_hatch_hole.grow(0.8)):
			_mb.box("brick", _v(cx - 0.4, y, cz - 0.4), _v(cx + 0.4, y + 2.0, cz + 0.4), 0.5, true)


func _rect_sub_full(r: Rect2, h: Rect2) -> Array:
	return _rect_sub(r, h)


func _altana(x: float, z: float, y: float) -> void:
	# open rooftop loggia: four posts and a small tiled roof
	var s := 3.2
	var h := 3.3
	for dx in [0.0, s - 0.28]:
		for dz in [0.0, s - 0.28]:
			_mb.box("wood", _v(x + dx, y, z + dz), _v(x + dx + 0.28, y + h, z + dz + 0.28), 0.5, true)
	var ry := y + h + 1.0
	var ey := y + h - 0.1
	_mb.quad("roof", _v(x - 0.4, ey, z - 0.4), _v(x + s + 0.4, ey, z - 0.4), _v(x + s + 0.4, ry, z + s * 0.5),
		_v(x - 0.4, ry, z + s * 0.5), x, 0.0, 0.25, _v(0, 1, -1), WHITE, WHITE, true)
	_mb.quad("roof", _v(x + s + 0.4, ey, z + s + 0.4), _v(x - 0.4, ey, z + s + 0.4), _v(x - 0.4, ry, z + s * 0.5),
		_v(x + s + 0.4, ry, z + s * 0.5), -x, 0.0, 0.25, _v(0, 1, 1), WHITE, WHITE, true)


# ================================================================== churches

func _church_layout(side: String, o: Vector3, n: Vector3, L: float, holes: Array) -> void:
	if side == _door_side:
		var uc := L * 0.5
		var spans: Array = _s.get("open_u", {}).get(side, [])
		if not spans.is_empty():
			var best: Vector2 = spans[0]
			for sp in spans:
				var v: Vector2 = sp
				if v.y - v.x > best.y - best.x:
					best = v
			uc = (best.x + best.y) * 0.5
		_hole(holes, uc - 1.5, uc + 1.5, 0.0, 5.2)
		_door_u = uc
		_wbox(o, n, "stone", uc - 1.95, uc - 1.5, 0.0, 5.5, 0.0, 0.22, false, true)
		_wbox(o, n, "stone", uc + 1.5, uc + 1.95, 0.0, 5.5, 0.0, 0.22, false, true)
		_wbox(o, n, "stone", uc - 1.95, uc + 1.95, 5.2, 5.85, 0.0, 0.32, false, true)
		_wbox(o, n, "stone", uc - 0.55, uc + 0.55, 5.85, 6.2, 0.0, 0.36)
		_wbox(o, n, "stone", uc - 2.4, uc + 2.4, 0.0, 0.14, 0.0, 0.8)
		_rose_window(o, n, uc, 9.3, 1.7)
		if L > 10.0:
			for k: float in [-1.0, 1.0]:
				_window_fake(o, n, uc + k * minf(4.6, L * 0.3), 3.5, 1.1, 4.2)
	else:
		var nb := maxi(2, roundi(L / 4.6))
		var bw := L / nb
		for k in nb:
			_window_fake(o, n, (k + 0.5) * bw, 4.2, 1.2, 4.6)


func _rose_window(o: Vector3, n: Vector3, uc: float, y: float, r: float) -> void:
	var ud := _ud(n)
	var segs := 20
	var rings := [[r + 0.4, "stone", 0.08], [r, "glass", 0.12]]
	for ring in rings:
		var rr: float = ring[0]
		var key: String = ring[1]
		var d: float = ring[2]
		for i in segs:
			var a0 := TAU * i / segs
			var a1 := TAU * (i + 1) / segs
			var c := _p(o, ud, n, uc, y, d)
			var p0 := _p(o, ud, n, uc + cos(a0) * rr, y + sin(a0) * rr, d)
			var p1 := _p(o, ud, n, uc + cos(a1) * rr, y + sin(a1) * rr, d)
			_mb.tri(key, c, p0, p1, Vector2(uc, -y) * INV, Vector2(uc + cos(a0) * rr, -(y + sin(a0) * rr)) * INV,
				Vector2(uc + cos(a1) * rr, -(y + sin(a1) * rr)) * INV, n)
	# spokes
	for i in 8:
		var a := TAU * i / 8.0 + 0.2
		_mb.quad("stone", _p(o, ud, n, uc, y - 0.05, 0.14), _p(o, ud, n, uc + cos(a) * r, y + sin(a) * r - 0.05, 0.14),
			_p(o, ud, n, uc + cos(a) * r, y + sin(a) * r + 0.05, 0.14), _p(o, ud, n, uc, y + 0.05, 0.14), 0.0, 0.0, 0.25, n)


func _church_interior() -> void:
	var x0 := T
	var x1 := _W - T
	var z0 := T
	var z1 := _D - T
	_mb.quad("paving", Vector3(x0, 0.03, z1), Vector3(x1, 0.03, z1), Vector3(x1, 0.03, z0),
		Vector3(x0, 0.03, z0), x0, z1, 0.25, UP)
	var door_ns := _door_side == "n" or _door_side == "s"
	var depth_len := (_D if door_ns else _W) - 2.0 * T
	var lat_len := (_W if door_ns else _D) - 2.0 * T
	var centre := T + lat_len * 0.5
	var t := 3.5
	while t < depth_len - 3.5:
		for s: float in [-1.0, 1.0]:
			var s0 := centre + s * 1.3
			var s1 := centre + s * (lat_len * 0.5 - 0.5)
			var lo := minf(s0, s1)
			var hi := maxf(s0, s1)
			if hi - lo < 0.6:
				continue
			var a := _door_xz(t, lo)
			var b := _door_xz(t + 0.5, hi)
			var mn := Vector3(minf(a.x, b.x), 0.0, minf(a.y, b.y))
			var mx := Vector3(maxf(a.x, b.x), 0.9, maxf(a.y, b.y))
			_mb.box("wood", mn, mx, 0.5, true)
		t += 1.7
	# altar at the far end
	var a1 := _door_xz(depth_len - 1.8, centre - 1.6)
	var b1 := _door_xz(depth_len - 0.6, centre + 1.6)
	_mb.box("stone", Vector3(minf(a1.x, b1.x), 0, minf(a1.y, b1.y)), Vector3(maxf(a1.x, b1.x), 1.15, maxf(a1.y, b1.y)), 0.25, true)
	if _rng.randf() < 0.6:
		var lp := _door_xz(depth_len - 3.0, centre)
		extras.append({"type": "loot", "pos": Vector3(lp.x, 0.45, lp.y), "size": Vector3(0.9, 0.9, 0.9)})
