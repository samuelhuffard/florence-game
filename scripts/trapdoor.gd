class_name Trapdoor
extends Node3D
## A hinged hatch. The node origin is the hinge; local +X runs away from the hinge across the
## panel, local +Y is the surface normal, local Z is the hinge axis. Rotating about local Z
## by a positive angle lifts the free edge, so opening swings it up and over.

var length := 1.4
var width := 1.4
var is_open := false
var locked := false
var _base_basis := Basis()
var _body: Interactable
var _tween: Tween


static func create(pos: Vector3, basis: Basis, length_m: float, width_m: float) -> Trapdoor:
	var t := Trapdoor.new()
	t.position = pos
	t.basis = basis
	t._base_basis = basis
	t.length = length_m
	t.width = width_m
	t._build()
	return t


func _build() -> void:
	_body = Interactable.new(true)
	_body.prompt_fn = func() -> String:
		if locked:
			return "Locked hatch"
		return "Close hatch" if is_open else "Open hatch"
	_body.action = func(_p) -> void:
		if locked:
			_g().say("Locked from inside. Press F with a lockpick or a crowbar.")
			return
		toggle()
	_body.tool_actions = {
		"lockpick": func(_p) -> void: _unlock(false),
		"crowbar": func(_p) -> void: _unlock(true),
	}
	_body.tool_labels = {"lockpick": "Pick the lock", "crowbar": "Force the hatch (loud)"}
	_body.tool_missing = "Locked. You need a lockpick or a crowbar."
	var mat := CityMaterials.pbr("wood_planks", 0.7)
	_body.add_box_mesh(Vector3(length, 0.09, width), mat, Vector3(length * 0.5, -0.045, 0))
	_body.add_box_shape(Vector3(length, 0.09, width), Vector3(length * 0.5, -0.045, 0))
	# an iron ring to pull it by
	var ring := CityMaterials.flat(Color(0.12, 0.11, 0.10), 0.5)
	_body.add_box_mesh(Vector3(0.22, 0.05, 0.05), ring, Vector3(length * 0.8, 0.03, 0))
	add_child(_body)


func _unlock(loud: bool) -> void:
	if not locked:
		toggle()
		return
	locked = false
	_g().say("The hatch gives way with a crack." if loud else "Click. The hatch is open.")
	if loud:
		var dirs: Array = (Engine.get_main_loop() as SceneTree).get_nodes_in_group("director")
		if not dirs.is_empty():
			dirs[0].call("hear_noise", global_position, 30.0)
	toggle()


func _g() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("Game")


func closed() -> bool:
	return not is_open


func set_angle(a: float) -> void:
	basis = _base_basis * Basis(Vector3(0, 0, 1), a)


func toggle() -> void:
	is_open = not is_open
	if _tween:
		_tween.kill()
	_tween = create_tween()
	var from := 0.0 if is_open else deg_to_rad(105.0)
	var to := deg_to_rad(105.0) if is_open else 0.0
	_tween.tween_method(set_angle, from, to, 0.45).set_trans(Tween.TRANS_SINE)
