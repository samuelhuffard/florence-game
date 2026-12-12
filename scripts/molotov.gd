class_name Molotov
extends RigidBody3D
## A thrown bottle. Shatters on the first hit and leaves a patch of fire that burns anyone in it.

var _thrower: Node
var _done := false


static func throw(thrower: Node, from: Vector3, vel: Vector3) -> void:
	var m := Molotov.new()
	m._thrower = thrower
	m.collision_layer = 0
	m.collision_mask = 1 | 4
	m.contact_monitor = true
	m.max_contacts_reported = 2
	m.continuous_cd = true
	m.mass = 0.8
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.08
	cs.shape = sh
	m.add_child(cs)
	m.add_child(Weapons.build_model("molotov"))
	var world := thrower.get_tree().current_scene if thrower.get_tree().current_scene else thrower.get_tree().root
	world.add_child(m)
	m.global_position = from
	m.linear_velocity = vel
	m.angular_velocity = Vector3(randf_range(-8, 8), 0, randf_range(-8, 8))
	m.body_entered.connect(m._on_hit)


func _on_hit(_body: Node) -> void:
	if _done:
		return
	_done = true
	FireZone.spawn(self, global_position, _thrower)
	FX.sound(self, global_position, "fire", 2.0)
	queue_free()
