class_name EnemyDirector
extends Node
## Keeps the city populated: street patrols, rooftop sentries and walking civilians.
## Dead soldiers come back after RESPAWN seconds, somewhere you can't see.

const STREET_SOLDIERS := 30
const ROOF_SENTRIES := 12
const CIVILIANS := 24
const RESPAWN := 35.0

var city: Node
var player: Node3D
var grid: NavGrid
var rng := RandomNumberGenerator.new()
var soldiers: Array = []
var civilians: Array = []
var _queue: Array = []     # [{t, roof}]
var _roofs: Array = []     # candidate rooftop patrol loops
var ready_done := false


static func noise(n: Node, pos: Vector3, radius: float) -> void:
	for d in n.get_tree().get_nodes_in_group("director"):
		d.call("hear_noise", pos, radius)


func _ready() -> void:
	add_to_group("director")
	rng.seed = 1944
	await get_tree().physics_frame
	await get_tree().physics_frame
	grid = NavGrid.new()
	grid.build(get_viewport().get_world_3d().direct_space_state, Callable(city, "_is_open"))
	grid.block_circle(Vector3(-96, 0, 24), 26.0)   # nobody patrols the safe house doorstep
	_collect_roofs()
	for i in STREET_SOLDIERS:
		_spawn_street(true)
	for i in mini(ROOF_SENTRIES, _roofs.size()):
		_spawn_roof(_roofs[i])
	for i in CIVILIANS:
		_spawn_civilian()
	ready_done = true
	print("Director: %d soldiers (%d on rooftops), %d civilians, %d walkable cells" % [soldiers.size(), mini(ROOF_SENTRIES, _roofs.size()), civilians.size(), grid.walkable_cells.size()])


func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		var ps := get_tree().get_nodes_in_group("player")
		player = ps[0] if not ps.is_empty() else null
	for e in _queue:
		e["t"] = float(e["t"]) - delta
	var due := _queue.filter(func(e): return float(e["t"]) <= 0.0)
	_queue = _queue.filter(func(e): return float(e["t"]) > 0.0)
	for e in due:
		if e["roof"] != null:
			_spawn_roof(e["roof"])
		else:
			_spawn_street(false)


# ------------------------------------------------------------------ spawning

func _collect_roofs() -> void:
	# flat roofs big enough to walk a loop on
	var cands: Array = []
	for b in city.get("buildings"):
		if not bool(b.get("is_flat", false)) or String(b.get("style", "")) == "chiesa":
			continue
		var w: float = b["w"]
		var d: float = b["d"]
		if w * d < 55.0:
			continue
		var p: Vector3 = b["pos"]
		var h: float = b["h"]
		var y := h + 0.15
		var m := 2.0
		cands.append([Vector3(p.x + m, y, p.z + m), Vector3(p.x + w - m, y, p.z + m), Vector3(p.x + w - m, y, p.z + d - m), Vector3(p.x + m, y, p.z + d - m)])
	# shuffle deterministically
	for i in range(cands.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = cands[i]
		cands[i] = cands[j]
		cands[j] = t
	# landmark lookouts first: Palazzo Vecchio's battlements and the top of the Loggia
	_roofs = [
		[Vector3(7.5, 22.2, 97.5), Vector3(22.5, 22.2, 97.5), Vector3(22.5, 22.2, 118.5), Vector3(7.5, 22.2, 118.5)],
		[Vector3(-26.0, 9.3, 109.5), Vector3(-9.0, 9.3, 109.5), Vector3(-9.0, 9.3, 118.5), Vector3(-26.0, 9.3, 118.5)],
	]
	_roofs.append_array(cands)


func _spawn_street(initial: bool) -> void:
	for attempt in 40:
		var c := grid.random_cell(rng)
		var p := grid.center(c)
		if p.distance_to(Vector3(-96, 0, 24)) < 28.0:
			continue      # not on the safe house doorstep
		if player != null and not initial:
			if p.distance_to(player.global_position) < 45.0 or _visible_from_player(p):
				continue
		var s := Soldier.create(p + Vector3(0, 0.1, 0), self, grid, rng.randi())
		get_parent().add_child(s)
		soldiers.append(s)
		return


## A soldier for a mission: it hunts the player at once and never respawns.
func spawn_mission_soldier(at: Vector3, exact: bool = false) -> Soldier:
	if grid == null:
		return null
	var p := at
	if not exact:
		var c := grid.nearest_walkable(grid.cell_of(at), 8)
		p = grid.center(c)
	var s := Soldier.create(p + Vector3(0, 0.1, 0), self, grid, rng.randi())
	s.set_meta("mission", true)
	get_parent().add_child(s)
	soldiers.append(s)
	if player != null:
		s.hear(player.global_position)
	return s


func _spawn_roof(points: Array) -> void:
	var s := Soldier.create(points[0], self, grid, rng.randi(), points)
	get_parent().add_child(s)
	soldiers.append(s)


func _visible_from_player(p: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(player.global_position + Vector3(0, 1.6, 0), p + Vector3(0, 1.5, 0), 1)
	q.exclude = [player.get_rid()]
	return get_viewport().get_world_3d().direct_space_state.intersect_ray(q).is_empty()


const CIV_NAMES := ["Anna", "Beppe", "Carlo", "Dina", "Elio", "Franca", "Gianni", "Ida", "Lino", "Maria", "Nino", "Olga",
	"Paolo", "Rita", "Sandro", "Tina", "Ugo", "Vera"]
const CIV_LINES := [
	"Keep moving. They stop anyone who stands still too long.",
	"My cousin says the Allies are at the Arno. My cousin says a lot of things.",
	"There's a sentry on the roof of the Palazzo. He never sleeps.",
	"If you're going to shoot, do it far from my shop, please.",
	"The bread queue was three hours today.",
	"They took the bells from San Lorenzo. For the metal.",
	"Bless you, whoever you are. Now go away before they see us talking.",
]


func _spawn_civilian() -> void:
	for attempt in 30:
		var c := grid.random_cell(rng)
		var p := grid.center(c)
		var top := Color(rng.randf_range(0.2, 0.65), rng.randf_range(0.2, 0.55), rng.randf_range(0.15, 0.5))
		var lines := [CIV_LINES[rng.randi() % CIV_LINES.size()], CIV_LINES[rng.randi() % CIV_LINES.size()]]
		var nm: String = CIV_NAMES[rng.randi() % CIV_NAMES.size()]
		var person := Person.create(nm, p, Vector3(0, 0, -1), top, lines, "", rng.randf() < 0.5)
		person.wander_grid = grid
		person.rng.seed = rng.randi()
		get_parent().add_child(person)
		civilians.append(person)
		return


# ------------------------------------------------------------------ events

func on_killed(s: Soldier, headshot: bool, source: Node) -> void:
	soldiers.erase(s)
	Game.kills += 1
	Game.changed.emit()
	for m in get_tree().get_nodes_in_group("missions"):
		m.call("on_kill", s)
	if not s.has_meta("mission"):
		_queue.append({"t": RESPAWN + rng.randf_range(0.0, 15.0), "roof": s.roof_points if not s.roof_points.is_empty() else null})
	if source != null and source.is_in_group("player"):
		var hud = source.get("hud")
		if hud != null:
			hud.killfeed("Chaz", s.rank, headshot)


func hear_noise(pos: Vector3, radius: float) -> void:
	for s in soldiers:
		if is_instance_valid(s) and s.global_position.distance_to(pos) < radius:
			s.hear(pos + Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(-4, 4)))
	for c in civilians:
		if is_instance_valid(c) and c.global_position.distance_to(pos) < radius * 0.6:
			c.call("panic", pos)


## A soldier who spots you shouts: nearby soldiers come looking.
func alert_near(from: Vector3, target: Vector3, radius: float) -> void:
	for s in soldiers:
		if is_instance_valid(s) and s.global_position.distance_to(from) < radius and s.state == Soldier.S.PATROL:
			s.hear(target)
