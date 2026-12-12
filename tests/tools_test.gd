extends SceneTree
## Rope, crowbar and lockpick.
##   godot --headless --fixed-fps 60 --path . -s tests/tools_test.gd

var ok := true
var G: Node

func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		ok = false


func _initialize() -> void:
	G = root.get_node("Game")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for c in main.get_children():
		if c is CharacterBody3D:
			c.queue_free()
	await physics_frame
	await physics_frame
	var city: Node = main.get_node("Florence")
	var player := CharacterBody3D.new()
	player.set_script(load("res://scripts/player.gd"))
	root.add_child(player)
	await physics_frame
	var LC = load("res://scripts/loot.gd")
	var TD = load("res://scripts/trapdoor.gd")

	# --- crowbar on a crate: better loot, needs the tool
	var crate = LC.create(Vector3(0, 0.4, 0), Vector3(1, 0.8, 0.7))
	main.add_child(crate)
	G.inventory.erase("crowbar")
	check(crate.use_tool(player), "F on a crate is handled even without a crowbar")
	check(not crate.opened, "...but it stays shut")
	G.add_item("crowbar")
	check(crate.tool_hint() != "", "with a crowbar the crate shows an F hint")
	var m0: int = G.money
	crate.use_tool(player)
	check(crate.opened and G.money >= m0 + 40, "crowbar pries it open for at least 40 lire (%d -> %d)" % [m0, G.money])

	# --- locked hatch: E refuses, lockpick opens it silently
	var hatch = TD.create(Vector3(5, 1, 5), Basis(), 1.4, 1.4)
	hatch.locked = true
	main.add_child(hatch)
	hatch._body.interact(player)
	check(hatch.is_open == false and hatch.locked, "E on a locked hatch does nothing")
	G.inventory.erase("lockpick")
	G.add_item("crowbar")
	G.add_item("lockpick")
	hatch._body.use_tool(player)
	check(not hatch.locked and hatch.is_open, "a tool opens the hatch")

	# --- rope: find a tall flat-roofed building and hook a rope up its front
	var found := false
	var placed := false
	G.add_item("rope", 3)
	for b in city.buildings:
		if not bool(b.get("is_flat", false)) or String(b["style"]) == "chiesa" or not b["hollow"]:
			continue
		var base: Vector3 = b["pos"]
		var h: float = b["h"]
		if h > 24.0 or h < 6.0:
			continue
		# stand a few metres off the long south wall, away from its door
		var w: float = b["w"]
		var d: float = b["d"]
		var wall := base + Vector3(w * 0.5, 0, d)
		player.global_position = wall + Vector3(0, 0.1, 3.0)
		await physics_frame
		await physics_frame
		var before: int = G.count("rope")
		if player.place_rope(wall + Vector3(0, 1.5, 0.0), Vector3(0, 0, 1)):
			placed = true
			check(G.count("rope") == before - 1, "throwing spends one rope")
			var rope: Node3D = null
			for c in player.get_parent().get_children():
				if c.get("rope") == true:
					rope = c
			check(rope != null and rope.height > 3.0, "a rope ladder hangs up the wall (%.1f m)" % (rope.height if rope else 0.0))
			player.global_position = rope.global_position + rope.normal * 1.0 + Vector3(0, 0.05, 0)
			player.mount_ladder(rope, false)
			check(int(player.state) == player.State.LADDER, "the rope can be mounted")
			found = true
			break
	check(placed, "found a wall the rope would hook onto")
	print("ALL OK" if ok else "SOME FAILED")
	quit()
