class_name NavGrid
extends RefCounted
## Walkable-ground grid for street-level AI: 4 m cells over the whole map (the same cells CityLayout uses). A cell is walkable if
## it's open ground (street / square) and a body-sized box at its centre hits nothing (so the
## cathedral, fountains, tanks, sandbags and rubble are all obstacles). Paths come from AStarGrid2D.

const X0 := -128.0
const Z0 := -128.0
const CS := 4.0
const NX := 64
const NZ := 120

var walk := PackedByteArray()
var astar := AStarGrid2D.new()
var walkable_cells: Array[Vector2i] = []


func build(space: PhysicsDirectSpaceState3D, is_open: Callable) -> void:
	walk.resize(NX * NZ)
	astar.region = Rect2i(0, 0, NX, NZ)
	astar.cell_size = Vector2(1, 1)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()
	var q := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.2, 1.2, 2.2)
	q.shape = box
	q.collision_mask = 1
	for i in NX:
		for j in NZ:
			var c := center(Vector2i(i, j))
			var ok: bool = is_open.call(Vector2(c.x, c.z))
			if ok:
				q.transform = Transform3D(Basis(), Vector3(c.x, 1.05, c.z))
				ok = space.intersect_shape(q, 1).is_empty()
			walk[i * NZ + j] = 1 if ok else 0
			astar.set_point_solid(Vector2i(i, j), not ok)
			if ok:
				walkable_cells.append(Vector2i(i, j))


## Make every cell within r metres of p unwalkable (the safe house's doorstep: patrols keep out).
func block_circle(p: Vector3, r: float) -> void:
	var kept: Array[Vector2i] = []
	for c in walkable_cells:
		var cc := center(c)
		if Vector2(cc.x - p.x, cc.z - p.z).length() < r:
			walk[c.x * NZ + c.y] = 0
			astar.set_point_solid(c, true)
		else:
			kept.append(c)
	walkable_cells = kept


func center(c: Vector2i) -> Vector3:
	return Vector3(X0 + (c.x + 0.5) * CS, 0.0, Z0 + (c.y + 0.5) * CS)


func cell_of(p: Vector3) -> Vector2i:
	return Vector2i(clampi(int((p.x - X0) / CS), 0, NX - 1), clampi(int((p.z - Z0) / CS), 0, NZ - 1))


func is_walkable(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < NX and c.y < NZ and walk[c.x * NZ + c.y] == 1


func nearest_walkable(c: Vector2i, max_r: int = 6) -> Vector2i:
	if is_walkable(c):
		return c
	for r in range(1, max_r + 1):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				var k := Vector2i(c.x + dx, c.y + dy)
				if is_walkable(k):
					return k
	return Vector2i(-1, -1)


## World-space route from a to b (empty if there is none).
func path(a: Vector3, b: Vector3) -> PackedVector3Array:
	var ca := nearest_walkable(cell_of(a))
	var cb := nearest_walkable(cell_of(b))
	var out := PackedVector3Array()
	if ca.x < 0 or cb.x < 0:
		return out
	var ids := astar.get_id_path(ca, cb)
	for id in ids:
		out.append(center(id))
	if out.size() > 0:
		out[out.size() - 1] = Vector3(b.x, 0.0, b.z) if is_walkable(cell_of(b)) else out[out.size() - 1]
	return out


func random_cell(rng: RandomNumberGenerator) -> Vector2i:
	return walkable_cells[rng.randi() % walkable_cells.size()]
