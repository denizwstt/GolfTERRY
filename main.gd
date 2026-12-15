extends Node3D

enum GameState { MENU, LOBBY, PLAYING }

const PORT := 9999
const MAX_PLAYERS := 8
const MAX_DRAG := 230.0
const AIM_DOTS := 12
const ZOOM_PRESETS := [1.0, 1.35, 2.1]
const ZOOM_NAMES := ["YAKIN", "ORTA", "GENİŞ"]
const BALL_SCENE := preload("res://ball.tscn")
const MAPS_SCRIPT := preload("res://Maps.gd")

@onready var balls: Node3D = $Balls
@onready var spawner: MultiplayerSpawner = $MultiplayerSpawner

var state: GameState = GameState.MENU
var is_dedicated := false
var map_node
var env: Environment
var cam: Camera3D
var overlay: Control

var menu: Control
var ip_edit: LineEdit
var menu_skin_select: OptionButton
var host_btn: Button
var status: Label

var lobby: Control
var lobby_ip_label: Label
var lobby_map_select: OptionButton
var lobby_skin_select: OptionButton
var lobby_players_label: Label
var ready_btn: Button

var hud_top: PanelContainer
var hud_score: PanelContainer
var hud_power: PanelContainer
var power_bar: ProgressBar
var power_label: Label
var top_label: Label
var timer_label: Label
var zoom_btn: Button
var info: Label
var score_label: Label
var banner: Label

var _aim_root: Node3D
var _aim_ring: MeshInstance3D
var _aim_ring_mat: StandardMaterial3D
var _aim_dots: Array[MeshInstance3D] = []

var cam_zoom := ZOOM_PRESETS[1]
var _zoom_idx := 1
var cam_shake := 0.0
var cam_focus := Vector3.ZERO
var cam_ready := false
var _preview_t := 0.0
var buttons: Array[Button] = []

var lobby_players := {}
var scores := {}
var hole_finished: Array[int] = []
var round_timer := -1.0
var _last_timer_sec := -1
var my_shots := 0
var current_map := 0
var _next_skin_idx := 0

var _touches := {}
var aim_finger := -1
var _pinching := false
var aim_start := Vector2.ZERO
var aim_cur := Vector2.ZERO


func _ready() -> void:
	_build_world()
	_build_aim_3d()
	_build_ui()

	spawner.spawn_path = NodePath("../Balls")
	spawner.spawn_function = _spawn_ball

	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_lost)

	if "--server" in OS.get_cmdline_args() or DisplayServer.get_name() == "headless":
		is_dedicated = true
		_start_dedicated_server()
	else:
		if OS.has_feature("mobile") and not OS.has_feature("web"):
			DisplayServer.screen_set_orientation(DisplayServer.SCREEN_PORTRAIT)
		if OS.has_feature("web"):
			host_btn.visible = false
			var srv = JavaScriptBridge.eval("new URLSearchParams(window.location.search).get('server') || ''")
			if srv is String and not srv.is_empty():
				ip_edit.text = srv


func _build_world() -> void:
	env = Environment.new()
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 32, 0)
	sun.light_color = Color(1.0, 0.97, 0.90)
	sun.light_energy = 0.80
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.45
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 140.0
	add_child(sun)

	cam = Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, 14, 10)
	cam.look_at(Vector3(0, 0, -25), Vector3.UP)
	cam.make_current()

	map_node = MAPS_SCRIPT.new()
	map_node.name = "Map"
	add_child(map_node)
	map_node.load_map(current_map, env)


func _build_aim_3d() -> void:
	_aim_root = Node3D.new()
	add_child(_aim_root)

	_aim_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.64
	tm.outer_radius = 0.78
	_aim_ring.mesh = tm
	_aim_ring_mat = StandardMaterial3D.new()
	_aim_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_aim_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_aim_ring.material_override = _aim_ring_mat
	_aim_ring.visible = false
	_aim_root.add_child(_aim_ring)

	for i in AIM_DOTS:
		var dot := MeshInstance3D.new()
		var is_tip := (i == AIM_DOTS - 1)
		var sm := SphereMesh.new()
		sm.radius = 0.24 if is_tip else lerpf(0.18, 0.12, float(i) / float(AIM_DOTS))
		sm.height = sm.radius * 2.0
		dot.mesh = sm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dot.material_override = mat
		dot.visible = false
		_aim_root.add_child(dot)
		_aim_dots.append(dot)


func _make_card_style(alpha := 0.80) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.12, 0.18, alpha)
	sb.corner_radius_top_left = 16
	sb.corner_radius_top_right = 16
	sb.corner_radius_bottom_left = 16
	sb.corner_radius_bottom_right = 16
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	return sb


func _fill_skin_options(opt: OptionButton) -> void:
	opt.add_item("Top: Otomatik (Karışık)")
	opt.set_item_metadata(0, "")
	for sid in SkinDB.get_all_ids():
		var sk : BallSkin = SkinDB.get_skin(sid)
		opt.add_item("Top: " + sk.display_name)
		opt.set_item_metadata(opt.item_count - 1, sid)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	overlay = Control.new()
	layer.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(_draw_overlay)

	hud_top = PanelContainer.new()
	hud_top.add_theme_stylebox_override("panel", _make_card_style())
	hud_top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	hud_top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hud_top.offset_top = 14
	hud_top.visible = false
	layer.add_child(hud_top)

	var top_vbox := VBoxContainer.new()
	top_vbox.add_theme_constant_override("separation", 2)
	hud_top.add_child(top_vbox)

	top_label = Label.new()
	top_label.add_theme_font_size_override("font_size", 24)
	top_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top_vbox.add_child(top_label)

	timer_label = Label.new()
	timer_label.add_theme_font_size_override("font_size", 20)
	timer_label.modulate = Color(1.0, 0.86, 0.25)
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_label.visible = false
	top_vbox.add_child(timer_label)

	info = Label.new()
	info.position = Vector2(16, 88)
	info.add_theme_font_size_override("font_size", 18)
	layer.add_child(info)

	hud_score = PanelContainer.new()
	hud_score.add_theme_stylebox_override("panel", _make_card_style())
	hud_score.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	hud_score.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	hud_score.offset_right = -16
	hud_score.offset_top = 88
	hud_score.visible = false
	layer.add_child(hud_score)

	score_label = Label.new()
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	score_label.add_theme_font_size_override("font_size", 22)
	hud_score.add_child(score_label)

	hud_power = PanelContainer.new()
	hud_power.add_theme_stylebox_override("panel", _make_card_style())
	hud_power.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hud_power.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hud_power.offset_bottom = -18
	hud_power.visible = false
	layer.add_child(hud_power)

	var pbox := VBoxContainer.new()
	pbox.add_theme_constant_override("separation", 6)
	hud_power.add_child(pbox)

	power_label = Label.new()
	power_label.text = "GÜÇ: %0"
	power_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	power_label.add_theme_font_size_override("font_size", 20)
	pbox.add_child(power_label)

	power_bar = ProgressBar.new()
	power_bar.custom_minimum_size = Vector2(320, 22)
	power_bar.show_percentage = false
	power_bar.max_value = 100.0
	pbox.add_child(power_bar)

	zoom_btn = Button.new()
	zoom_btn.text = "KAMERA: " + ZOOM_NAMES[_zoom_idx]
	zoom_btn.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	zoom_btn.offset_left = 16
	zoom_btn.offset_top = -134
	zoom_btn.offset_right = 216
	zoom_btn.offset_bottom = -82
	zoom_btn.add_theme_font_size_override("font_size", 18)
	zoom_btn.visible = false
	zoom_btn.pressed.connect(_on_zoom_pressed)
	layer.add_child(zoom_btn)

	banner = Label.new()
	banner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner.add_theme_font_size_override("font_size", 56)
	banner.modulate.a = 0.0
	layer.add_child(banner)

	# 1. ANA MENÜ
	menu = CenterContainer.new()
	layer.add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var menu_panel := PanelContainer.new()
	menu_panel.add_theme_stylebox_override("panel", _make_card_style())
	menu.add_child(menu_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	menu_panel.add_child(box)

	var title := Label.new()
	title.text = "KAOS GOLF"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 46)
	box.add_child(title)

	ip_edit = LineEdit.new()
	ip_edit.text = "127.0.0.1"
	ip_edit.placeholder_text = "Sunucu adresi (wss://...)"
	ip_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	ip_edit.custom_minimum_size = Vector2(480, 76)
	ip_edit.add_theme_font_size_override("font_size", 24)
	box.add_child(ip_edit)

	menu_skin_select = OptionButton.new()
	menu_skin_select.custom_minimum_size = Vector2(480, 72)
	menu_skin_select.alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu_skin_select.add_theme_font_size_override("font_size", 24)
	_fill_skin_options(menu_skin_select)
	box.add_child(menu_skin_select)

	host_btn = _make_button("SUNUCU KUR (HOST)")
	host_btn.pressed.connect(_on_host_pressed)
	box.add_child(host_btn)

	var join_btn := _make_button("KATIL (JOIN)")
	join_btn.pressed.connect(_on_join_pressed)
	box.add_child(join_btn)

	status = Label.new()
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_font_size_override("font_size", 20)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(480, 0)
	box.add_child(status)

	# 2. LOBİ EKRANI
	lobby = MarginContainer.new()
	lobby.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	lobby.grow_vertical = Control.GROW_DIRECTION_BEGIN
	lobby.offset_left = 24
	lobby.offset_right = -24
	lobby.offset_bottom = -28
	lobby.visible = false
	layer.add_child(lobby)

	var lobby_panel := PanelContainer.new()
	lobby_panel.add_theme_stylebox_override("panel", _make_card_style(0.84))
	lobby.add_child(lobby_panel)

	var lbox := VBoxContainer.new()
	lbox.add_theme_constant_override("separation", 14)
	lobby_panel.add_child(lbox)

	var ltitle := Label.new()
	ltitle.text = "OYUN LOBİSİ"
	ltitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ltitle.add_theme_font_size_override("font_size", 34)
	lbox.add_child(ltitle)

	lobby_ip_label = Label.new()
	lobby_ip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lobby_ip_label.add_theme_font_size_override("font_size", 20)
	lobby_ip_label.modulate = Color(0.7, 0.92, 1.0)
	lbox.add_child(lobby_ip_label)

	lobby_map_select = OptionButton.new()
	lobby_map_select.custom_minimum_size = Vector2(460, 68)
	lobby_map_select.alignment = HORIZONTAL_ALIGNMENT_CENTER
	lobby_map_select.add_theme_font_size_override("font_size", 24)
	for mname in MAPS_SCRIPT.MAP_NAMES:
		lobby_map_select.add_item("Harita: " + mname)
	lobby_map_select.item_selected.connect(_on_lobby_map_selected)
	lbox.add_child(lobby_map_select)

	lobby_skin_select = OptionButton.new()
	lobby_skin_select.custom_minimum_size = Vector2(460, 64)
	lobby_skin_select.alignment = HORIZONTAL_ALIGNMENT_CENTER
	lobby_skin_select.add_theme_font_size_override("font_size", 22)
	_fill_skin_options(lobby_skin_select)
	lobby_skin_select.item_selected.connect(_on_lobby_skin_selected)
	lbox.add_child(lobby_skin_select)

	lobby_players_label = Label.new()
	lobby_players_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lobby_players_label.add_theme_font_size_override("font_size", 24)
	lbox.add_child(lobby_players_label)

	ready_btn = Button.new()
	ready_btn.text = "HAZIR OL!"
	ready_btn.custom_minimum_size = Vector2(460, 84)
	ready_btn.add_theme_font_size_override("font_size", 28)
	ready_btn.pressed.connect(_on_ready_pressed)
	lbox.add_child(ready_btn)


func _update_top_hud() -> void:
	top_label.text = "%s  |  VURUŞ: %d" % [map_node.map_title, my_shots]


func _selected_skin_from(opt: OptionButton) -> String:
	return str(opt.get_item_metadata(opt.selected))


func _on_zoom_pressed() -> void:
	_zoom_idx = (_zoom_idx + 1) % ZOOM_PRESETS.size()
	zoom_btn.text = "KAMERA: " + ZOOM_NAMES[_zoom_idx]
	var tw := create_tween()
	tw.tween_property(self, "cam_zoom", ZOOM_PRESETS[_zoom_idx], 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _make_button(txt: String) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(480, 84)
	b.add_theme_font_size_override("font_size", 28)
	buttons.append(b)
	return b


func _set_buttons_disabled(v: bool) -> void:
	for b in buttons:
		b.disabled = v


func _get_local_ip() -> String:
	for ip in IP.get_local_addresses():
		if ip.begins_with("192.168.") or ip.begins_with("10.") or ip.begins_with("172."):
			return ip
	return "127.0.0.1"


func _normalize_ws_url(raw: String) -> String:
	var s := raw.strip_edges()
	if s.is_empty():
		return "ws://127.0.0.1:%d" % PORT
	if s.begins_with("ws://") or s.begins_with("wss://"):
		return s
	if s.begins_with("https://"):
		return "wss://" + s.substr(8)
	if s.begins_with("http://"):
		return "ws://" + s.substr(7)
	var is_ip := (s == "localhost" or s.replace(".", "").is_valid_int())
	if is_ip and not ":" in s:
		return "ws://%s:%d" % [s, PORT]
	if not is_ip and "." in s and not ":" in s:
		return "wss://" + s
	return "ws://" + s


func _my_ball() -> Node:
	return balls.get_node_or_null(str(multiplayer.get_unique_id()))


func _process(delta: float) -> void:
	if is_dedicated:
		return
	if state != GameState.PLAYING:
		_preview_t += delta * 0.25
		var mid: Vector3 = (map_node.spawn_pos + map_node.hole_pos) * 0.5
		var target_pos := mid + Vector3(sin(_preview_t) * 26.0, 26.0, cos(_preview_t) * 45.0)
		cam.global_position = cam.global_position.lerp(target_pos, 3.0 * delta)
		cam.look_at(mid + Vector3(0, -2.0, 0), Vector3.UP)
		return

	var b = _my_ball()
	if b == null:
		return
	if not cam_ready:
		cam_focus = b.global_position
		cam_ready = true

	# ESKİ SABİT KAMERA (Yataydaki aynı rahat açı, döndürme yok)
	cam_focus = cam_focus.lerp(b.global_position, 8.0 * delta)
	cam.global_position = cam_focus + Vector3(0, 11, 8) * cam_zoom
	cam.look_at(cam_focus, Vector3.UP)

	if cam_shake > 0.005:
		cam.h_offset = randf_range(-cam_shake, cam_shake)
		cam.v_offset = randf_range(-cam_shake, cam_shake)
		cam_shake = lerpf(cam_shake, 0.0, 10.0 * delta)
	else:
		cam.h_offset = 0.0
		cam.v_offset = 0.0

	_update_aim_3d(b)
	overlay.queue_redraw()


func _update_aim_3d(b: Node) -> void:
	var can_hit: bool = (b.speed_sync < 1.2 and not b.is_sinking)
	_aim_ring.visible = not b.is_sinking
	if _aim_ring.visible:
		_aim_ring.global_position = b.global_position + Vector3(0, -0.35, 0)
		_aim_ring_mat.albedo_color = Color(0.25, 0.95, 0.4, 0.85) if can_hit else Color(1.0, 0.3, 0.25, 0.45)

	if aim_finger == -1 or _pinching or not can_hit:
		hud_power.visible = false
		for d in _aim_dots:
			d.visible = false
		return

	var s := aim_start - aim_cur
	hud_power.visible = true
	if s.length() < 20.0:
		power_bar.value = 0
		power_label.text = "İPTAL (Bırakınca vurmaz)"
		for d in _aim_dots:
			d.visible = false
		return

	var frac := clampf(s.length() / MAX_DRAG, 0.0, 1.0)
	power_bar.value = int(frac * 100.0)
	power_label.text = "GÜÇ: %%%d" % int(frac * 100.0)

	var dir3 := Vector3(s.x, 0.0, s.y)
	if dir3.length_squared() < 0.001:
		for d in _aim_dots:
			d.visible = false
		return

	var cur_dir := dir3.normalized()
	var cur_pos: Vector3 = b.global_position
	var rem_len := 16.0 * frac
	var pts: Array[Vector3] = [cur_pos]
	var space := get_world_3d().direct_space_state

	for _step in 3:
		if rem_len <= 0.1:
			break
		var q := PhysicsRayQueryParameters3D.create(cur_pos, cur_pos + cur_dir * rem_len)
		q.exclude = [b.get_rid()]
		var hit := space.intersect_ray(q)
		if not hit:
			pts.append(cur_pos + cur_dir * rem_len)
			break
		pts.append(hit.position)
		rem_len -= cur_pos.distance_to(hit.position)
		if hit.normal.y > 0.45:
			var along: Vector3 = cur_dir - hit.normal * cur_dir.dot(hit.normal)
			if along.length_squared() < 0.001:
				break
			cur_dir = along.normalized()
			cur_pos = hit.position + hit.normal * 0.25
		else:
			if rem_len > 0.4:
				var refl: Vector3 = cur_dir.bounce(hit.normal)
				refl.y = 0.0
				if refl.length_squared() > 0.001:
					pts.append(hit.position + refl.normalized() * minf(rem_len, 6.5))
			break

	var total_len := 0.0
	for j in pts.size() - 1:
		total_len += pts[j].distance_to(pts[j + 1])

	var base_col := Color.from_hsv(0.33 * (1.0 - frac), 0.95, 1.0)
	for i in AIM_DOTS:
		var target_d := total_len * (float(i + 1) / float(AIM_DOTS))
		var pos := pts[pts.size() - 1]
		var acc := 0.0
		for j in pts.size() - 1:
			var seg_len := pts[j].distance_to(pts[j + 1])
			if acc + seg_len >= target_d and seg_len > 0.001:
				pos = pts[j].lerp(pts[j + 1], (target_d - acc) / seg_len)
				break
			acc += seg_len
		var dot := _aim_dots[i]
		dot.visible = total_len > 0.3
		dot.global_position = pos + Vector3(0, -0.2, 0)
		var mat: StandardMaterial3D = dot.material_override
		mat.albedo_color = Color.WHITE if i == AIM_DOTS - 1 else base_col


func _unhandled_input(event: InputEvent) -> void:
	if is_dedicated or state != GameState.PLAYING:
		return
	var b = _my_ball()
	if b == null:
		return

	# 1. DOKUNMATİK: Herhangi bir yerden çek-bırak vur, 2 parmak ile zoom!
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
			if _touches.size() == 1 and not _pinching:
				aim_finger = event.index
				aim_start = event.position
				aim_cur = event.position
			elif _touches.size() >= 2:
				_pinching = true
				aim_finger = -1
		else:
			_touches.erase(event.index)
			if not _pinching and event.index == aim_finger:
				aim_finger = -1
				_fire(b)
			elif _touches.is_empty():
				_pinching = false
				aim_finger = -1

	elif event is InputEventScreenDrag:
		if not _touches.has(event.index):
			return
		var prev_touches := _touches.duplicate()
		_touches[event.index] = event.position

		if _pinching and _touches.size() >= 2:
			var keys := _touches.keys()
			var k0: int = keys[0]
			var k1: int = keys[1]
			var prev_d: float = prev_touches[k0].distance_to(prev_touches[k1])
			var cur_d: float = _touches[k0].distance_to(_touches[k1])
			if prev_d > 10.0 and cur_d > 10.0:
				cam_zoom = clampf(cam_zoom * (prev_d / cur_d), 0.85, 2.8)
		elif not _pinching and event.index == aim_finger:
			aim_cur = event.position

	# 2. FARE: Sol tık çek-bırak vur, tekerlek ile zoom!
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			cam_zoom = clampf(cam_zoom - 0.14, 0.85, 2.8)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			cam_zoom = clampf(cam_zoom + 0.14, 0.85, 2.8)
		elif event.button_index == MOUSE_BUTTON_LEFT and _touches.is_empty():
			if event.pressed:
				aim_finger = -99
				aim_start = event.position
				aim_cur = event.position
			elif aim_finger == -99:
				aim_finger = -1
				_fire(b)

	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		if aim_finger == -99:
			aim_cur = event.position


func _fire(b) -> void:
	if b.speed_sync >= 1.2 or b.is_sinking:
		return
	var s := aim_start - aim_cur
	if s.length() < 20.0:
		return
	var power := clampf(s.length() / MAX_DRAG, 0.0, 1.0)
	var dir := Vector3(s.x, 0.0, s.y)
	if multiplayer.is_server():
		b.shoot(dir, power)
	else:
		b.rpc_id(1, "request_shoot", dir, power)
	cam_shake = 0.25 * power


func _draw_overlay() -> void:
	if is_dedicated or state != GameState.PLAYING:
		return
	var b = _my_ball()
	if b == null:
		return

	var vp := overlay.get_viewport_rect().size
	var pin_world: Vector3 = map_node.hole_pos + Vector3(0, 3.8, 0)
	var dist_m := int(b.global_position.distance_to(map_node.hole_pos))
	var pin_pos := cam.unproject_position(pin_world)
	if cam.is_position_behind(pin_world):
		pin_pos = Vector2(vp.x - pin_pos.x, vp.y - 120.0)
	pin_pos.x = clampf(pin_pos.x, 45.0, vp.x - 45.0)
	pin_pos.y = clampf(pin_pos.y, 130.0, vp.y - 120.0)
	overlay.draw_circle(pin_pos, 15.0, Color(0.95, 0.25, 0.22, 0.9))
	overlay.draw_arc(pin_pos, 15.0, 0.0, TAU, 24, Color.WHITE, 3.0)
	overlay.draw_string(ThemeDB.fallback_font, pin_pos + Vector2(-24, 34), "%dm" % dist_m, HORIZONTAL_ALIGNMENT_CENTER, 48, 20, Color.WHITE)


# ==============================================================================
# BAĞLANTI & LOBİ SİSTEMİ
# ==============================================================================
func _start_dedicated_server() -> void:
	var port := PORT
	if OS.has_environment("PORT"):
		port = int(OS.get_environment("PORT"))
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_server(port, "0.0.0.0")
	if err != OK:
		push_error("Dedicated server failed on port %d: %d" % [port, err])
		return
	multiplayer.multiplayer_peer = peer
	state = GameState.LOBBY
	lobby_players.clear()
	print("Kaos Golf Dedicated Server listening on port ", port)


func _get_leader_id() -> int:
	if not is_dedicated:
		return 1
	if lobby_players.is_empty():
		return 0
	var ids := lobby_players.keys()
	ids.sort()
	return int(ids[0])


func _on_host_pressed() -> void:
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_server(PORT)
	if err != OK:
		status.text = "WebSocket sunucusu kurulamadı (hata %d)" % err
		return
	multiplayer.multiplayer_peer = peer
	state = GameState.LOBBY
	lobby_players.clear()
	lobby_players[1] = {"ready": false, "skin": _selected_skin_from(menu_skin_select)}
	_open_lobby_ui(true, 1)
	_refresh_lobby_ui(1)


func _on_join_pressed() -> void:
	var url := _normalize_ws_url(ip_edit.text)
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_client(url)
	if err != OK:
		status.text = "Bağlanılamadı (hata %d)" % err
		return
	multiplayer.multiplayer_peer = peer
	status.text = "Bağlanılıyor (sunucu uyuyorsa 30-45sn sürebilir)..."
	_set_buttons_disabled(true)


func _on_connected() -> void:
	state = GameState.LOBBY
	_open_lobby_ui(false, 0)
	_set_lobby_skin.rpc_id(1, _selected_skin_from(menu_skin_select))


func _open_lobby_ui(is_host: bool, leader_id: int) -> void:
	menu.visible = false
	lobby.visible = true
	lobby_map_select.disabled = (multiplayer.get_unique_id() != leader_id)
	lobby_map_select.selected = current_map
	lobby_skin_select.selected = menu_skin_select.selected
	if is_host:
		lobby_ip_label.text = "WS Sunucu Açık | Lokal: %s:%d" % [_get_local_ip(), PORT]
	else:
		lobby_ip_label.text = "Odaya Bağlı | ID: %d" % multiplayer.get_unique_id()


func _on_failed() -> void:
	multiplayer.multiplayer_peer = null
	status.text = "Bağlantı başarısız. Tekrar dene veya adresi kontrol et."
	_set_buttons_disabled(false)


func _on_server_lost() -> void:
	multiplayer.multiplayer_peer = null
	get_tree().reload_current_scene()


func _on_peer_connected(id: int) -> void:
	if not multiplayer.is_server():
		return
	if state == GameState.LOBBY:
		if not lobby_players.has(id):
			lobby_players[id] = {"ready": false, "skin": ""}
		_sync_lobby.rpc(lobby_players, current_map, _get_leader_id())
	elif state == GameState.PLAYING:
		scores[id] = 0
		_client_join_running_game.rpc_id(id, current_map, scores)
		_add_ball(id, "")
		_sync_scores.rpc(scores)
		map_node.sync_time_to(id)


func _on_peer_disconnected(id: int) -> void:
	if not multiplayer.is_server():
		return
	if state == GameState.LOBBY:
		lobby_players.erase(id)
		_sync_lobby.rpc(lobby_players, current_map, _get_leader_id())
		if _all_ready():
			_start_match()
	elif state == GameState.PLAYING:
		var n := balls.get_node_or_null(str(id))
		if n:
			balls.remove_child(n)
			n.queue_free()
		scores.erase(id)
		hole_finished.erase(id)
		if is_dedicated and balls.get_child_count() == 0:
			state = GameState.LOBBY
			lobby_players.clear()
			scores.clear()
			hole_finished.clear()
			round_timer = -1.0
			_last_timer_sec = -1
			current_map = 0
			map_node.load_map(0, env)
			return
		_sync_scores.rpc(scores)
		if hole_finished.size() > 0 and hole_finished.size() >= balls.get_child_count():
			round_timer = minf(round_timer, 1.5)


func _on_lobby_map_selected(idx: int) -> void:
	if state != GameState.LOBBY:
		return
	if multiplayer.is_server():
		current_map = idx % MAPS_SCRIPT.NUM_MAPS
		map_node.load_map(current_map, env)
		_sync_lobby.rpc(lobby_players, current_map, _get_leader_id())
	else:
		_request_lobby_map.rpc_id(1, idx)


@rpc("any_peer", "call_remote", "reliable")
func _request_lobby_map(idx: int) -> void:
	if not multiplayer.is_server() or state != GameState.LOBBY:
		return
	if multiplayer.get_remote_sender_id() != _get_leader_id():
		return
	current_map = idx % MAPS_SCRIPT.NUM_MAPS
	map_node.load_map(current_map, env)
	_sync_lobby.rpc(lobby_players, current_map, _get_leader_id())


func _on_lobby_skin_selected(_idx: int) -> void:
	var sid := _selected_skin_from(lobby_skin_select)
	if multiplayer.is_server():
		if lobby_players.has(1):
			lobby_players[1]["skin"] = sid
			_sync_lobby.rpc(lobby_players, current_map, _get_leader_id())
	else:
		_set_lobby_skin.rpc_id(1, sid)


@rpc("any_peer", "call_remote", "reliable")
func _set_lobby_skin(skin_id: String) -> void:
	if not multiplayer.is_server() or state != GameState.LOBBY:
		return
	var sid := multiplayer.get_remote_sender_id()
	if not lobby_players.has(sid):
		lobby_players[sid] = {"ready": false, "skin": skin_id}
	else:
		lobby_players[sid]["skin"] = skin_id
	_sync_lobby.rpc(lobby_players, current_map, _get_leader_id())


func _on_ready_pressed() -> void:
	if multiplayer.is_server():
		_toggle_ready_for(1)
	else:
		_request_toggle_ready.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _request_toggle_ready() -> void:
	if multiplayer.is_server() and state == GameState.LOBBY:
		_toggle_ready_for(multiplayer.get_remote_sender_id())


func _toggle_ready_for(id: int) -> void:
	if not lobby_players.has(id):
		return
	lobby_players[id]["ready"] = not lobby_players[id]["ready"]
	_sync_lobby.rpc(lobby_players, current_map, _get_leader_id())
	if _all_ready():
		_start_match()


func _all_ready() -> bool:
	if lobby_players.is_empty():
		return false
	for p in lobby_players.values():
		if not p["ready"]:
			return false
	return true


@rpc("authority", "call_local", "reliable")
func _sync_lobby(players: Dictionary, map_idx: int, leader_id: int) -> void:
	if is_dedicated:
		return
	lobby_players = players
	lobby_map_select.disabled = (multiplayer.get_unique_id() != leader_id)
	if current_map != map_idx:
		current_map = map_idx
		map_node.load_map(current_map, env)
	lobby_map_select.selected = current_map
	_refresh_lobby_ui(leader_id)


func _refresh_lobby_ui(leader_id: int) -> void:
	var ids := lobby_players.keys()
	ids.sort()
	var lines: Array[String] = []
	var my_id := multiplayer.get_unique_id()
	var am_ready := false
	for id in ids:
		var p: Dictionary = lobby_players[id]
		var r: bool = p["ready"]
		if id == my_id:
			am_ready = r
		var tag := "Sen" if id == my_id else "P%d" % id
		if id == leader_id:
			tag += " (Lider)"
		var status_txt := "HAZIR" if r else "BEKLİYOR..."
		lines.append("%s  —  [%s]" % [tag, status_txt])
	lobby_players_label.text = "\n".join(lines)
	ready_btn.text = "HAZIRIM (İPTAL ET)" if am_ready else "HAZIR OL!"
	ready_btn.modulate = Color(0.55, 1.0, 0.65) if am_ready else Color(1.0, 0.92, 0.65)


func _start_match() -> void:
	scores.clear()
	hole_finished.clear()
	round_timer = -1.0
	_last_timer_sec = -1
	_begin_game.rpc(current_map)
	var ids := lobby_players.keys()
	ids.sort()
	for id in ids:
		scores[id] = 0
		_add_ball(id, lobby_players[id]["skin"])
	_sync_scores.rpc(scores)


@rpc("authority", "call_local", "reliable")
func _begin_game(map_idx: int) -> void:
	state = GameState.PLAYING
	if is_dedicated:
		if current_map != map_idx:
			current_map = map_idx
			map_node.load_map(current_map, env)
		return
	menu.visible = false
	lobby.visible = false
	hud_top.visible = true
	hud_score.visible = true
	zoom_btn.visible = true
	my_shots = 0
	cam_ready = false
	_zoom_idx = 1
	cam_zoom = ZOOM_PRESETS[_zoom_idx]
	zoom_btn.text = "KAMERA: " + ZOOM_NAMES[_zoom_idx]
	_touches.clear()
	_pinching = false
	aim_finger = -1
	if current_map != map_idx:
		current_map = map_idx
		map_node.load_map(current_map, env)
	info.text = "HOST | %s:%d" % [_get_local_ip(), PORT] if multiplayer.is_server() else "ID: %d" % multiplayer.get_unique_id()
	_update_top_hud()


@rpc("authority", "call_remote", "reliable")
func _client_join_running_game(map_idx: int, s: Dictionary) -> void:
	scores = s
	_begin_game(map_idx)
	_sync_scores(scores)


# ==============================================================================
# OYUN İÇİ SENKRONİZASYON & FİZİK
# ==============================================================================
@rpc("authority", "call_remote", "reliable")
func _sync_map(idx: int) -> void:
	current_map = idx
	map_node.load_map(current_map, env)
	my_shots = 0
	cam_ready = false
	_touches.clear()
	_pinching = false
	aim_finger = -1
	timer_label.visible = false
	_update_top_hud()


@rpc("authority", "call_local", "unreliable")
func _sync_timer(sec: int) -> void:
	if is_dedicated:
		return
	if sec <= 0:
		timer_label.visible = false
	else:
		timer_label.visible = true
		timer_label.text = "Sonraki delik: %ds" % sec


func _add_ball(id: int, chosen_skin := "") -> void:
	var skin_to_use := chosen_skin
	if skin_to_use.is_empty():
		var all_ids : Array = SkinDB.get_all_ids()
		skin_to_use = str(all_ids[_next_skin_idx % all_ids.size()])
		_next_skin_idx += 1

	var offset := Vector3(randf_range(-1.6, 1.6), 0, randf_range(-0.8, 0.8))
	spawner.spawn({
		"id": id,
		"pos": map_node.spawn_pos + offset,
		"spawn": map_node.spawn_pos,
		"skin": skin_to_use,
	})


func _spawn_ball(data: Dictionary) -> Node:
	var b := BALL_SCENE.instantiate()
	b.name = str(data["id"])
	b.position = data["pos"]
	b.sync_pos = data["pos"]
	b.spawn_pos = data.get("spawn", Vector3(0, 1, 0))
	b.skin_id = data.get("skin", "classic")
	if b.name == str(multiplayer.get_unique_id()):
		b.shot_taken.connect(_on_my_shot_taken)
	return b


func _on_my_shot_taken() -> void:
	my_shots += 1
	_update_top_hud()


func _physics_process(delta: float) -> void:
	if state != GameState.PLAYING or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return

	if round_timer > 0.0:
		round_timer -= delta
		var sec := ceili(round_timer)
		if sec != _last_timer_sec:
			_last_timer_sec = sec
			_sync_timer.rpc(sec)
		if round_timer <= 0.0:
			round_timer = -1.0
			_last_timer_sec = -1
			_advance_hole()
			return

	var hpos: Vector3 = map_node.hole_pos
	for b in balls.get_children():
		if not b is RigidBody3D or b.is_sinking:
			continue
		var p: Vector3 = b.global_position
		var to_hole := Vector3(hpos.x - p.x, 0.0, hpos.z - p.z)
		var d := to_hole.length()
		var spd: float = b.linear_velocity.length()

		if d < 2.8 and d > 0.1 and absf(p.y - hpos.y) < 1.0 and spd < 12.0:
			b.apply_central_force(to_hole.normalized() * 24.0)

		if d < map_node.hole_radius and absf(p.y - hpos.y) < 0.9 and spd < 9.5:
			_on_sink(b)


func _on_sink(b: RigidBody3D) -> void:
	if b.is_sinking:
		return
	var id := int(str(b.name))
	if hole_finished.has(id):
		return
	hole_finished.append(id)
	var pts := maxi(1, 4 - hole_finished.size())
	scores[id] = scores.get(id, 0) + pts
	_sync_scores.rpc(scores)
	_fx_hole_banner.rpc(id, pts)
	b.sink_and_wait(map_node.hole_pos)

	var total := balls.get_child_count()
	if hole_finished.size() >= total:
		round_timer = minf(round_timer, 1.8) if round_timer > 0.0 else 1.8
	elif round_timer < 0.0:
		round_timer = 10.0


func _advance_hole() -> void:
	hole_finished.clear()
	current_map = (current_map + 1) % MAPS_SCRIPT.NUM_MAPS
	map_node.load_map(current_map, env)
	_sync_map.rpc(current_map)
	if not is_dedicated:
		my_shots = 0
		cam_ready = false
		_touches.clear()
		_pinching = false
		aim_finger = -1
		timer_label.visible = false
		_update_top_hud()

	for b in balls.get_children():
		if b is RigidBody3D:
			var offset := Vector3(randf_range(-1.6, 1.6), 0, randf_range(-0.8, 0.8))
			b.reset_for_hole(map_node.spawn_pos + offset)


@rpc("authority", "call_local", "reliable")
func _fx_hole_banner(id: int, pts: int) -> void:
	if is_dedicated:
		return
	var mine := (id == multiplayer.get_unique_id())
	banner.text = "DELİK! +%d Puan" % pts if mine else "P%d bitirdi! (+%d)" % [id, pts]
	banner.modulate = Color(1, 0.9, 0.2, 1) if mine else Color(1, 1, 1, 0.9)
	banner.pivot_offset = banner.size * 0.5
	banner.scale = Vector2(0.4, 0.4)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(banner, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(banner, "modulate:a", 0.0, 0.5).set_delay(1.4)

	if mine:
		var prev_zoom := cam_zoom
		cam_zoom = 0.85
		cam_shake = 0.30
		var ctw := create_tween()
		ctw.tween_property(self, "cam_zoom", prev_zoom, 0.8).set_delay(1.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


@rpc("authority", "call_local", "reliable")
func _sync_scores(s: Dictionary) -> void:
	if is_dedicated:
		return
	scores = s
	var ids := scores.keys()
	ids.sort_custom(func(a, c):
		if scores[a] == scores[c]:
			return a < c
		return scores[a] > scores[c]
	)
	var lines: Array[String] = []
	for id in ids:
		var tag := "Sen" if id == multiplayer.get_unique_id() else "P%d" % id
		lines.append("%s: %d" % [tag, scores[id]])
	score_label.text = "\n".join(lines)
