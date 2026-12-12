class_name WeaponPickup
extends Interactable
## A weapon dropped by a dead soldier. Press E to take it (or just the ammo if you already own one).

var weapon := "kar98"
var _t := 0.0


static func create(pos: Vector3, weapon_id: String) -> WeaponPickup:
	var w := WeaponPickup.new(false)
	w.weapon = weapon_id
	w.position = pos
	w.add_box_shape(Vector3(1.0, 0.5, 0.5))
	var model := Weapons.build_model(weapon_id)
	model.rotation = Vector3(0, randf() * TAU, PI * 0.5 * 0.0)
	model.scale = Vector3(1.4, 1.4, 1.4)
	w.add_child(model)
	w.prompt_fn = func() -> String:
		return ("Take ammo from %s" if Game.count(w.weapon) > 0 else "Pick up %s") % String(Weapons.DATA[w.weapon]["name"])
	w.action = func(p) -> void: w._take(p)
	return w


func _process(delta: float) -> void:
	_t += delta
	if _t > 180.0:
		queue_free()


func _take(player: Node) -> void:
	var d: Dictionary = Weapons.DATA[weapon]
	var kind := String(d["ammo"])
	var had := Game.count(weapon) > 0
	if not had:
		Game.add_item(weapon)
	Game.ammo[kind] = int(Game.ammo.get(kind, 0)) + int(Weapons.BOX_ROUNDS.get(kind, 20)) / 2
	Game.changed.emit()
	Game.say(("Took %s." if not had else "Took the ammo (already own %s).") % String(d["name"]))
	var combat = player.get("combat")
	if combat != null and not had:
		combat.select(weapon)
	queue_free()
