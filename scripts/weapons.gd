class_name Weapons
extends RefCounted
## Weapon stats and models. Models point down -Z with their origin at the trigger hand, and carry
## three markers: "grip" (right hand), "fore" (left hand, optional) and "muzzle".

const DATA := {
	"knife": {"name": "Knife", "slot": 1, "damage": 55.0, "range": 2.3, "rate": 0.45, "mag": 0, "ammo": "", "auto": false,
		"spread": 0.0, "recoil": 0.0, "reload": 0.0, "melee": true},
	"beretta": {"name": "Beretta M34", "slot": 2, "damage": 26.0, "range": 70.0, "rate": 0.2, "mag": 7, "ammo": "pistol", "auto": false,
		"spread": 1.4, "recoil": 2.6, "reload": 1.4, "pistol": true},
	"carcano": {"name": "Carcano M91", "slot": 3, "damage": 80.0, "range": 180.0, "rate": 1.0, "mag": 6, "ammo": "rifle", "auto": false,
		"spread": 0.25, "recoil": 6.5, "reload": 2.4},
	"sten": {"name": "Sten Mk II", "slot": 4, "damage": 18.0, "range": 80.0, "rate": 0.095, "mag": 32, "ammo": "pistol", "auto": true,
		"spread": 2.2, "recoil": 1.0, "reload": 2.1},
	"molotov": {"name": "Molotov", "slot": 5, "damage": 0.0, "range": 0.0, "rate": 1.0, "mag": 0, "ammo": "", "auto": false,
		"spread": 0.0, "recoil": 0.0, "reload": 0.0, "throw": true},
	"luger": {"name": "Luger P08", "slot": 2, "damage": 30.0, "range": 70.0, "rate": 0.22, "mag": 8, "ammo": "pistol", "auto": false,
		"spread": 1.2, "recoil": 2.8, "reload": 1.5, "pistol": true},
	"lupara": {"name": "Lupara shotgun", "slot": 4, "damage": 14.0, "range": 38.0, "rate": 0.9, "mag": 2, "ammo": "shell", "auto": false,
		"spread": 4.5, "recoil": 7.5, "reload": 2.2, "pellets": 9},
	"thompson": {"name": "Thompson M1A1", "slot": 4, "damage": 16.0, "range": 85.0, "rate": 0.085, "mag": 30, "ammo": "pistol", "auto": true,
		"spread": 2.0, "recoil": 1.2, "reload": 2.2},
	"garand": {"name": "M1 Garand", "slot": 3, "damage": 55.0, "range": 190.0, "rate": 0.28, "mag": 8, "ammo": "rifle", "auto": false,
		"spread": 0.5, "recoil": 4.5, "reload": 2.3, "scope": 52.0},
	# enemy weapons (also droppable)
	"kar98": {"name": "Kar98k", "slot": 3, "damage": 34.0, "range": 160.0, "rate": 1.6, "mag": 5, "ammo": "rifle", "auto": false,
		"spread": 1.2, "recoil": 6.0, "reload": 2.6},
	"mp40": {"name": "MP 40", "slot": 4, "damage": 9.0, "range": 70.0, "rate": 0.12, "mag": 32, "ammo": "pistol", "auto": true,
		"spread": 3.5, "recoil": 1.5, "reload": 2.3},
}

## Rounds in one box of ammo bought or found.
const BOX_ROUNDS := {"pistol": 24, "rifle": 15, "shell": 12}

static var _mats := {}


static func _m(key: String) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	match key:
		"wood":
			m.albedo_color = Color(0.36, 0.20, 0.10)
			m.roughness = 0.55
		"wood_light":
			m.albedo_color = Color(0.50, 0.32, 0.17)
			m.roughness = 0.6
		"metal":
			m.albedo_color = Color(0.11, 0.11, 0.12)
			m.metallic = 0.75
			m.roughness = 0.35
		"metal_worn":
			m.albedo_color = Color(0.22, 0.22, 0.23)
			m.metallic = 0.7
			m.roughness = 0.45
		"bakelite":
			m.albedo_color = Color(0.12, 0.07, 0.05)
			m.roughness = 0.4
		"blade":
			m.albedo_color = Color(0.7, 0.7, 0.72)
			m.metallic = 0.9
			m.roughness = 0.25
		"glass":
			m.albedo_color = Color(0.35, 0.55, 0.35)
			m.roughness = 0.1
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_color.a = 0.7
		"rag":
			m.albedo_color = Color(0.85, 0.8, 0.7)
	_mats[key] = m
	return m


static func _bx(root: Node3D, size: Vector3, pos: Vector3, mat: String, rot: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _m(mat)
	mi.position = pos
	mi.rotation = rot
	root.add_child(mi)


## Cylinder along Z.
static func _cz(root: Node3D, r: float, length: float, pos: Vector3, mat: String) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = length
	cm.radial_segments = 10
	mi.mesh = cm
	mi.material_override = _m(mat)
	mi.position = pos
	mi.rotation = Vector3(PI * 0.5, 0, 0)
	root.add_child(mi)


static func _marker(root: Node3D, name_text: String, pos: Vector3) -> void:
	var n := Node3D.new()
	n.name = name_text
	n.position = pos
	root.add_child(n)


static func build_model(id: String) -> Node3D:
	var g := Node3D.new()
	g.name = "Gun"
	match id:
		"kar98", "carcano":
			var wood := "wood" if id == "kar98" else "wood_light"
			var k := 1.0 if id == "kar98" else 0.93
			_bx(g, Vector3(0.045, 0.13, 0.28), Vector3(0, -0.045, 0.22), wood, Vector3(0.12, 0, 0))     # butt
			_bx(g, Vector3(0.04, 0.055, 0.14), Vector3(0, -0.005, 0.03), wood)                       # wrist
			_bx(g, Vector3(0.05, 0.055, 0.55 * k), Vector3(0, 0.0, -0.32 * k), wood)                 # fore-stock
			_bx(g, Vector3(0.034, 0.045, 0.22), Vector3(0, 0.035, -0.11), "metal")                   # receiver
			_cz(g, 0.0095, 0.72 * k, Vector3(0, 0.04, -0.44 * k), "metal")                          # barrel
			_bx(g, Vector3(0.06, 0.012, 0.012), Vector3(0.035, 0.05, -0.04), "metal")                # bolt handle
			_bx(g, Vector3(0.012, 0.03, 0.05), Vector3(0, -0.04, -0.06), "metal")                    # trigger guard
			_bx(g, Vector3(0.014, 0.022, 0.03), Vector3(0, 0.07, -0.78 * k), "metal")                # front sight
			_marker(g, "grip", Vector3(0, -0.03, 0.02))
			_marker(g, "fore", Vector3(0, -0.03, -0.36 * k))
			_marker(g, "muzzle", Vector3(0, 0.04, -0.81 * k))
		"mp40":
			_cz(g, 0.021, 0.42, Vector3(0, 0.045, -0.2), "metal")
			_cz(g, 0.011, 0.2, Vector3(0, 0.045, -0.5), "metal")
			_bx(g, Vector3(0.032, 0.22, 0.036), Vector3(0, -0.09, -0.22), "metal")                  # magazine
			_bx(g, Vector3(0.03, 0.12, 0.045), Vector3(0, -0.04, 0.0), "bakelite", Vector3(0.3, 0, 0))   # pistol grip
			_bx(g, Vector3(0.012, 0.012, 0.28), Vector3(0.02, 0.03, 0.16), "metal")                 # folding stock
			_bx(g, Vector3(0.012, 0.012, 0.28), Vector3(-0.02, 0.03, 0.16), "metal")
			_bx(g, Vector3(0.06, 0.05, 0.012), Vector3(0, 0.02, 0.3), "metal")
			_marker(g, "grip", Vector3(0, -0.05, 0.0))
			_marker(g, "fore", Vector3(0, -0.06, -0.21))
			_marker(g, "muzzle", Vector3(0, 0.045, -0.61))
		"sten":
			_cz(g, 0.02, 0.5, Vector3(0, 0.045, -0.15), "metal_worn")
			_cz(g, 0.012, 0.16, Vector3(0, 0.045, -0.47), "metal_worn")
			_bx(g, Vector3(0.2, 0.032, 0.036), Vector3(-0.12, 0.045, -0.2), "metal_worn")           # side magazine
			_bx(g, Vector3(0.012, 0.012, 0.3), Vector3(0, 0.0, 0.18), "metal_worn")                 # skeleton stock
			_bx(g, Vector3(0.012, 0.1, 0.012), Vector3(0, -0.04, 0.32), "metal_worn")
			_bx(g, Vector3(0.025, 0.07, 0.04), Vector3(0, -0.02, 0.02), "metal_worn", Vector3(0.2, 0, 0))
			_marker(g, "grip", Vector3(0, -0.04, 0.02))
			_marker(g, "fore", Vector3(-0.17, 0.035, -0.2))
			_marker(g, "muzzle", Vector3(0, 0.045, -0.56))
		"luger":
			_bx(g, Vector3(0.024, 0.03, 0.17), Vector3(0, 0.045, -0.07), "metal")
			_cz(g, 0.008, 0.09, Vector3(0, 0.048, -0.19), "metal")
			_bx(g, Vector3(0.026, 0.11, 0.04), Vector3(0, -0.015, 0.0), "wood", Vector3(0.45, 0, 0))
			_bx(g, Vector3(0.012, 0.03, 0.05), Vector3(0, 0.07, 0.04), "metal")
			_marker(g, "grip", Vector3(0, -0.02, 0.0))
			_marker(g, "fore", Vector3(-0.03, -0.035, 0.01))
			_marker(g, "muzzle", Vector3(0, 0.048, -0.24))
		"lupara":
			_bx(g, Vector3(0.05, 0.1, 0.22), Vector3(0, -0.03, 0.15), "wood", Vector3(0.18, 0, 0))   # short stock
			_cz(g, 0.014, 0.5, Vector3(0.016, 0.03, -0.2), "metal")
			_cz(g, 0.014, 0.5, Vector3(-0.016, 0.03, -0.2), "metal")
			_bx(g, Vector3(0.05, 0.045, 0.18), Vector3(0, -0.005, -0.12), "wood")                   # fore-end
			_bx(g, Vector3(0.04, 0.03, 0.1), Vector3(0, 0.02, 0.02), "metal")
			_marker(g, "grip", Vector3(0, -0.03, 0.04))
			_marker(g, "fore", Vector3(0, -0.03, -0.12))
			_marker(g, "muzzle", Vector3(0, 0.03, -0.46))
		"thompson":
			_cz(g, 0.022, 0.4, Vector3(0, 0.045, -0.2), "metal")
			_cz(g, 0.011, 0.14, Vector3(0, 0.045, -0.47), "metal")
			_bx(g, Vector3(0.05, 0.05, 0.28), Vector3(0, 0.0, 0.05), "wood")                         # receiver and stock
			_bx(g, Vector3(0.045, 0.1, 0.2), Vector3(0, -0.03, 0.28), "wood", Vector3(0.12, 0, 0))
			_cz(g, 0.055, 0.04, Vector3(0, -0.09, -0.08), "metal_worn")                              # drum
			_bx(g, Vector3(0.025, 0.12, 0.03), Vector3(0, -0.07, -0.28), "wood")                     # vertical foregrip
			_bx(g, Vector3(0.028, 0.1, 0.04), Vector3(0, -0.06, 0.05), "wood", Vector3(0.25, 0, 0))
			_marker(g, "grip", Vector3(0, -0.05, 0.05))
			_marker(g, "fore", Vector3(0, -0.1, -0.28))
			_marker(g, "muzzle", Vector3(0, 0.045, -0.55))
		"garand":
			_bx(g, Vector3(0.045, 0.13, 0.3), Vector3(0, -0.045, 0.24), "wood", Vector3(0.12, 0, 0))
			_bx(g, Vector3(0.04, 0.055, 0.16), Vector3(0, -0.005, 0.03), "wood")
			_bx(g, Vector3(0.05, 0.055, 0.5), Vector3(0, 0.0, -0.3), "wood")
			_bx(g, Vector3(0.034, 0.045, 0.24), Vector3(0, 0.035, -0.1), "metal")
			_cz(g, 0.0095, 0.62, Vector3(0, 0.04, -0.4), "metal")
			_bx(g, Vector3(0.03, 0.02, 0.08), Vector3(0, 0.07, -0.02), "metal")                      # rear sight
			_bx(g, Vector3(0.012, 0.03, 0.05), Vector3(0, -0.04, -0.06), "metal")
			_marker(g, "grip", Vector3(0, -0.03, 0.02))
			_marker(g, "fore", Vector3(0, -0.03, -0.34))
			_marker(g, "muzzle", Vector3(0, 0.04, -0.72))
		"beretta":
			_bx(g, Vector3(0.026, 0.032, 0.15), Vector3(0, 0.045, -0.06), "metal")
			_bx(g, Vector3(0.026, 0.1, 0.04), Vector3(0, -0.01, 0.0), "bakelite", Vector3(0.25, 0, 0))
			_bx(g, Vector3(0.01, 0.025, 0.04), Vector3(0, 0.01, -0.035), "metal")
			_marker(g, "grip", Vector3(0, -0.02, 0.0))
			_marker(g, "fore", Vector3(-0.03, -0.035, 0.01))
			_marker(g, "muzzle", Vector3(0, 0.05, -0.14))
		"knife":
			_bx(g, Vector3(0.02, 0.025, 0.11), Vector3(0, 0, 0.02), "wood")
			_bx(g, Vector3(0.004, 0.028, 0.17), Vector3(0, 0.003, -0.12), "blade")
			_bx(g, Vector3(0.05, 0.01, 0.01), Vector3(0, 0, -0.035), "metal")
			_marker(g, "grip", Vector3(0, 0, 0.02))
			_marker(g, "muzzle", Vector3(0, 0, -0.2))
		"molotov":
			_cz(g, 0.035, 0.17, Vector3(0, 0, -0.02), "glass")
			_cz(g, 0.012, 0.06, Vector3(0, 0, -0.13), "glass")
			_bx(g, Vector3(0.02, 0.02, 0.07), Vector3(0, 0, -0.18), "rag")
			_marker(g, "grip", Vector3(0, 0, 0.0))
			_marker(g, "muzzle", Vector3(0, 0, -0.2))
	return g


## Where the weapon's origin sits relative to the chest joint, for a body holding it.
static func carry_offset(id: String, aiming: bool) -> Vector3:
	if DATA.has(id) and DATA[id].get("pistol", false):
		return Vector3(0.05, 0.12, -0.42) if aiming else Vector3(0.14, -0.12, -0.25)
	if id == "knife" or id == "molotov":
		return Vector3(0.18, -0.15, -0.22)
	return Vector3(0.12, 0.1, -0.2) if aiming else Vector3(0.1, -0.06, -0.24)


static func carry_pitch(id: String, aiming: bool) -> float:
	if aiming:
		return 0.0
	if id == "knife" or id == "molotov":
		return -0.3
	return -0.55
