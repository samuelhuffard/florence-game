class_name Person
extends Interactable
## A person you can talk to, or buy from if `shop_kind` is set. Uses the full HumanModel, so
## they look like people. Civilians with `wander_grid` set walk around the city and run from
## gunfire.

var npc_name := "Civilian"
var lines: Array = []
var shop_kind := ""
var wander_grid: NavGrid = null
var rng := RandomNumberGenerator.new()
var model: HumanModel
var _line := 0
var _path := PackedVector3Array()
var _pi := 0
var _wait := 0.0
var _speed := 1.25
var _panic_t := 0.0


static func create(name_text: String, pos: Vector3, face: Vector3, shirt: Color, dialogue: Array,
		shop: String = "", hat: bool = false) -> Person:
	var p := Person.new(true)
	p.npc_name = name_text
	p.lines = dialogue
	p.shop_kind = shop
	p.position = pos
	p.rotation.y = atan2(-face.x, -face.z)
	p.prompt_fn = func() -> String:
		return ("Shop with %s" if p.shop_kind != "" else "Talk to %s") % p.npc_name
	p.action = func(player) -> void: p._talk(player)
	p._build(shirt, hat)
	return p


func _build(shirt: Color, hat: bool) -> void:
	var h := hash(npc_name)
	var face := absi(h) % 8
	var outfit := {
		"kind": "civilian",
		"face": face,
		"top": shirt,
		"bottom": Color(0.2, 0.19, 0.18).lerp(shirt, 0.25),
		"hat": "fedora" if hat else "none",
		"hat_color": Color(0.2, 0.17, 0.13),
		"gun": "",
	}
	if shop_kind == "armeria":
		outfit["scarf"] = Color(0.6, 0.08, 0.06)
	model = HumanModel.create(outfit)
	add_child(model)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.32
	cap.height = 1.8
	cs.shape = cap
	cs.position = Vector3(0, 0.9, 0)
	add_child(cs)


func _talk(player: Node) -> void:
	var hud: Object = player.get("hud")
	if hud == null:
		return
	if shop_kind != "":
		var shop: Dictionary = Game.SHOPS[shop_kind]
		hud.show_shop(String(shop["title"]) + " - " + npc_name, String(shop["greeting"]), shop["items"], bool(shop.get("buys", false)))
	elif not lines.is_empty():
		hud.show_text(npc_name, String(lines[_line % lines.size()]))
		_line += 1


## Gunfire nearby: run somewhere else for a while.
func panic(from: Vector3) -> void:
	if wander_grid == null:
		return
	_panic_t = 10.0
	_speed = 4.6
	var away := (global_position - from)
	away.y = 0
	var dest := global_position + away.normalized() * 40.0
	_path = wander_grid.path(global_position, dest)
	_pi = 0
	_wait = 0.0


func _physics_process(delta: float) -> void:
	if wander_grid == null:
		model.move_speed = 0.0
		return
	if _panic_t > 0.0:
		_panic_t -= delta
		if _panic_t <= 0.0:
			_speed = 1.25
	if _wait > 0.0:
		_wait -= delta
		model.move_speed = 0.0
		return
	if _pi >= _path.size():
		for attempt in 5:
			var c := wander_grid.random_cell(rng)
			var dest := wander_grid.center(c)
			if dest.distance_to(global_position) < 60.0:
				_path = wander_grid.path(global_position, dest)
				_pi = 0
				if _path.size() > 1:
					break
		_wait = rng.randf_range(2.0, 8.0) if _panic_t <= 0.0 else 0.0
		return
	var tgt := _path[_pi]
	var to := Vector3(tgt.x - global_position.x, 0, tgt.z - global_position.z)
	if to.length() < 0.5:
		_pi += 1
		return
	var step := to.normalized() * _speed * delta
	global_position += step
	rotation.y = lerp_angle(rotation.y, atan2(-to.x, -to.z), clampf(delta * 6.0, 0.0, 1.0))
	model.move_speed = _speed
