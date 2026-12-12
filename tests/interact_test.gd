extends SceneTree
## Roof access and the economy:
##  - climb a house's ladder from the top floor; a shut hatch must stop you under it
##  - open the hatch with E (Interactable.interact), climb out onto the roof
##  - come back down the ladder from the roof
##  - drop in through the open hatch
##  - loot crates, shop purchases, coins, the starter chest
##   LIMIT=30 godot --headless --fixed-fps 60 --path . -s tests/interact_test.gd

func _initialize() -> void:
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

	var limit := int(OS.get_environment("LIMIT")) if OS.get_environment("LIMIT") != "" else 30
	var n := 0
	var blocked_ok := 0
	var out_ok := 0
	var down_ok := 0
	var drop_ok := 0
	var fails: Array[String] = []
	for b in city.buildings:
		if n >= limit:
			break
		if not b.has("node") or not b["hollow"] or b["style"] == "chiesa":
			continue
		var node: Node3D = b["node"]
		var ladder: Ladder = null
		var hatch: Trapdoor = null
		for c in node.get_children():
			if c is Ladder:
				ladder = c
			elif c is Trapdoor:
				hatch = c
		if ladder == null or hatch == null:
			continue
		n += 1
		var base := ladder.w_base()
		var nrm := ladder.w_normal()
		var label := "%s %s" % [b["style"], str(b["pos"])]

		# 1. climb up with the hatch shut: must stop below it
		player.state = 0
		player.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
		player.global_position = base + nrm * 1.3 + Vector3(0, 0.05, 0)
		player.velocity = Vector3.ZERO
		await physics_frame
		player.mount_ladder(ladder, false)
		player.sim = {"fwd": true}
		for i in 500:
			await physics_frame
		var y_shut: float = player.global_position.y
		if player.state == 4 and y_shut < hatch.global_position.y - 1.0:
			blocked_ok += 1
		else:
			fails.append("SHUT   %s state=%d y=%.2f hatch_y=%.2f" % [label, player.state, y_shut, hatch.global_position.y])

		# 2. open the hatch the way a player would (E on it), then climb out
		if hatch.locked:
			# bolted hatch: E must refuse, then a lockpick (F) opens it
			hatch._body.interact(player)
			if hatch.is_open:
				fails.append("LOCK   %s opened without a tool" % label)
			root.get_node("Game").add_item("lockpick")
			hatch._body.use_tool(player)
		else:
			hatch._body.interact(player)
		for i in 60:
			await physics_frame
		var exit_y: float = ladder.w_exit().y
		var got_out := false
		for i in 600:
			await physics_frame
			if player.state == 0 and player.global_position.y >= exit_y - 0.4:
				got_out = true
				break
		player.sim = {}
		if got_out:
			out_ok += 1
		else:
			fails.append("OUT    %s state=%d y=%.2f exit_y=%.2f open=%s" % [label, player.state, player.global_position.y, exit_y, str(hatch.is_open)])

		# 3. back down the ladder from the roof
		player.sim = {}
		await physics_frame
		player.global_position = ladder.w_exit() + Vector3(0, 0.1, 0)
		player.velocity = Vector3.ZERO
		await physics_frame
		player.mount_ladder(ladder, true)
		player.sim = {"back": true}
		var got_down := false
		for i in 900:
			await physics_frame
			if player.state == 0 and absf(player.global_position.y - base.y) < 0.6:
				got_down = true
				break
		player.sim = {}
		if got_down:
			down_ok += 1
		else:
			fails.append("DOWN   %s state=%d y=%.2f base_y=%.2f" % [label, player.state, player.global_position.y, base.y])

		# 4. drop in through the open hatch from the roof
		await physics_frame
		var hp: Vector3 = hatch.global_position + hatch._base_basis.x * (hatch.length * 0.5)
		player.global_position = hp + Vector3(0, 0.7, 0)
		player.velocity = Vector3.ZERO
		player.state = 0
		for i in 120:
			await physics_frame
		if player.global_position.y < hatch.global_position.y - 0.5:
			drop_ok += 1
		else:
			fails.append("DROP   %s y=%.2f hatch_y=%.2f" % [label, player.global_position.y, hatch.global_position.y])
	print("Ladders+hatches (%d houses): shut hatch stops you %d, climb out %d, climb down %d, drop in %d" % [n, blocked_ok, out_ok, down_ok, drop_ok])
	for f in fails.slice(0, 10):
		print("  FAIL ", f)

	# ---- economy
	var Game: Node = root.get_node("Game")
	Game.money = 0
	Game.inventory = {}
	Game.ammo = {"pistol": 0, "rifle": 0}
	var crate: Node = load("res://scripts/loot.gd").create(Vector3.ZERO, Vector3(1, 1, 1), true)
	root.add_child(crate)
	crate.interact(player)
	var kit_ok: bool = Game.money == 150 and Game.count("bread") == 2 and Game.count("beretta") == 1 and int(Game.ammo["pistol"]) == 48
	crate.interact(player)
	var kit_once: bool = Game.money == 150
	print("Starter chest gives 150 lire + pistol + 48 rounds + bread: ", kit_ok, " (only once: ", kit_once, ")")

	Game.money = 40
	Game.inventory = {}
	var msg1: String = Game.buy("bread")
	var msg2: String = Game.buy("beretta")
	print("Shop: bought bread -> money ", Game.money, " [", msg1, "]; can't afford pistol -> [", msg2, "] money still ", Game.money)
	var shop_ok: bool = Game.money == 34 and Game.count("bread") == 1 and msg2.begins_with("Not enough")

	var found := 0
	var searched := 0
	for b in city.buildings:
		if not b.has("node"):
			continue
		for c in (b["node"] as Node3D).get_children():
			if c.has_method("_open") and searched < 25:
				var before: int = Game.money + Game.inventory.size()
				c.interact(player)
				searched += 1
				if Game.money + Game.inventory.size() != before:
					found += 1
	print("Searched %d loot crates, %d had something" % [searched, found])

	Game.money = 0
	var coin: Node = load("res://scripts/coin.gd").create(Vector3(0, 100, 0), 25)
	root.add_child(coin)
	coin._on_body(player)
	print("Coin pickup: ", Game.money == 25)
	var all_ok: bool = blocked_ok == n and out_ok == n and down_ok == n and drop_ok == n and kit_ok and kit_once and shop_ok
	print("ALL OK" if all_ok else "SOME FAILED")
	quit()
