class_name LootCrate
extends Interactable
## A crate you can search once. `kit` = a fixed starter kit instead of random loot.

var opened := false
var kit := false
var _lid: MeshInstance3D


static func create(pos: Vector3, size: Vector3, is_kit: bool = false) -> LootCrate:
	var c := LootCrate.new(true)
	c.position = pos
	c.kit = is_kit
	if is_kit:
		c.add_to_group("kit_crate")
	var wood := CityMaterials.pbr("wood_planks", 0.7)
	c.add_box_mesh(size - Vector3(0, 0.08, 0), wood, Vector3(0, -0.04, 0))
	c._lid = c.add_box_mesh(Vector3(size.x + 0.04, 0.08, size.z + 0.04), CityMaterials.flat(Color(0.30, 0.20, 0.12), 0.8), Vector3(0, size.y * 0.5 - 0.04, 0))
	c.add_box_shape(size)
	c.prompt_fn = func() -> String: return "Empty" if c.opened else ("Open supply chest" if c.kit else "Search crate")
	c.action = func(_p) -> void: c._open()
	c.tool_actions = {"crowbar": func(_p) -> void: c._open(true)}
	c.tool_labels = {"crowbar": "Pry it open (better loot, but loud)"}
	return c


func _open(pry: bool = false) -> void:
	if opened:
		Game.say("Nothing left.")
		return
	opened = true
	if pry and not kit:
		# the crowbar gets at the good stuff at the bottom, and the crack of wood carries
		_lid.position += Vector3(0, 0.2, -0.1)
		_lid.rotation.x = -0.5
		var n := randi_range(40, 110)
		Game.add_money(n)
		var pool := ["bandage", "ammo_pistol", "ammo_rifle", "ammo_shell", "tonic", "molotov"]
		var id: String = pool[randi() % pool.size()]
		Game.add_item(id)
		Game.say("Pried it open: %d lire and %s." % [n, Game.item_name(id)])
		var dirs: Array = (Engine.get_main_loop() as SceneTree).get_nodes_in_group("director")
		if not dirs.is_empty():
			dirs[0].call("hear_noise", global_position, 28.0)
		return
	_lid.position += Vector3(0, 0.2, -0.1)
	_lid.rotation.x = -0.5
	if kit:
		Game.add_money(150)
		Game.add_item("bread", 2)
		Game.add_item("beretta")
		Game.add_item("ammo_pistol", 2)
		Game.flags["took_supplies"] = true
		Game.say("Supplies: 150 lire, a Beretta pistol, 48 rounds, 2 bread. Press 2 to draw it.")
		return
	var r := randf()
	if r < 0.5:
		var n := randi_range(8, 45)
		Game.add_money(n)
		Game.say("Found %d lire." % n)
	elif r < 0.65:
		var pool := ["bread", "bandage", "ammo_pistol", "ammo_rifle", "cheese"]
		var id: String = pool[randi() % pool.size()]
		Game.add_item(id)
		Game.say("Found: %s." % Game.item_name(id))
	elif r < 0.75:
		var n := randi_range(60, 120)
		Game.add_money(n)
		Game.say("A hidden stash: %d lire!" % n)
	else:
		Game.say("Dust and splinters.")
