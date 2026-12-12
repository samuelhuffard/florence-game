class_name ClubBuilder
extends RefCounted
## "Il Gatto Nero": a German officers' nightclub in a big palazzo near the Signoria. Picks a suitable
## hollow building after the city is built, then fills its ground floor with a bar, a lit dance floor,
## tables, a stage and a piano, hangs a neon sign over the door and leaves the Oberst's ledger on the bar.
## The mission manager reads the positions back from the map node (club_door, club_floor, club_ledger...).

const TARGET := Vector2(-58.0, 76.0)      # as close to the Signoria end of Via dei Calzaiuoli as we can get


static func build(map: Node3D) -> void:
	var best: Dictionary = {}
	var best_d := 1.0e9
	for b in map.buildings:
		if not bool(b["hollow"]) or not b.has("door_pos"):
			continue
		var style := String(b["style"])
		if style == "chiesa" or style == "bottega" or style == "torre":
			continue
		var w: float = b["w"]
		var d: float = b["d"]
		if w < 11.0 or d < 11.0:
			continue
		var has_shop := false
		for e in b["extras"]:
			if String(e["type"]) == "shop":
				has_shop = true
		if has_shop:
			continue
		var p: Vector3 = b["pos"]
		var dist := Vector2(p.x + w * 0.5, p.z + d * 0.5).distance_to(TARGET)
		if dist < best_d:
			best_d = dist
			best = b
	if best.is_empty():
		return
	best["club"] = true
	var node: Node3D = best["node"]
	var w: float = best["w"]
	var d: float = best["d"]
	var side := String(best["door_side"])
	var dn: Vector3 = best["door_n"]          # outward
	var inn := -dn
	var door: Vector3 = best["door_pos"]      # local, on the wall
	var along := Vector3(inn.z, 0, -inn.x)    # across the room
	var depth := d if (side == "n" or side == "s") else w
	var width := w if (side == "n" or side == "s") else d
	var stairs: Array[Rect2] = []
	for fl in best["flights"]:
		if float(fl["y0"]) < 0.5:
			stairs.append((fl["rect"] as Rect2).grow(1.3))
	var mat_dark := CityMaterials.flat(Color(0.07, 0.05, 0.06), 0.4)
	var mat_wood := CityMaterials.flat(Color(0.25, 0.12, 0.08), 0.5)
	var mat_brass := CityMaterials.flat(Color(0.75, 0.55, 0.2), 0.35)
	# --- helpers in the room's own frame: s = distance in from the door wall, t = offset along the wall (0 = door line)
	var door_s := 0.0
	var point := func(s: float, t: float) -> Vector3:
		return door + inn * s + along * t
	var blocked := func(p: Vector3, r: float) -> bool:
		var q := Vector2(p.x, p.z)
		for rc in stairs:
			if (rc as Rect2).grow(r).has_point(q):
				return true
		return false
	var solid := func(c: Vector3, size: Vector3, mat: Material) -> void:
		var body := StaticBody3D.new()
		body.position = c + Vector3(0, size.y * 0.5, 0)
		body.rotation.y = atan2(inn.x, inn.z)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		body.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.material_override = mat
		body.add_child(mi)
		node.add_child(body)
	var glow := func(c: Vector3, size: Vector3, col: Color, energy: float) -> void:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = energy
		mi.material_override = m
		mi.position = c
		mi.rotation.y = atan2(inn.x, inn.z)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mi)

	# --- bar along the back wall, with a shelf of bottles behind it
	var back_s := depth - 1.5
	var bar_len := minf(6.0, width - 4.0)
	var bar_c: Vector3 = point.call(back_s - 1.0, 0.0)
	solid.call(bar_c, Vector3(bar_len, 1.1, 0.7), mat_wood)
	glow.call(bar_c + Vector3(0, 1.12, 0), Vector3(bar_len + 0.1, 0.05, 0.8), Color(0.75, 0.55, 0.2), 0.3)
	for k in 9:
		var bt: float = -bar_len * 0.5 + 0.4 + k * (bar_len - 0.8) / 8.0
		var bp: Vector3 = point.call(back_s + 0.1, bt)
		var col: Color = [Color(0.1, 0.5, 0.2), Color(0.55, 0.25, 0.1), Color(0.7, 0.1, 0.1), Color(0.8, 0.7, 0.3)][k % 4]
		glow.call(bp + Vector3(0, 1.55 + (k % 2) * 0.55, 0), Vector3(0.14, 0.32, 0.14), col, 0.5)
	glow.call(point.call(back_s + 0.2, 0.0) + Vector3(0, 1.8, 0), Vector3(bar_len, 0.06, 0.4), Color(0.3, 0.15, 0.1), 0.1)

	# --- the ledger on the bar
	var ledger := Interactable.new(false)
	ledger.position = bar_c + Vector3(bar_len * 0.25 * along.x, 1.2, bar_len * 0.25 * along.z)
	ledger.add_box_mesh(Vector3(0.35, 0.06, 0.25), CityMaterials.flat(Color(0.12, 0.2, 0.12), 0.5), Vector3.ZERO)
	ledger.add_box_shape(Vector3(0.6, 0.4, 0.5))
	ledger.prompt_fn = func() -> String: return "" if bool(Game.flags.get("club_ledger", false)) else "Take the Oberst's ledger"
	ledger.action = func(_p) -> void:
		if bool(Game.flags.get("club_ledger", false)):
			return
		Game.flags["club_ledger"] = true
		Game.say("The Oberst's ledger: names, routes, ration lists. The Allies will want this.")
		ledger.visible = false
	node.add_child(ledger)

	# --- dance floor: glowing tiles in the middle of the room
	var tile_cols := [Color(0.9, 0.15, 0.6), Color(0.15, 0.7, 0.95), Color(0.95, 0.65, 0.15), Color(0.5, 0.2, 0.9)]
	var floor_s := depth * 0.5 - 1.5
	var n := 0
	for i in 4:
		for j in 4:
			var tp: Vector3 = point.call(floor_s + i * 1.3, (j - 1.5) * 1.3)
			if blocked.call(tp, 0.7):
				continue
			glow.call(tp + Vector3(0, 0.03, 0), Vector3(1.2, 0.05, 1.2), tile_cols[(i + j) % 4], 0.8)
			n += 1

	# --- tables with candles
	var spots := [[1.8, -width * 0.32], [1.8, width * 0.32], [depth * 0.62, -width * 0.32], [depth * 0.62, width * 0.32]]
	for sp in spots:
		var tp2: Vector3 = point.call(float(sp[0]), float(sp[1]))
		if blocked.call(tp2, 1.0):
			continue
		solid.call(tp2, Vector3(0.9, 0.75, 0.9), mat_wood)
		glow.call(tp2 + Vector3(0, 0.82, 0), Vector3(0.06, 0.12, 0.06), Color(1.0, 0.8, 0.4), 2.0)

	# --- stage in a far corner: a platform, a piano and a drum
	var st: Vector3 = point.call(depth - 3.0, width * 0.5 - 2.6)
	if not blocked.call(st, 2.5):
		solid.call(st, Vector3(3.4, 0.4, 2.4), mat_dark)
		solid.call(st + Vector3(0, 0.4, 0) + along * -0.5, Vector3(1.6, 0.9, 0.6), mat_dark)
		glow.call(st + Vector3(0, 0.45, 0) + along * 0.8 + inn * 0.2, Vector3(0.5, 0.5, 0.5), Color(0.6, 0.45, 0.2), 0.2)

	# --- coloured lights that drift through the party colours
	var lcols := [Color(0.95, 0.15, 0.65), Color(0.15, 0.75, 1.0), Color(1.0, 0.7, 0.2)]
	for k in 3:
		var lp: Vector3 = point.call(floor_s + 1.3 + k * 1.2, (k - 1) * 3.0)
		var l := OmniLight3D.new()
		l.position = lp + Vector3(0, 3.0, 0)
		l.light_color = lcols[k]
		l.light_energy = 2.4
		l.omni_range = 9.0
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 28.0
		l.distance_fade_length = 10.0
		l.set_script(load("res://scripts/club_lights.gd"))
		l.set("phase", float(k) * 2.1)
		node.add_child(l)

	# --- neon outside
	var sign_pos: Vector3 = door - dn * -0.0 + Vector3(0, 4.1, 0) + dn * 0.2
	var lab := Label3D.new()
	lab.text = "IL GATTO NERO"
	lab.font_size = 96
	lab.pixel_size = 0.012
	lab.outline_size = 10
	lab.modulate = Color(1.0, 0.35, 0.8)
	lab.outline_modulate = Color(0.45, 0.05, 0.3)
	lab.shaded = false
	lab.double_sided = false
	lab.position = sign_pos
	lab.basis = Basis.looking_at(-dn, Vector3.UP)
	node.add_child(lab)
	var glow_l := OmniLight3D.new()
	glow_l.position = sign_pos + dn * 1.2
	glow_l.light_color = Color(1.0, 0.3, 0.75)
	glow_l.light_energy = 2.2
	glow_l.omni_range = 11.0
	glow_l.shadow_enabled = false
	glow_l.distance_fade_enabled = true
	glow_l.distance_fade_begin = 40.0
	glow_l.distance_fade_length = 12.0
	node.add_child(glow_l)

	# --- positions for the mission and the map (world space)
	var base: Vector3 = best["pos"]
	map.set("club_door", base + door + dn * 2.5)
	map.set("club_floor", base + (point.call(floor_s + 2.0, 0.0) as Vector3))
	map.set("club_ledger", base + ledger.position)
	map.set("club_label_pos", base + sign_pos)
	var seats: Array = []
	for sp2 in [[2.5, 0.0], [4.0, -width * 0.25], [4.0, width * 0.25], [depth * 0.55, 0.0], [depth * 0.45, -width * 0.3], [depth * 0.45, width * 0.3], [depth - 3.5, 0.0], [3.0, width * 0.3]]:
		var spw: Vector3 = point.call(float(sp2[0]), float(sp2[1]))
		if not blocked.call(spw, 0.8):
			seats.append(base + spw)
	map.set("club_seats", seats)
	print("Il Gatto Nero is the %s at %s (%.0f x %.0f), %d dance tiles, %d seats" % [String(best["style"]), str(base), w, d, n, seats.size()])
