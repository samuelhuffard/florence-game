class_name HUD
extends CanvasLayer
## Shooter HUD: health / armour / stamina bars, weapon hotbar and ammo, a dynamic crosshair with
## hitmarkers, a minimap with nearby enemies, a compass, a kill feed, a damage vignette and a death
## screen, plus the "[E] ..." prompt, toasts and the text / shop panel. While the panel is open the
## player is frozen and the mouse is free.

var panel_open := false
var player: Node3D

var _hint: Label
var _objective: Label
var _banner_title: Label
var _banner_sub: Label
var _banner_t := 0.0
var objective_pos := Vector3.INF
var objective_text := ""
var mission_title := ""
var _bigmap: Control
var bigmap_open := false
var _shop_dots: Array = []     # [{pos: Vector2, kind: String}] filled the first time the map opens

## Named places on the full-screen map: [label, world x, world z].
const MAP_PLACES := [
	["Duomo", 0.0, -2.0], ["Campanile", -34.0, 22.0], ["Battistero", -68.0, 0.0],
	["Orsanmichele", -28.0, 84.0], ["Palazzo Vecchio", 12.0, 108.0], ["Loggia", -17.0, 114.0],
	["Uffizi", -14.0, 150.0], ["Ponte Vecchio", -72.0, 209.0], ["S. Trinita", -114.0, 214.0],
	["Ponte alle Grazie", 88.0, 214.0], ["Santa Croce", 104.0, 46.0], ["San Lorenzo", -102.0, -70.0],
	["S. Maria Novella", -116.0, 68.0], ["Palazzo Pitti", -46.0, 300.0], ["Safe house", -100.0, 24.0],
]
const SHOP_COLORS := {"armeria": Color(0.9, 0.25, 0.2), "ferramenta": Color(0.9, 0.6, 0.2),
	"panetteria": Color(0.95, 0.85, 0.4), "farmacia": Color(0.4, 0.85, 0.5)}
var extra_places: Array = []   # [label, Vector2] added by the world (the nightclub)
var _money: Label
var _inv: Label
var _prompt: Label
var _toast: Label
var _toast_time := 0.0
var _panel: PanelContainer
var _title: Label
var _body: RichTextLabel
var _buttons: VBoxContainer
var _shop_items: Array = []
var _greeting := ""

var _bars: Control
var _cross: Control
var _mini: Control
var _compass: Control
var _hotbar: HBoxContainer
var _ammo: Label
var _weapon_name: Label
var _feed: VBoxContainer
var _vignette: TextureRect
var _death: Control
var _hit_t := 0.0
var _hit_kill := false
var _dmg := 0.0
var _hotbar_key := ""
var _hint_t := 18.0

const GOLD := Color(0.95, 0.8, 0.45)


func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# damage vignette (under everything)
	_vignette = TextureRect.new()
	var gt := GradientTexture2D.new()
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.15, 0.5)
	var g := Gradient.new()
	g.set_color(0, Color(0.55, 0.0, 0.0, 0.0))
	g.set_color(1, Color(0.55, 0.0, 0.0, 0.8))
	g.add_point(0.62, Color(0.55, 0.0, 0.0, 0.0))
	gt.gradient = g
	gt.width = 256
	gt.height = 256
	_vignette.texture = gt
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.modulate.a = 0.0
	root.add_child(_vignette)

	_hint = _label(root, 14)
	_hint.position = Vector2(16, 12)
	_hint.text = "WASD move  Shift sprint  Space jump/grab  E use  V camera\nLMB fire  RMB aim  R reload  1-5 weapons  Q heal\nClimb: jump at a hold, W/S A/D, Space+dir hop, W pull up\nM map   F tool (rope at a wall, crowbar/lockpick on crates and hatches)"

	_compass = Control.new()
	_compass.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_compass.offset_left = -220
	_compass.offset_right = 220
	_compass.offset_top = 10
	_compass.offset_bottom = 40
	_compass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compass.draw.connect(_draw_compass)
	root.add_child(_compass)

	_mini = Control.new()
	_mini.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_mini.offset_left = -214
	_mini.offset_right = -14
	_mini.offset_top = 14
	_mini.offset_bottom = 214
	_mini.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mini.draw.connect(_draw_minimap)
	_mini.clip_contents = true
	root.add_child(_mini)

	_bigmap = Control.new()
	_bigmap.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bigmap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bigmap.visible = false
	_bigmap.draw.connect(_draw_bigmap)
	root.add_child(_bigmap)

	_money = _label(root, 20)
	_money.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_money.offset_left = -260
	_money.offset_right = -16
	_money.offset_top = 220
	_money.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	_feed = VBoxContainer.new()
	_feed.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_feed.offset_left = -360
	_feed.offset_right = -16
	_feed.offset_top = 252
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feed.alignment = BoxContainer.ALIGNMENT_BEGIN
	root.add_child(_feed)

	_bars = Control.new()
	_bars.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_bars.offset_left = 24
	_bars.offset_right = 384
	_bars.offset_top = -120
	_bars.offset_bottom = -20
	_bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bars.draw.connect(_draw_bars)
	root.add_child(_bars)

	_inv = _label(root, 13)
	_inv.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_inv.offset_left = 26
	_inv.offset_top = -146
	_inv.offset_right = 600

	_hotbar = HBoxContainer.new()
	_hotbar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_hotbar.offset_left = -520
	_hotbar.offset_right = -20
	_hotbar.offset_top = -92
	_hotbar.offset_bottom = -20
	_hotbar.alignment = BoxContainer.ALIGNMENT_END
	_hotbar.add_theme_constant_override("separation", 6)
	_hotbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hotbar)

	_ammo = _label(root, 34)
	_ammo.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_ammo.offset_left = -420
	_ammo.offset_right = -24
	_ammo.offset_top = -150
	_ammo.offset_bottom = -100
	_ammo.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_name = _label(root, 15)
	_weapon_name.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_weapon_name.offset_left = -420
	_weapon_name.offset_right = -24
	_weapon_name.offset_top = -170
	_weapon_name.offset_bottom = -150
	_weapon_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_name.add_theme_color_override("font_color", GOLD)

	_cross = Control.new()
	_cross.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cross.draw.connect(_draw_cross)
	root.add_child(_cross)

	_prompt = _label(root, 22)
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.offset_left = -300
	_prompt.offset_right = 300
	_prompt.offset_top = -200
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_toast = _label(root, 20)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toast.offset_left = -360
	_toast.offset_right = 360
	_toast.offset_top = 70
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_objective = _label(root, 19)
	_objective.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_objective.offset_left = -330
	_objective.offset_right = 330
	_objective.offset_top = 44
	_objective.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_objective.add_theme_color_override("font_color", GOLD)

	_banner_title = _label(root, 40)
	_banner_title.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_banner_title.offset_left = -520
	_banner_title.offset_right = 520
	_banner_title.offset_top = -190
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_color_override("font_color", GOLD)
	_banner_sub = _label(root, 20)
	_banner_sub.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_banner_sub.offset_left = -440
	_banner_sub.offset_right = 440
	_banner_sub.offset_top = -135
	_banner_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_death = ColorRect.new()
	(_death as ColorRect).color = Color(0.15, 0.0, 0.0, 0.55)
	_death.set_anchors_preset(Control.PRESET_FULL_RECT)
	_death.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death.visible = false
	var dl := Label.new()
	dl.text = "YOU WERE KILLED\n\nThe partisans carry you back to the safe house..."
	dl.add_theme_font_size_override("font_size", 34)
	dl.add_theme_color_override("font_color", Color(1, 0.9, 0.85))
	dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_death.add_child(dl)
	root.add_child(_death)

	_build_panel(root)
	Game.changed.connect(_refresh)
	Game.toast.connect(toast)
	_refresh()


func _label(parent: Control, size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color(1, 1, 1, 0.95))
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _build_panel(root: Control) -> void:
	_panel = PanelContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.custom_minimum_size = Vector2(680, 440)
	_panel.offset_left = -340
	_panel.offset_right = 340
	_panel.offset_top = -230
	_panel.offset_bottom = 230
	_panel.visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.08, 0.06, 0.94)
	style.border_color = Color(0.75, 0.6, 0.3)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	_panel.add_theme_stylebox_override("panel", style)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_panel.add_child(vb)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 26)
	_title.add_theme_color_override("font_color", GOLD)
	vb.add_child(_title)
	_body = RichTextLabel.new()
	_body.bbcode_enabled = true
	_body.scroll_active = true
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.custom_minimum_size = Vector2(0, 200)
	_body.add_theme_font_size_override("normal_font_size", 17)
	_body.add_theme_color_override("default_color", Color(0.93, 0.9, 0.82))
	vb.add_child(_body)
	_buttons = VBoxContainer.new()
	_buttons.add_theme_constant_override("separation", 4)
	vb.add_child(_buttons)
	var close := Button.new()
	close.text = "Close  (Esc)"
	close.pressed.connect(close_panel)
	vb.add_child(close)
	root.add_child(_panel)


func _refresh() -> void:
	_money.text = "%d lire    %d kills" % [Game.money, Game.kills]
	_inv.text = Game.summary()
	_hotbar_key = ""


# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	if bigmap_open:
		_bigmap.queue_redraw()
	if _banner_t > 0.0:
		_banner_t -= delta
		var a := clampf(_banner_t, 0.0, 1.0)
		_banner_title.modulate.a = a
		_banner_sub.modulate.a = a
	elif _banner_title.text != "":
		_banner_title.text = ""
		_banner_sub.text = ""
	if _toast_time > 0.0:
		_toast_time -= delta
		if _toast_time < 0.8:
			_toast.modulate.a = maxf(0.0, _toast_time / 0.8)
		if _toast_time <= 0.0:
			_toast.text = ""
	_hint_t -= delta
	_hint.modulate.a = clampf(_hint_t / 3.0, 0.25, 1.0)
	_hit_t = maxf(0.0, _hit_t - delta)
	_dmg = maxf(0.0, _dmg - delta * 0.9)
	var low := clampf((35.0 - Game.health) / 35.0, 0.0, 1.0) * (0.35 + 0.15 * sin(Time.get_ticks_msec() * 0.006))
	_vignette.modulate.a = clampf(maxf(_dmg, low), 0.0, 1.0)
	for c in _feed.get_children():
		var t: float = c.get_meta("t", 0.0) - delta
		c.set_meta("t", t)
		c.modulate.a = clampf(t, 0.0, 1.0)
		if t <= 0.0:
			c.queue_free()
	if player != null:
		var combat = player.get("combat")
		if combat != null:
			_ammo.text = combat.ammo_text()
			_weapon_name.text = String(Weapons.DATA[combat.current]["name"]) + ("   reloading..." if combat.reloading else "")
			var key: String = combat.current + "|" + str(combat.hotbar())
			if key != _hotbar_key:
				_hotbar_key = key
				_build_hotbar(combat)
	_bars.queue_redraw()
	_cross.queue_redraw()
	_mini.queue_redraw()
	_compass.queue_redraw()


func _build_hotbar(combat) -> void:
	for c in _hotbar.get_children():
		c.queue_free()
	var shown: Array = []
	var hb: Array = combat.hotbar()
	for sl in range(1, 6):
		var pick := ""
		for wid in hb:
			if int(Weapons.DATA[wid]["slot"]) == sl and (pick == "" or wid == combat.current):
				pick = wid
		if pick == "":
			for wid in Weapons.DATA:
				if int(Weapons.DATA[wid]["slot"]) == sl:
					pick = wid
					break
		shown.append(pick)
	for id in shown:
		var owned := Game.count(id) > 0
		var slot := PanelContainer.new()
		slot.custom_minimum_size = Vector2(92, 70)
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0.05, 0.05, 0.05, 0.55 if owned else 0.25)
		st.set_corner_radius_all(6)
		st.set_border_width_all(3 if id == combat.current else 1)
		st.border_color = GOLD if id == combat.current else Color(1, 1, 1, 0.25)
		slot.add_theme_stylebox_override("panel", st)
		var vb := VBoxContainer.new()
		vb.alignment = BoxContainer.ALIGNMENT_CENTER
		slot.add_child(vb)
		var k := Label.new()
		k.text = str(int(Weapons.DATA[id]["slot"]))
		k.add_theme_font_size_override("font_size", 12)
		k.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
		vb.add_child(k)
		var n := Label.new()
		n.text = String(Weapons.DATA[id]["name"]).split(" ")[0] if owned else "-"
		n.add_theme_font_size_override("font_size", 15)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.add_theme_color_override("font_color", Color(1, 1, 1, 0.95 if owned else 0.3))
		vb.add_child(n)
		if id == "molotov" and owned:
			n.text += " x%d" % Game.count(id)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hotbar.add_child(slot)


func _bar(c: Control, y: float, w: float, h: float, frac: float, col: Color, label: String) -> void:
	c.draw_rect(Rect2(0, y, w, h), Color(0, 0, 0, 0.55))
	c.draw_rect(Rect2(2, y + 2, (w - 4) * clampf(frac, 0.0, 1.0), h - 4), col)
	c.draw_rect(Rect2(0, y, w, h), Color(1, 1, 1, 0.25), false, 1.0)
	if label != "":
		var font := ThemeDB.fallback_font
		c.draw_string(font, Vector2(8, y + h - 6), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.95))


func _draw_bars() -> void:
	var stamina: float = player.get("stamina") if player else 100.0
	_bar(_bars, 18, 330, 24, Game.armor / 100.0, Color(0.25, 0.55, 0.95), "%d" % int(Game.armor) if Game.armor > 0 else "")
	_bar(_bars, 46, 330, 30, Game.health / 100.0, Color(0.3, 0.85, 0.35) if Game.health > 35.0 else Color(0.9, 0.3, 0.25), "%d" % int(ceil(Game.health)))
	_bar(_bars, 80, 330, 9, stamina / 100.0, Color(0.95, 0.8, 0.3), "")


func _draw_cross() -> void:
	if player == null or panel_open or bool(player.get("dead")):
		return
	var c := _cross.size * 0.5
	var combat = player.get("combat")
	var spread: float = combat.spread_now if combat else 1.0
	var col := Color(1, 1, 1, 0.9)
	var d: Dictionary = Weapons.DATA[combat.current] if combat else {}
	if d.get("melee", false) or d.get("throw", false):
		_cross.draw_circle(c, 3.0, col)
	else:
		var gap := 4.0 + spread * 9.0
		var ln := 9.0
		for v in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			_cross.draw_line(c + v * gap, c + v * (gap + ln), Color(0, 0, 0, 0.6), 4.0)
			_cross.draw_line(c + v * gap, c + v * (gap + ln), col, 2.0)
		_cross.draw_circle(c, 1.5, col)
	if _hit_t > 0.0:
		var hc := Color(1, 0.2, 0.15) if _hit_kill else Color(1, 1, 1)
		var s := 7.0 + (1.0 - _hit_t / 0.2) * 4.0
		for v in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			_cross.draw_line(c + v * 4.0, c + v * s, hc, 2.5)


func _draw_compass() -> void:
	if player == null:
		return
	var w := _compass.size.x
	_compass.draw_rect(Rect2(0, 0, w, 26), Color(0, 0, 0, 0.35))
	var yaw := fposmod(-player.rotation.y, TAU)   # 0 = facing north (-Z)
	var font := ThemeDB.fallback_font
	var marks := {0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"}
	for deg in range(0, 360, 15):
		var a := deg_to_rad(float(deg))
		var diff := wrapf(a - yaw, -PI, PI)
		if absf(diff) > deg_to_rad(60.0):
			continue
		var x := w * 0.5 + diff / deg_to_rad(60.0) * (w * 0.5)
		if marks.has(deg):
			var txt: String = marks[deg]
			_compass.draw_string(font, Vector2(x - 6 * txt.length(), 19), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, GOLD if txt == "N" else Color(1, 1, 1, 0.9))
		else:
			_compass.draw_line(Vector2(x, 4), Vector2(x, 10), Color(1, 1, 1, 0.5), 1.0)
	_compass.draw_line(Vector2(w * 0.5, 22), Vector2(w * 0.5, 30), GOLD, 2.0)
	if objective_pos != Vector3.INF:
		var to := Vector2(objective_pos.x - player.global_position.x, objective_pos.z - player.global_position.z)
		var bearing := fposmod(atan2(to.x, -to.y), TAU)
		var od := wrapf(bearing - yaw, -PI, PI)
		var ox := w * 0.5 + clampf(od / deg_to_rad(60.0), -1.0, 1.0) * (w * 0.5 - 8.0)
		_compass.draw_colored_polygon(PackedVector2Array([Vector2(ox, 3), Vector2(ox - 7, 17), Vector2(ox + 7, 17)]), Color(1.0, 0.85, 0.25))
		_compass.draw_string(ThemeDB.fallback_font, Vector2(ox - 18, 38), "%dm" % int(to.length()), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.85, 0.25))


func _draw_minimap() -> void:
	if player == null:
		return
	var sz := _mini.size
	var c := sz * 0.5
	var scale := sz.x / 110.0   # 110 m across
	var pp := player.global_position
	_mini.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.22, 0.18, 0.14, 0.85))
	var city: Node = player.get_parent().get_node_or_null("Florence")
	if city != null:
		var tex: Texture2D = city.call("plan_texture")
		if tex != null:
			# the whole plan as a picture: 4 px per 4 m cell, so one pixel is one metre
			var lay: CityLayout = city.get("L")
			var origin := Vector2(CityLayout.X0, CityLayout.Z0)
			var tl2 := c + (origin - Vector2(pp.x, pp.z)) * scale
			_mini.draw_texture_rect(tex, Rect2(tl2, Vector2(CityLayout.NX, CityLayout.NZ) * CityLayout.CELL * scale), false)
		# the cathedral and the palazzo as landmarks
		for lm in [Rect2(-41, -11.5, 82, 23), Rect2(6, -15, 24, 30), Rect2(0, 96, 24, 24), Rect2(-38.4, 17.6, 8.7, 8.7)]:
			var r2: Rect2 = lm
			_mini.draw_rect(Rect2(c + (r2.position - Vector2(pp.x, pp.z)) * scale, r2.size * scale), Color(0.85, 0.82, 0.76))
	# soldiers within earshot
	for s in player.get_tree().get_nodes_in_group("soldier_dot"):
		var sp: Vector3 = s.global_position
		var rel := Vector2(sp.x - pp.x, sp.z - pp.z)
		if rel.length() < 45.0:
			_mini.draw_circle(c + rel * scale, 3.5, Color(0.95, 0.2, 0.15))
	if objective_pos != Vector3.INF:
		var rel2 := Vector2(objective_pos.x - pp.x, objective_pos.z - pp.z) * scale
		var edge := sz.x * 0.5 - 9.0
		if rel2.length() > edge:
			rel2 = rel2.normalized() * edge
		var mp := c + rel2
		_mini.draw_colored_polygon(PackedVector2Array([mp + Vector2(0, -8), mp + Vector2(7, 0), mp + Vector2(0, 8), mp + Vector2(-7, 0)]), Color(1.0, 0.85, 0.25))
		_mini.draw_polyline(PackedVector2Array([mp + Vector2(0, -8), mp + Vector2(7, 0), mp + Vector2(0, 8), mp + Vector2(-7, 0), mp + Vector2(0, -8)]), Color(0, 0, 0, 0.8), 1.5)
	# you
	var fwd := Vector2(-sin(player.rotation.y), -cos(player.rotation.y))
	var right := Vector2(-fwd.y, fwd.x)
	var pts := PackedVector2Array([c + fwd * 9, c - fwd * 6 + right * 6, c - fwd * 6 - right * 6])
	_mini.draw_colored_polygon(pts, GOLD)
	_mini.draw_rect(Rect2(Vector2.ZERO, sz), Color(1, 1, 1, 0.4), false, 2.0)
	_mini.draw_string(ThemeDB.fallback_font, Vector2(sz.x * 0.5 - 5, 14), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, GOLD)


# ------------------------------------------------------------------ events

func hitmarker(kill: bool) -> void:
	_hit_t = 0.2
	_hit_kill = kill
	FX.sound(player, player.global_position, "hit", -10.0 if not kill else -4.0)


func damage(_dir: Vector3, _p: Node3D) -> void:
	_dmg = minf(0.7, _dmg + 0.3)


func killfeed(killer: String, victim: String, headshot: bool) -> void:
	var l := Label.new()
	l.text = "%s  %s  %s" % [killer, "[headshot]" if headshot else "-", victim]
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color(1, 0.85, 0.6) if headshot else Color(1, 1, 1))
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.set_meta("t", 5.0)
	_feed.add_child(l)
	if _feed.get_child_count() > 5:
		_feed.get_child(0).queue_free()


func show_death(on: bool) -> void:
	_death.visible = on


func set_prompt(text: String) -> void:
	_prompt.text = text


func set_objective(text: String, pos: Vector3) -> void:
	_objective.text = ("OBJECTIVE:  " + text) if text != "" else ""
	objective_pos = pos
	objective_text = text


func toggle_map() -> void:
	bigmap_open = not bigmap_open
	_bigmap.visible = bigmap_open
	if bigmap_open:
		_bigmap.get_parent().move_child(_bigmap, -1)
		_collect_shop_dots()
		_bigmap.queue_redraw()


func _collect_shop_dots() -> void:
	if not _shop_dots.is_empty() or player == null:
		return
	var city: Node = player.get_parent().get_node_or_null("Florence")
	if city == null:
		return
	for b in city.get("buildings"):
		for e in b.get("extras", []):
			if String(e["type"]) == "shop":
				var p: Vector3 = (b["pos"] as Vector3) + (e["counter"] as Vector3)
				_shop_dots.append({"pos": Vector2(p.x, p.z), "kind": String(e["kind"])})
	if city.get("club_label_pos") != null and (city.get("club_label_pos") as Vector3) != Vector3.INF:
		var cp: Vector3 = city.get("club_label_pos")
		extra_places = [["Il Gatto Nero", Vector2(cp.x, cp.z)]]


func _draw_bigmap() -> void:
	if player == null:
		return
	var sz := _bigmap.size
	var font := ThemeDB.fallback_font
	_bigmap.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.03, 0.03, 0.04, 0.985))
	var world := Vector2(CityLayout.NX, CityLayout.NZ) * CityLayout.CELL
	var sc := minf((sz.y - 110.0) / world.y, (sz.x - 360.0) / world.x)
	var origin := Vector2((sz.x - 300.0 - world.x * sc) * 0.5, 70.0)
	var city: Node = player.get_parent().get_node_or_null("Florence")
	if city != null:
		var tex: Texture2D = city.call("plan_texture")
		if tex != null:
			_bigmap.draw_texture_rect(tex, Rect2(origin, world * sc), false)
	_bigmap.draw_rect(Rect2(origin, world * sc), Color(1, 1, 1, 0.35), false, 2.0)
	var to_s := func(x: float, z: float) -> Vector2:
		return origin + (Vector2(x, z) - Vector2(CityLayout.X0, CityLayout.Z0)) * sc
	# shops
	for d in _shop_dots:
		var sp: Vector2 = to_s.call((d["pos"] as Vector2).x, (d["pos"] as Vector2).y)
		_bigmap.draw_circle(sp, 3.2, SHOP_COLORS.get(String(d["kind"]), Color.WHITE))
	# named places
	for pl in MAP_PLACES:
		var pp: Vector2 = to_s.call(float(pl[1]), float(pl[2]))
		_bigmap.draw_circle(pp, 3.0, Color(0.95, 0.9, 0.8))
		_bigmap.draw_string(font, pp + Vector2(6, 4), String(pl[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.95, 0.92, 0.85))
	for pl in extra_places:
		var pp2: Vector2 = to_s.call((pl[1] as Vector2).x, (pl[1] as Vector2).y)
		_bigmap.draw_circle(pp2, 4.0, Color(0.9, 0.3, 0.9))
		_bigmap.draw_string(font, pp2 + Vector2(7, 4), String(pl[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.95, 0.55, 0.95))
	# enemies you can hear
	for s in player.get_tree().get_nodes_in_group("soldier_dot"):
		var sp3: Vector3 = s.global_position
		if Vector2(sp3.x - player.global_position.x, sp3.z - player.global_position.z).length() < 60.0:
			_bigmap.draw_circle(to_s.call(sp3.x, sp3.z), 3.0, Color(0.95, 0.2, 0.15))
	# objective
	if objective_pos != Vector3.INF:
		var op: Vector2 = to_s.call(objective_pos.x, objective_pos.z)
		_bigmap.draw_colored_polygon(PackedVector2Array([op + Vector2(0, -11), op + Vector2(9, 0), op + Vector2(0, 11), op + Vector2(-9, 0)]), Color(1.0, 0.85, 0.25))
		_bigmap.draw_polyline(PackedVector2Array([op + Vector2(0, -11), op + Vector2(9, 0), op + Vector2(0, 11), op + Vector2(-9, 0), op + Vector2(0, -11)]), Color(0, 0, 0, 0.9), 2.0)
	# you
	var pw: Vector2 = to_s.call(player.global_position.x, player.global_position.z)
	var fwd := Vector2(-sin(player.rotation.y), -cos(player.rotation.y))
	var right := Vector2(-fwd.y, fwd.x)
	_bigmap.draw_colored_polygon(PackedVector2Array([pw + fwd * 11, pw - fwd * 7 + right * 7, pw - fwd * 7 - right * 7]), GOLD)
	_bigmap.draw_string(font, pw + Vector2(10, -8), "You", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, GOLD)
	# side panel
	var px := sz.x - 290.0
	_bigmap.draw_string(font, Vector2(px, 90), "FLORENCE, 1944", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, GOLD)
	var y := 128.0
	if mission_title != "":
		_bigmap.draw_string(font, Vector2(px, y), mission_title, HORIZONTAL_ALIGNMENT_LEFT, 270, 16, Color(1, 1, 1))
		y += 28.0
	if objective_text != "":
		_bigmap.draw_multiline_string(font, Vector2(px, y), "Objective: " + objective_text, HORIZONTAL_ALIGNMENT_LEFT, 270, 15, 4, Color(1.0, 0.85, 0.25))
		y += 90.0
	_bigmap.draw_string(font, Vector2(px, y), "Shops", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.8))
	y += 22.0
	for k in SHOP_COLORS:
		_bigmap.draw_circle(Vector2(px + 6, y - 5), 4.0, SHOP_COLORS[k])
		_bigmap.draw_string(font, Vector2(px + 18, y), String(k).capitalize(), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.85))
		y += 20.0
	_bigmap.draw_string(font, Vector2(px, sz.y - 30), "M or Esc: close map", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.6))


func banner(title: String, sub: String = "", secs: float = 5.0) -> void:
	_banner_title.text = title
	_banner_sub.text = sub
	_banner_t = secs


func toast(text: String, secs: float = 3.2) -> void:
	_toast.text = text
	_toast.modulate.a = 1.0
	_toast_time = secs


func _input(event: InputEvent) -> void:
	if bigmap_open and event is InputEventKey and event.pressed and not event.echo \
			and (event.keycode == KEY_ESCAPE or event.keycode == KEY_M):
		toggle_map()
		get_viewport().set_input_as_handled()
		return
	if panel_open and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_E:
			close_panel()
			get_viewport().set_input_as_handled()


func show_text(title: String, body: String) -> void:
	_open(title)
	_body.text = body
	_clear_buttons()


var _shop_buys := false


func show_shop(title: String, greeting: String, item_ids: Array, buys: bool = false) -> void:
	_open(title)
	_shop_buys = buys
	_shop_items = item_ids
	_greeting = greeting
	_rebuild_shop()


func _rebuild_shop() -> void:
	_body.text = "[i]%s[/i]\n\nYou have [b]%d lire[/b]." % [_greeting, Game.money]
	_clear_buttons()
	for id in _shop_items:
		var item: Dictionary = Game.ITEMS[id]
		var owned := Game.count(String(id))
		var b := Button.new()
		b.text = "%s   -   %d lire%s   (%s)" % [item["name"], item["price"], ("   [own %d]" % owned) if owned > 0 else "", item["desc"]]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func() -> void:
			toast(Game.buy(String(id)))
			_rebuild_shop())
		_buttons.add_child(b)
	if _shop_buys:
		for wid in Weapons.DATA:
			var sp := Game.sell_price(String(wid))
			if sp > 0 and Game.count(String(wid)) > 0:
				var sb := Button.new()
				sb.text = "SELL %s   +%d lire" % [Game.item_name(String(wid)), sp]
				sb.alignment = HORIZONTAL_ALIGNMENT_LEFT
				sb.pressed.connect(func() -> void:
					toast(Game.sell(String(wid)))
					_rebuild_shop())
				_buttons.add_child(sb)


func _clear_buttons() -> void:
	for c in _buttons.get_children():
		c.queue_free()


func _open(title: String) -> void:
	panel_open = true
	_panel.visible = true
	_title.text = title
	set_prompt("")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_panel() -> void:
	panel_open = false
	_panel.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
