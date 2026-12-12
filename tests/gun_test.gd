extends SceneTree
## Every weapon builds and fires, slot cycling works, the armeria buys weapons back, and a dead soldier's gun can be picked up.
##   godot --headless --fixed-fps 60 --path . -s tests/gun_test.gd

var ok := true
var G: Node
var WP


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		ok = false


func _initialize() -> void:
	G = root.get_node("Game")
	WP = load("res://scripts/weapon_pickup.gd")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for c in main.get_children():
		if c is CharacterBody3D:
			c.queue_free()
	await physics_frame
	await physics_frame
	var player := CharacterBody3D.new()
	player.set_script(load("res://scripts/player.gd"))
	root.add_child(player)
	await physics_frame
	var combat = player.get("combat")
	for id in Weapons.DATA:
		G.add_item(id)
	G.add_item("ammo_pistol", 5)
	G.add_item("ammo_rifle", 5)
	G.add_item("ammo_shell", 5)
	check(combat.hotbar().size() == Weapons.DATA.size(), "hotbar lists all %d owned weapons" % Weapons.DATA.size())
	# every weapon draws and builds a model with a muzzle
	for id in Weapons.DATA:
		combat.select(id)
		var m := Weapons.build_model(id)
		check(m.get_node_or_null("muzzle") != null, "%s model has a muzzle" % id)
		m.free()
		await physics_frame
	# pressing a slot key again walks through the weapons in that slot
	combat.select("carcano")
	var seen := {}
	for i in 4:
		combat.select_slot(3)
		seen[combat.current] = true
	check(seen.size() >= 3, "slot 3 cycles through %s" % str(seen.keys()))
	# the shotgun fires several pellets and spends one shell
	combat.select("lupara")
	var before := int(combat.mags["lupara"])
	combat._cool = 0.0
	combat._fire(Weapons.DATA["lupara"])
	check(int(combat.mags["lupara"]) == before - 1, "lupara spends one shell per blast (%d -> %d)" % [before, int(combat.mags["lupara"])])
	# selling
	var money: int = G.money
	check(G.sell_price("thompson") > 0 and G.sell_price("knife") == 0, "weapons sell, the knife does not")
	G.sell("thompson")
	check(G.count("thompson") == 0 and G.money > money, "selling the Thompson pays out and removes it")
	# picking up a dropped gun
	var pk = WP.create(player.global_position + Vector3(0, 0, -2), "thompson")
	main.add_child(pk)
	pk.interact(player)
	check(G.count("thompson") == 1, "picking up a dropped Thompson adds it")
	var rounds: int = int(G.ammo["pistol"])
	var pk2 = WP.create(player.global_position, "thompson")
	main.add_child(pk2)
	pk2.interact(player)
	check(int(G.ammo["pistol"]) > rounds and G.count("thompson") == 1, "a second pickup only gives ammo")
	print("ALL OK" if ok else "SOME FAILED")
	quit()
