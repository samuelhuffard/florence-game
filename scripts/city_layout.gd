class_name CityLayout
extends RefCounted
## The city plan: a 4 m grid of cells, each one building ground, open ground (street, square, quay,
## bridge road), water (the Arno) or a bridge-shop footprint. Streets are smoothed curves with their own
## widths, so the blocks between them come out irregular instead of square. After the hand-drawn
## network, any block that is still more than DEEP cells from open ground is cut through with a
## winding alley, which is where most of the little crooked vicoli come from.

const CELL := 4.0
const X0 := -128.0
const Z0 := -128.0
const NX := 64          # x -128 .. 128
const NZ := 120         # z -128 .. 352

const BLD := 0
const OPEN := 1
const WATER := 2
const SHOPS := 3        # the footprint of the Ponte Vecchio shops (hand built)

const DEEP := 6         # max cells (24 m) of solid block before an alley is cut through

var t := PackedByteArray()
var rng := RandomNumberGenerator.new()
var street_id := PackedByteArray()   # which street stroke made each open cell (for paving variety); 0 = square/none
var _next_street := 1


# ---------------------------------------------------------------- the river

static func river_z(x: float) -> float:
	return 214.0 + 12.0 * sin((x + 30.0) * 0.022) + 5.0 * sin(x * 0.06)


static func river_hw(x: float) -> float:
	return 18.0 + 2.0 * sin(x * 0.035)


# Ponte Vecchio, centred on x = PV_X (roadway 8 m, shops 8 m either side)
const PV_X := -72.0
const BRIDGES := [
	# [centre x, half width of the deck (incl. parapets), name]
	[-72.0, 12.0, "pv"],
	[-114.0, 7.0, "trinita"],
	[88.0, 7.0, "grazie"],
]


static func on_bridge(x: float) -> bool:
	for b in BRIDGES:
		if absf(x - float(b[0])) <= float(b[1]):
			return true
	return false


# ---------------------------------------------------------------- cell helpers

func idx(i: int, j: int) -> int:
	return i * NZ + j


func in_range(i: int, j: int) -> bool:
	return i >= 0 and j >= 0 and i < NX and j < NZ


func center(i: int, j: int) -> Vector2:
	return Vector2(X0 + CELL * (i + 0.5), Z0 + CELL * (j + 0.5))


func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(int(floor((p.x - X0) / CELL)), int(floor((p.y - Z0) / CELL)))


func type_at(i: int, j: int) -> int:
	if not in_range(i, j):
		return -1
	return t[idx(i, j)]


func is_open(p: Vector2) -> bool:
	var c := cell_of(p)
	return type_at(c.x, c.y) == OPEN


# ---------------------------------------------------------------- painting

func _paint(i: int, j: int, v: int, over_water: bool = false) -> void:
	if not in_range(i, j):
		return
	var k := idx(i, j)
	if t[k] == WATER and not over_water:
		return
	if t[k] == SHOPS:
		return
	t[k] = v


func rect(r: Rect2, v: int = OPEN) -> void:
	for i in NX:
		for j in NZ:
			if r.has_point(center(i, j)):
				_paint(i, j, v)


func disc(c: Vector2, radius: float) -> void:
	var i0 := int((c.x - radius - X0) / CELL) - 1
	var j0 := int((c.y - radius - Z0) / CELL) - 1
	var n := int(radius * 2.0 / CELL) + 3
	for i in range(i0, i0 + n):
		for j in range(j0, j0 + n):
			if in_range(i, j) and center(i, j).distance_to(c) <= radius:
				_paint(i, j, OPEN)


static func smooth(points: Array, step: float = 1.5) -> PackedVector2Array:
	# Catmull-Rom through the control points, sampled every `step` metres
	var out := PackedVector2Array()
	var n := points.size()
	for k in n - 1:
		var p0: Vector2 = points[maxi(k - 1, 0)]
		var p1: Vector2 = points[k]
		var p2: Vector2 = points[k + 1]
		var p3: Vector2 = points[mini(k + 2, n - 1)]
		var steps := maxi(1, int(p1.distance_to(p2) / step))
		for s in steps:
			var u := float(s) / float(steps)
			var u2 := u * u
			var u3 := u2 * u
			out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * u + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * u2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * u3))
	out.append(points[n - 1])
	return out


## A street: a smoothed polyline of control points, `width` metres across.
func stroke(points: Array, width: float, over_water: bool = false) -> void:
	var path := smooth(points)
	var r := width * 0.5 + 0.6
	var sid := _next_street
	_next_street += 1
	for p in path:
		var i0 := int((p.x - r - X0) / CELL) - 1
		var j0 := int((p.y - r - Z0) / CELL) - 1
		var n := int(r * 2.0 / CELL) + 3
		for i in range(i0, i0 + n):
			for j in range(j0, j0 + n):
				if in_range(i, j) and center(i, j).distance_to(p) <= r:
					var k := idx(i, j)
					if t[k] == BLD or (over_water and t[k] == WATER):
						_paint(i, j, OPEN, over_water)
						street_id[k] = sid % 250


# ---------------------------------------------------------------- the plan

func build(seed_val: int = 1944) -> void:
	rng.seed = seed_val
	t.resize(NX * NZ)
	t.fill(BLD)
	street_id.resize(NX * NZ)
	street_id.fill(0)
	_river()
	_squares()
	_streets()
	_lungarni()
	_oltrarno()
	_bridges()
	_alleys()


func _river() -> void:
	for i in NX:
		for j in NZ:
			var c := center(i, j)
			if absf(c.y - river_z(c.x)) < river_hw(c.x):
				t[idx(i, j)] = WATER


func _squares() -> void:
	# kept from the first layout: these are where the landmarks and courtyards stand
	rect(Rect2(-96, -40, 160, 80))   # Piazza del Duomo
	rect(Rect2(-56, 40, 16, 56))     # Via dei Calzaiuoli down to the Signoria
	rect(Rect2(-80, 96, 104, 24))    # Piazza della Signoria
	rect(Rect2(-88, 48, 24, 24))     # market courtyard
	rect(Rect2(-64, 56, 8, 8))       #   its alley to Calzaiuoli
	rect(Rect2(72, -72, 24, 24))     # cloister courtyard
	rect(Rect2(48, -64, 24, 8))      #   its alley to Via dei Servi
	rect(Rect2(56, 48, 24, 24))      # fountain square
	rect(Rect2(48, 56, 8, 8))        #   its alley to Via del Proconsolo
	# new squares
	rect(Rect2(84, 64, 44, 36))      # Piazza Santa Croce, east
	rect(Rect2(-116, -112, 36, 28))  # Piazza San Lorenzo, north-west
	rect(Rect2(-128, 32, 24, 20))    # Piazza Santa Maria Novella, west edge
	rect(Rect2(-24, 120, 20, 68))    # the Uffizi courtyard running down to the Arno
	rect(Rect2(-120, 288, 148, 28))  # Piazza de' Pitti
	disc(Vector2(-30, 154), 9.0)     # a little irregular square off the Uffizi
	disc(Vector2(60, 150), 10.0)
	disc(Vector2(-50, -62), 8.0)
	disc(Vector2(90, -20), 8.0)
	disc(Vector2(-12, 70), 9.0)
	disc(Vector2(8, 260), 10.0)
	disc(Vector2(-92, 262), 9.0)


func _streets() -> void:
	# north from the piazza
	stroke([Vector2(44, -40), Vector2(48, -62), Vector2(41, -88), Vector2(47, -112), Vector2(42, -132)], 8)   # Via dei Servi
	stroke([Vector2(-84, -40), Vector2(-88, -66), Vector2(-80, -92), Vector2(-91, -112)], 8)                  # Via de' Martelli
	stroke([Vector2(-6, -40), Vector2(-10, -68), Vector2(-3, -94), Vector2(-9, -132)], 6)                      # Via Cavour
	stroke([Vector2(24, -40), Vector2(29, -62), Vector2(21, -82), Vector2(27, -104), Vector2(22, -132)], 4)    # a vicolo
	# north cross streets
	stroke([Vector2(-130, -84), Vector2(-104, -92), Vector2(-86, -92), Vector2(-62, -80), Vector2(-34, -91),
		Vector2(-8, -95), Vector2(20, -86), Vector2(44, -88), Vector2(72, -93), Vector2(100, -84), Vector2(130, -92)], 6)
	stroke([Vector2(-130, -58), Vector2(-108, -52), Vector2(-96, -42)], 4)
	stroke([Vector2(72, -50), Vector2(94, -42), Vector2(118, -52), Vector2(130, -46)], 6)
	stroke([Vector2(-60, -88), Vector2(-52, -64), Vector2(-50, -42)], 4)
	# west and east of the piazza
	stroke([Vector2(-96, 0), Vector2(-112, -5), Vector2(-130, 2)], 12)               # Via Calimala
	stroke([Vector2(64, 0), Vector2(86, 7), Vector2(108, -2), Vector2(130, 5)], 10)  # Via dell'Oriuolo
	# south-east
	stroke([Vector2(40, 40), Vector2(45, 62), Vector2(40, 82), Vector2(46, 104), Vector2(43, 130), Vector2(48, 160), Vector2(44, 190)], 8)  # Via del Proconsolo
	stroke([Vector2(-40, 66), Vector2(-14, 72), Vector2(12, 65), Vector2(40, 63)], 6)   # Via del Corso
	stroke([Vector2(26, 106), Vector2(35, 125), Vector2(30, 150), Vector2(40, 172)], 6) # Via dei Neri
	stroke([Vector2(64, 76), Vector2(60, 104), Vector2(70, 126), Vector2(62, 150)], 4)
	stroke([Vector2(80, 100), Vector2(96, 124), Vector2(90, 148), Vector2(104, 170), Vector2(100, 188)], 6)
	stroke([Vector2(-80, 120), Vector2(-76, 140), Vector2(-74, 160), Vector2(-72, 190)], 8)  # the way to the Ponte Vecchio
	stroke([Vector2(-100, 98), Vector2(-104, 120), Vector2(-96, 146), Vector2(-100, 172), Vector2(-96, 190)], 6)
	stroke([Vector2(-128, 110), Vector2(-110, 112), Vector2(-96, 104), Vector2(-80, 100)], 5)
	stroke([Vector2(-126, 140), Vector2(-112, 146), Vector2(-100, 146)], 4)
	stroke([Vector2(-60, 126), Vector2(-52, 146), Vector2(-56, 170), Vector2(-48, 188)], 4)
	stroke([Vector2(-40, 20), Vector2(-48, 42)], 4)
	stroke([Vector2(-100, 52), Vector2(-96, 76), Vector2(-100, 96)], 4)
	stroke([Vector2(-100, 70), Vector2(-80, 76), Vector2(-60, 80)], 4)
	stroke([Vector2(-128, 70), Vector2(-112, 74), Vector2(-100, 72)], 4)


func _lungarni() -> void:
	# the roads along both banks of the Arno
	var north: Array = []
	var south: Array = []
	var x := X0 - 4.0
	while x <= X0 + NX * CELL + 4.0:
		north.append(Vector2(x, river_z(x) - river_hw(x) - 4.0))
		south.append(Vector2(x, river_z(x) + river_hw(x) + 4.0))
		x += 12.0
	stroke(north, 8)
	stroke(south, 8)


func _oltrarno() -> void:
	# across the river, the south bank
	stroke([Vector2(-72, 230), Vector2(-68, 252), Vector2(-62, 274), Vector2(-58, 292)], 8)   # Via Guicciardini
	stroke([Vector2(-130, 256), Vector2(-104, 262), Vector2(-76, 254)], 6)
	stroke([Vector2(-44, 238), Vector2(-38, 262), Vector2(-46, 286)], 4)
	stroke([Vector2(-12, 238), Vector2(-6, 256), Vector2(8, 260), Vector2(22, 276), Vector2(18, 296)], 5)
	stroke([Vector2(36, 238), Vector2(42, 260), Vector2(36, 284), Vector2(44, 300)], 6)
	stroke([Vector2(88, 232), Vector2(86, 258), Vector2(98, 282), Vector2(94, 304)], 6)
	stroke([Vector2(-130, 232), Vector2(-120, 254), Vector2(-128, 280)], 4)
	stroke([Vector2(60, 262), Vector2(86, 268), Vector2(112, 258), Vector2(130, 264)], 5)
	stroke([Vector2(-92, 262), Vector2(-96, 286)], 4)
	stroke([Vector2(30, 296), Vector2(58, 292), Vector2(88, 302), Vector2(130, 296)], 6)
	# the Boboli side road, behind the Pitti
	stroke([Vector2(-130, 330), Vector2(-90, 334), Vector2(-40, 336), Vector2(10, 332), Vector2(60, 336), Vector2(130, 332)], 8)
	stroke([Vector2(-122, 294), Vector2(-124, 320), Vector2(-120, 334)], 4)
	stroke([Vector2(30, 300), Vector2(34, 320), Vector2(30, 334)], 4)


func _bridges() -> void:
	# Ponte Vecchio: a road down the middle, shops either side
	for i in NX:
		for j in NZ:
			var c := center(i, j)
			if t[idx(i, j)] != WATER:
				continue
			var dx := c.x - PV_X
			if absf(dx) < 4.0:
				t[idx(i, j)] = OPEN
			elif absf(dx) < 12.0:
				t[idx(i, j)] = SHOPS
	# the two plain bridges: a road 8 m wide
	for b in BRIDGES:
		if String(b[2]) == "pv":
			continue
		var bx: float = b[0]
		stroke([Vector2(bx, river_z(bx) - river_hw(bx) - 4.0), Vector2(bx, river_z(bx) + river_hw(bx) + 4.0)], 8, true)


func _alleys() -> void:
	# distance (in cells) from every building cell to the nearest open cell; cut through anything too deep
	for round in 40:
		var dist := PackedInt32Array()
		dist.resize(NX * NZ)
		dist.fill(-1)
		var q: Array[Vector2i] = []
		for i in NX:
			for j in NZ:
				if t[idx(i, j)] == OPEN:
					dist[idx(i, j)] = 0
					q.append(Vector2i(i, j))
		var head := 0
		while head < q.size():
			var c := q[head]
			head += 1
			var d0 := dist[idx(c.x, c.y)]
			for dd in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = c + dd
				if in_range(n.x, n.y) and t[idx(n.x, n.y)] == BLD and dist[idx(n.x, n.y)] < 0:
					dist[idx(n.x, n.y)] = d0 + 1
					q.append(n)
		var worst := Vector2i(-1, -1)
		var worst_d := DEEP
		for i in NX:
			for j in NZ:
				var d := dist[idx(i, j)]
				if d > worst_d:
					worst_d = d
					worst = Vector2i(i, j)
		if worst.x < 0:
			return
		# walk from the deepest cell down the distance gradient, wandering a little, opening cells
		var cur := worst
		var heading := Vector2i.ZERO
		var steps := 0
		while dist[idx(cur.x, cur.y)] > 0 and steps < 60:
			steps += 1
			_carve_alley_cell(cur)
			var options: Array[Vector2i] = []
			for dd in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = cur + dd
				if in_range(n.x, n.y) and dist[idx(n.x, n.y)] >= 0 and dist[idx(n.x, n.y)] <= dist[idx(cur.x, cur.y)]:
					options.append(n)
			if options.is_empty():
				break
			var pick: Vector2i = options[rng.randi() % options.size()]
			# keep going the same way for a few cells before turning, so the alley bends instead of jittering
			if heading != Vector2i.ZERO and options.has(cur + heading) and rng.randf() < 0.65:
				pick = cur + heading
			heading = pick - cur
			cur = pick


func _carve_alley_cell(c: Vector2i) -> void:
	if t[idx(c.x, c.y)] == BLD:
		t[idx(c.x, c.y)] = OPEN
		street_id[idx(c.x, c.y)] = 250 + rng.randi() % 5


# ---------------------------------------------------------------- picture of the plan

func make_image(px: int = 4) -> Image:
	var img := Image.create(NX * px, NZ * px, false, Image.FORMAT_RGBA8)
	for i in NX:
		for j in NZ:
			var col := Color(0.20, 0.17, 0.14)
			match t[idx(i, j)]:
				OPEN:
					col = Color(0.80, 0.74, 0.62)
				WATER:
					col = Color(0.30, 0.52, 0.62)
				SHOPS:
					col = Color(0.70, 0.45, 0.25)
			for a in px:
				for b in px:
					img.set_pixel(i * px + a, j * px + b, col)
	return img
