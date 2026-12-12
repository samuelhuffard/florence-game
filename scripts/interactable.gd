class_name Interactable
extends StaticBody3D
## Anything the player can look at and press E on.
## Physics layer 1 = world (the player collides with it), layer 2 = "interactable" (the
## player's E-ray only sees layer 2). An Interactable sits on both unless `solid` is false.

var prompt := "Use"
var prompt_fn := Callable()   # optional: returns the prompt text dynamically
var action := Callable()      # called with the player when E is pressed
## Tools that work on this thing with F: {tool item id: Callable(player)} and a label per tool.
var tool_actions := {}
var tool_labels := {}
var tool_missing := "Needs a tool."


## The Game autoload, fetched at runtime so test scripts that name this class still compile.
func _game() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("Game")


func _init(solid: bool = true) -> void:
	collision_layer = 3 if solid else 2
	collision_mask = 0


func get_prompt() -> String:
	if prompt_fn.is_valid():
		return String(prompt_fn.call())
	return prompt


## The F-key hint for the best tool you are carrying ("" if this has no tool uses).
func tool_hint() -> String:
	for id in tool_actions:
		if _game().count(String(id)) > 0:
			return String(tool_labels.get(id, "Use " + _game().item_name(String(id))))
	return ""


## F pressed while looking at this. Returns true if it was handled (even if you lack the tool).
func use_tool(player: Node) -> bool:
	if tool_actions.is_empty():
		return false
	for id in tool_actions:
		if _game().count(String(id)) > 0:
			(tool_actions[id] as Callable).call(player)
			return true
	_game().say(tool_missing)
	return true


## Used up: keep it standing but stop offering the prompt.
func interactable_done() -> void:
	collision_layer = 1
	prompt_fn = Callable()
	prompt = ""


func interact(player: Node) -> void:
	if action.is_valid():
		action.call(player)


## Add a box collision shape (centered on this node).
func add_box_shape(size: Vector3, offset: Vector3 = Vector3.ZERO) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position = offset
	add_child(cs)


func add_box_mesh(size: Vector3, mat: Material, offset: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = offset
	add_child(mi)
	return mi
