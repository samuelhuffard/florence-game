class_name AmmoPickup
extends Area3D
## A dropped ammo box: walk over it to pick it up.

var item := "ammo_pistol"
var _t := 0.0


static func create(pos: Vector3, item_id: String) -> AmmoPickup:
	var a := AmmoPickup.new()
	a.item = item_id
	a.position = pos
	a.collision_layer = 0
	a.collision_mask = 1
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.8
	cs.shape = sh
	a.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.25, 0.14, 0.16)
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.33, 0.22)
	mat.emission_enabled = true
	mat.emission = Color(0.4, 0.45, 0.2)
	mat.emission_energy_multiplier = 0.3
	mi.material_override = mat
	a.add_child(mi)
	a.body_entered.connect(a._on_body)
	return a


func _process(delta: float) -> void:
	_t += delta
	rotation.y += delta * 1.5
	if _t > 90.0:
		queue_free()


func _on_body(body: Node) -> void:
	if body.is_in_group("player"):
		Game.add_item(item)
		Game.say("+%d %s rounds" % [int(Weapons.BOX_ROUNDS.get(item.trim_prefix("ammo_"), 20)), item.trim_prefix("ammo_")])
		queue_free()
