extends SceneTree
## Soldiers, civilians and combat.
##   godot --headless --fixed-fps 60 --path . -s tests/ai_test.gd

func _wait(n: int) -> void:
	for i in n:
		await physics_frame


func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(5)
	var director: Node = main.get_node("Director")
	while not director.ready_done:
		await physics_frame
	var player: CharacterBody3D = null
	for c in main.get_children():
		if c is CharacterBody3D and c.is_in_group("player"):
			player = c
	var game: Node = root.get_node("Game")
	var ok := true

	# ---- 1. patrols: everyone moves, nobody falls through the world, sentries stay up
	var start := {}
	for s in director.soldiers:
		start[s] = s.global_position
	var civ_start := {}
	for c in director.civilians:
		civ_start[c] = c.global_position
	await _wait(60 * 30)
	var moved := 0
	var street := 0
	var fell := 0
	var roof_ok := 0
	var roofers := 0
	for s in director.soldiers:
		if not is_instance_valid(s) or not start.has(s):
			continue
		var d: float = (s.global_position - start[s]).length()
		if s.global_position.y < -1.0:
			fell += 1
		if s.roof_points.is_empty():
			street += 1
			if d > 6.0:
				moved += 1
		else:
			roofers += 1
			if s.global_position.y > 5.0:
				roof_ok += 1
	var civ_moved := 0
	for c in director.civilians:
		if (c.global_position - civ_start[c]).length() > 4.0:
			civ_moved += 1
	print("Patrol (30 s): %d/%d street soldiers walked >6 m, %d/%d sentries still on their roofs, %d fell, %d/%d civilians walked" % [moved, street, roof_ok, roofers, fell, civ_moved, director.civilians.size()])
	ok = ok and moved >= street * 0.7 and roof_ok == roofers and fell == 0

	# ---- 2. a soldier spots the player and shoots
	var target: Node = null
	for s in director.soldiers:
		if is_instance_valid(s) and s.roof_points.is_empty():
			target = s
			break
	# the player stood at the safe house for 30 s while the patrols walked past; if they shot him, let him respawn first
	while player.dead:
		await physics_frame
	await _wait(5)
	# Stage the duel: the streets are narrow and crooked now, so clear the other soldiers away and put this one
	# 5 m from the player in the open piazza (inside the 6 m everyone notices you at, so facing doesn't matter).
	for s in director.soldiers.duplicate():
		if s != target and is_instance_valid(s):
			director.soldiers.erase(s)
			s.queue_free()
	var stand := Vector3(-20, 0.1, 22)
	player.global_position = stand
	player.velocity = Vector3.ZERO
	target.global_position = stand + Vector3(5, 0, 0)
	target.look_at(Vector3(stand.x, target.global_position.y, stand.z), Vector3.UP)
	target._perceive_t = 0.0   # a soldier far from the player only looks around once a second; make him look now
	game.health = 100.0
	game.armor = 0.0
	var spotted := false
	var hurt := false
	for i in 60 * 12:
		await physics_frame
		if is_instance_valid(target) and target.state == 2:
			spotted = true
		if game.health < 100.0:
			hurt = true
			break
	print("Spotting: soldier went to combat=%s, player took damage=%s (health %d)" % [str(spotted), str(hurt), int(game.health)])
	ok = ok and spotted and hurt

	# ---- 3. the player shoots back: kill, ragdoll, loot, respawn queued
	game.health = 100.0
	game.add_item("beretta")
	game.add_item("ammo_pistol", 4)
	player.combat.select("beretta")
	var kills_before: int = game.kills
	var queue_before: int = director._queue.size()
	var killed := false
	for i in 60 * 15:
		if not is_instance_valid(target):
			killed = true
			break
		# aim at the target's chest
		var tp: Vector3 = target.global_position + Vector3(0, 1.3, 0)
		var eye: Vector3 = player.camera.global_position
		var flat := Vector3(tp.x - eye.x, 0, tp.z - eye.z)
		player.rotation.y = atan2(-flat.x, -flat.z)
		player.head.rotation.x = atan2(tp.y - eye.y, flat.length())
		player.sim = {"fire": (i % 16) < 2}
		game.health = 100.0
		await physics_frame
	player.sim = {}
	await _wait(10)
	var ragdolls := 0
	var everything: Array = main.get_children() + root.get_children()
	for c in everything:
		if c.name.begins_with("Ragdoll"):
			ragdolls += 1
	var coins := 0
	for c in everything:
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("coin.gd"):
			coins += 1
	print("Combat: killed=%s kills %d->%d, ragdolls in scene=%d, coins dropped=%d, respawns queued %d->%d" % [str(killed), kills_before, game.kills, ragdolls, coins, queue_before, director._queue.size()])
	ok = ok and killed and ragdolls >= 1 and director._queue.size() > queue_before

	# ---- 4. respawn: fast-forward the queue
	var count_before: int = director.soldiers.size()
	for e in director._queue:
		e["t"] = 0.0
	await _wait(5)
	print("Respawn: soldiers %d -> %d" % [count_before, director.soldiers.size()])
	ok = ok and director.soldiers.size() > count_before

	# ---- 5. gunfire makes civilians run
	var c0: Node = director.civilians[0]
	director.hear_noise(c0.global_position + Vector3(3, 0, 0), 60.0)
	await _wait(3)
	print("Panic: civilian speed after gunfire = %.1f m/s" % c0._speed)
	ok = ok and c0._speed > 3.0
	print("ALL OK" if ok else "SOME FAILED")
	quit()
