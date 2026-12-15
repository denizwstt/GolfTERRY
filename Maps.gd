extends Node3D

const FX := preload("res://GolfFX.gd")
const NUM_MAPS := 4
const MAP_NAMES := [
	"1. Dev Labirent & Rüzgar",
	"2. Portal Çöl Kanyonu",
	"3. Dev Buzul Pisti",
	"4. Gün Batımı Otobanı",
]

var spawn_pos := Vector3(0, 0.7, 3)
var hole_pos := Vector3(0, 0.0, -120)
var hole_radius := 1.4
var par := 5
var map_title := "Delik 1"

var _movers: Array[Dictionary] = []
var _spinners: Array[Dictionary] = []
var _gates: Array[Dictionary] = []
var _boost_arrows: Array[Dictionary] = []
var _winds: Array[Dictionary] = []
var _sands: Array[Area3D] = []
var _ices: Array[Area3D] = []
var _portal_cd := {}

var _t := 0.0
var _sync_accum := 0.0

var _grass_tex: ImageTexture
var _sand_tex: ImageTexture
var _ice_tex: ImageTexture
var _sunset_tex: ImageTexture
var _wood_stripe_tex: ImageTexture

var _wall_col := Color(0.55, 0.36, 0.22)
var _cap_col := Color(0.89, 0.84, 0.74)
var _bank_col := Color(0.95, 0.78, 0.36)
var _active_floor_tex: ImageTexture


func _ready() -> void:
	_grass_tex = _make_checker_tex(Color(0.27, 0.68, 0.31), Color(0.22, 0.60, 0.26))
	_sand_tex = _make_checker_tex(Color(0.86, 0.72, 0.46), Color(0.80, 0.65, 0.40))
	_ice_tex = _make_checker_tex(Color(0.76, 0.90, 0.98), Color(0.66, 0.84, 0.95))
	_sunset_tex = _make_checker_tex(Color(0.26, 0.62, 0.44), Color(0.22, 0.54, 0.39))
	_wood_stripe_tex = _make_hazard_tex(Color(0.92, 0.86, 0.74), Color(0.84, 0.42, 0.32))
	_active_floor_tex = _grass_tex


func _physics_process(delta: float) -> void:
	_t += delta
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and multiplayer.get_peers().size() > 0:
		_sync_accum += delta
		if _sync_accum >= 0.5:
			_sync_accum = 0.0
			_sync_time.rpc(_t)

	for m in _movers:
		var node: AnimatableBody3D = m["node"]
		node.position = m["base"] + m["offset"] * sin(_t * m["speed"])
	for s in _spinners:
		var node: AnimatableBody3D = s["node"]
		node.rotation.y = _t * s["speed"]
	for g in _gates:
		var open := 0.5 + 0.5 * sin(_t * g["speed"])
		var off: float = open * (g["gap"] * 0.5)
		var l: AnimatableBody3D = g["left"]
		var r: AnimatableBody3D = g["right"]
		l.position.x = g["cx"] - g["half_p"] - off
		r.position.x = g["cx"] + g["half_p"] + off
	for a in _boost_arrows:
		var mat: StandardMaterial3D = a["mat"]
		var pulse := 0.5 + 0.5 * sin(_t * 6.0 + a["phase"])
		mat.emission_energy_multiplier = 0.3 + pulse * 0.9

	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return

	for w in _winds:
		var area: Area3D = w["area"]
		var fvec: Vector3 = w["force"]
		for b in area.get_overlapping_bodies():
			if b is RigidBody3D and not b.get("is_sinking"):
				b.apply_central_force(fvec)

	for area in _sands:
		for b in area.get_overlapping_bodies():
			if b is RigidBody3D and not b.get("is_sinking"):
				b.linear_velocity *= maxf(0.0, 1.0 - 4.2 * delta)

	for area in _ices:
		for b in area.get_overlapping_bodies():
			if b is RigidBody3D and not b.get("is_sinking"):
				var v: Vector3 = b.linear_velocity
				b.apply_central_force(Vector3(v.x, 0.0, v.z) * 0.55)


func sync_time_to(peer_id: int) -> void:
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_sync_time.rpc_id(peer_id, _t)


@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_time(server_t: float) -> void:
	if absf(_t - server_t) > 0.15:
		_t = server_t
	else:
		_t = lerpf(_t, server_t, 0.35)


@rpc("authority", "call_local", "unreliable")
func _fx_sparks(pos: Vector3, col: Color, count: int) -> void:
	FX.sparks(self, pos, col, count)


func _spawn_sparks_all(pos: Vector3, col: Color, count: int) -> void:
	if multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0:
		_fx_sparks.rpc(pos, col, count)
	else:
		FX.sparks(self, pos, col, count)


func load_map(idx: int, env: Environment) -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_movers.clear()
	_spinners.clear()
	_gates.clear()
	_boost_arrows.clear()
	_winds.clear()
	_sands.clear()
	_ices.clear()
	_portal_cd.clear()
	_t = 0.0
	_sync_accum = 0.0
	if _grass_tex == null:
		_ready()

	match idx % NUM_MAPS:
		0:
			_setup_theme(env, "pine")
			_build_map_1_labyrinth()
		1:
			_setup_theme(env, "desert")
			_build_map_2_desert_portal()
		2:
			_setup_theme(env, "ice")
			_build_map_3_ice_rink()
		3:
			_setup_theme(env, "sunset")
			_build_map_4_sunset_highway()


func _setup_theme(env: Environment, theme: String) -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	var water_col := Color(0.12, 0.56, 0.78)

	match theme:
		"desert":
			sky_mat.sky_top_color = Color(0.28, 0.58, 0.88)
			sky_mat.sky_horizon_color = Color(0.94, 0.78, 0.56)
			sky_mat.ground_bottom_color = Color(0.65, 0.50, 0.34)
			sky_mat.ground_horizon_color = Color(0.90, 0.76, 0.54)
			water_col = Color(0.14, 0.58, 0.74)
			_active_floor_tex = _sand_tex
			_wall_col = Color(0.74, 0.42, 0.26)
			_cap_col = Color(0.92, 0.82, 0.64)
			_bank_col = Color(0.95, 0.62, 0.25)
		"ice":
			sky_mat.sky_top_color = Color(0.24, 0.50, 0.84)
			sky_mat.sky_horizon_color = Color(0.78, 0.90, 0.98)
			sky_mat.ground_bottom_color = Color(0.16, 0.42, 0.68)
			sky_mat.ground_horizon_color = Color(0.72, 0.86, 0.96)
			water_col = Color(0.16, 0.44, 0.70)
			_active_floor_tex = _ice_tex
			_wall_col = Color(0.24, 0.48, 0.76)
			_cap_col = Color(0.92, 0.96, 1.0)
			_bank_col = Color(0.35, 0.85, 0.96)
		"sunset":
			sky_mat.sky_top_color = Color(0.36, 0.28, 0.62)
			sky_mat.sky_horizon_color = Color(0.96, 0.62, 0.46)
			sky_mat.ground_bottom_color = Color(0.24, 0.20, 0.38)
			sky_mat.ground_horizon_color = Color(0.86, 0.58, 0.48)
			water_col = Color(0.24, 0.36, 0.62)
			_active_floor_tex = _sunset_tex
			_wall_col = Color(0.78, 0.38, 0.38)
			_cap_col = Color(0.96, 0.84, 0.70)
			_bank_col = Color(0.98, 0.76, 0.32)
		_:
			sky_mat.sky_top_color = Color(0.20, 0.52, 0.88)
			sky_mat.sky_horizon_color = Color(0.62, 0.84, 0.98)
			sky_mat.ground_bottom_color = Color(0.14, 0.52, 0.72)
			sky_mat.ground_horizon_color = Color(0.55, 0.80, 0.95)
			water_col = Color(0.12, 0.56, 0.78)
			_active_floor_tex = _grass_tex
			_wall_col = Color(0.55, 0.36, 0.22)
			_cap_col = Color(0.89, 0.84, 0.74)
			_bank_col = Color(0.95, 0.78, 0.36)

	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.84, 0.90, 0.98)
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.fog_enabled = false

	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = water_col
	wmat.roughness = 0.2
	_make_box(Vector3(0, -3.5, -70), Vector3(450, 0.5, 450), wmat, false)


# ==============================================================================
# HARİTA 1: DEV LABİRENT, KUM HAVUZU, ÇİFT KAPI & RÜZGAR (0 Rampa, 1 Tampon)
# ==============================================================================
func _build_map_1_labyrinth() -> void:
	map_title = "1. Dev Labirent"
	spawn_pos = Vector3(0, 0.7, 3)
	hole_pos = Vector3(0, 0.0, -120)
	hole_radius = 1.4
	par = 5

	# BÖLGE 1: Geniş Başlangıç & Kum Havuzu (24m x 36m, Z: +8..-28)
	_grass_floor(Vector3(0, -0.5, -10), Vector3(24, 1, 36))
	_border_wall(Vector3(0, 1.1, 8.6), Vector3(26.4, 2.2, 1.2))
	_border_wall(Vector3(-12.6, 1.1, -10), Vector3(1.2, 2.2, 37.2))
	_border_wall(Vector3(12.6, 1.1, -10), Vector3(1.2, 2.2, 37.2))

	_sand_pit(Vector3(0, 0.03, -8), Vector3(9.5, 0.08, 11.0))
	_border_wall(Vector3(-6.2, 1.1, -18), Vector3(7.5, 2.2, 1.2))
	_border_wall(Vector3(6.2, 1.1, -18), Vector3(7.5, 2.2, 1.2))

	# Çift Kapı Geçidi (Z = -28, ortada 10m kapı)
	_border_wall(Vector3(-9.1, 1.1, -28), Vector3(8.2, 2.2, 1.2))
	_border_wall(Vector3(9.1, 1.1, -28), Vector3(8.2, 2.2, 1.2))
	_gate(Vector3(0, 1.1, -28), 10.0, 5.2, 2.2, 1.4)

	# BÖLGE 2: Dev Rüzgar Koridoru (28m x 48m, Z: -28..-76)
	_grass_floor(Vector3(0, -0.5, -52), Vector3(28, 1, 48))
	_border_wall(Vector3(-14.6, 1.1, -52), Vector3(1.2, 2.2, 49.2))
	_border_wall(Vector3(14.6, 1.1, -52), Vector3(1.2, 2.2, 49.2))
	_border_wall(Vector3(-13.6, 1.1, -28), Vector3(3.2, 2.2, 1.2))
	_border_wall(Vector3(13.6, 1.1, -28), Vector3(3.2, 2.2, 1.2))

	_wind_zone(Vector3(0, 1.2, -46), Vector3(26, 2.4, 16), Vector3(1, 0, 0), 15.0)
	_sand_pit(Vector3(9.0, 0.03, -48), Vector3(8.5, 0.08, 18.0))
	_booster(Vector3(-9.0, 0.04, -63), Vector3(5.0, 0.08, 6.0), Vector3(0, 0, -1), 22.0, 0.0)
	_border_wall(Vector3(4.0, 1.1, -66), Vector3(14.0, 2.2, 1.2))

	# BÖLGE 3: Final Meydanı (32m x 52m, Z: -76..-128)
	_grass_floor(Vector3(0, -0.5, -102), Vector3(32, 1, 52))
	_border_wall(Vector3(-16.6, 1.1, -102), Vector3(1.2, 2.2, 53.2))
	_border_wall(Vector3(16.6, 1.1, -102), Vector3(1.2, 2.2, 53.2))
	_border_wall(Vector3(-15.6, 1.1, -76), Vector3(3.2, 2.2, 1.2))
	_border_wall(Vector3(15.6, 1.1, -76), Vector3(3.2, 2.2, 1.2))
	_border_wall(Vector3(0, 1.1, -128.6), Vector3(34.4, 2.2, 1.2))
	_angled_wall(Vector3(-16.6, 1.1, -118), Vector3(-6.0, 1.1, -128.6), 2.2, 1.2)
	_angled_wall(Vector3(16.6, 1.1, -118), Vector3(6.0, 1.1, -128.6), 2.2, 1.2)

	_spinner(Vector3(-6.8, 1.1, -93), 10.5, 1.1)
	_spinner(Vector3(6.8, 1.1, -93), 10.5, -1.1)
	_bumper(Vector3(0, 1.1, -109), 1.8, Color(0.92, 0.36, 0.32))
	_hole(hole_pos, hole_radius)

	for i in 10:
		var tz := -float(i) * 14.0
		_island_tree(Vector3(-21, -2.5, tz), 1.35)
		_island_tree(Vector3(21, -2.5, tz - 5.0), 1.35)


# ==============================================================================
# HARİTA 2: PORTAL ÇÖL KANYONU (0 Rampa, 0 Tampon)
# ==============================================================================
func _build_map_2_desert_portal() -> void:
	map_title = "2. Portal Kanyonu"
	spawn_pos = Vector3(0, 0.7, 3)
	hole_pos = Vector3(0, 0.0, -135)
	hole_radius = 1.4
	par = 5

	# BÖLGE 1: Çöl Platosu (24m x 32m, Z: +8..-24)
	_grass_floor(Vector3(0, -0.5, -8), Vector3(24, 1, 32))
	_border_wall(Vector3(0, 1.1, 8.6), Vector3(26.4, 2.2, 1.2))
	_border_wall(Vector3(-12.6, 1.1, -8), Vector3(1.2, 2.2, 33.2))
	_border_wall(Vector3(12.6, 1.1, -8), Vector3(1.2, 2.2, 33.2))
	_border_wall(Vector3(-5.0, 1.1, -24), Vector3(16.4, 2.2, 1.2))

	# Sol Kestirme Portalı -> Orta Vahaya Işınlar
	_portal(Vector3(-7.0, 0.05, -18), Vector3(-10.0, 0.7, -56), Color(0.2, 0.75, 1.0))

	# Sağ Köprü Yolu (9m x 24m, X: +3..+12, Z: -24..-48)
	_grass_floor(Vector3(7.5, -0.5, -36), Vector3(9, 1, 24))
	_border_wall(Vector3(2.6, 1.1, -36), Vector3(0.8, 2.2, 24.8))
	_border_wall(Vector3(12.4, 1.1, -36), Vector3(0.8, 2.2, 24.8))
	_booster(Vector3(7.5, 0.04, -34), Vector3(5.0, 0.08, 6.0), Vector3(0, 0, -1), 22.0, 0.0)

	# BÖLGE 2: Dev Vaha Meydanı (36m x 48m, Z: -48..-96)
	_grass_floor(Vector3(0, -0.5, -72), Vector3(36, 1, 48))
	_border_wall(Vector3(-18.6, 1.1, -72), Vector3(1.2, 2.2, 49.2))
	_border_wall(Vector3(18.6, 1.1, -72), Vector3(1.2, 2.2, 49.2))
	_border_wall(Vector3(-8.0, 1.1, -48), Vector3(22.4, 2.2, 1.2))
	_border_wall(Vector3(15.6, 1.1, -48), Vector3(7.2, 2.2, 1.2))

	_wind_zone(Vector3(0, 1.2, -68), Vector3(34, 2.4, 14), Vector3(-1, 0, 0), 14.0)
	_sand_pit(Vector3(9.5, 0.03, -64), Vector3(10.0, 0.08, 12.0))
	_sand_pit(Vector3(-9.5, 0.03, -82), Vector3(10.0, 0.08, 12.0))
	_mover(Vector3(-7.0, 1.1, -86), Vector3(9.0, 2.2, 1.4), Vector3(5.0, 0, 0), 1.6)
	_mover(Vector3(7.0, 1.1, -86), Vector3(9.0, 2.2, 1.4), Vector3(-5.0, 0, 0), 1.6)

	# BÖLGE 3: Final Kanyonu (30m x 46m, Z: -96..-142)
	_grass_floor(Vector3(0, -0.5, -119), Vector3(30, 1, 46))
	_border_wall(Vector3(-15.6, 1.1, -119), Vector3(1.2, 2.2, 47.2))
	_border_wall(Vector3(15.6, 1.1, -119), Vector3(1.2, 2.2, 47.2))
	_border_wall(Vector3(-17.1, 1.1, -96), Vector3(4.2, 2.2, 1.2))
	_border_wall(Vector3(17.1, 1.1, -96), Vector3(4.2, 2.2, 1.2))
	_border_wall(Vector3(0, 1.1, -142.6), Vector3(32.4, 2.2, 1.2))
	_angled_wall(Vector3(-15.6, 1.1, -132), Vector3(-5.5, 1.1, -142.6), 2.2, 1.2)
	_angled_wall(Vector3(15.6, 1.1, -132), Vector3(5.5, 1.1, -142.6), 2.2, 1.2)

	_border_wall(Vector3(-10.5, 1.1, -108), Vector3(9.5, 2.2, 1.2))
	_border_wall(Vector3(10.5, 1.1, -108), Vector3(9.5, 2.2, 1.2))
	_gate(Vector3(0, 1.1, -108), 11.0, 5.6, 2.2, 1.5)
	_border_wall(Vector3(-5.0, 1.1, -122), Vector3(8.5, 2.2, 1.2))
	_border_wall(Vector3(5.0, 1.1, -122), Vector3(8.5, 2.2, 1.2))
	_hole(hole_pos, hole_radius)

	for i in 10:
		var tz := -float(i) * 15.0
		_cactus(Vector3(-23, -2.5, tz), 1.4)
		_cactus(Vector3(23, -2.5, tz - 6.0), 1.4)


# ==============================================================================
# HARİTA 3: DEV BUZUL PİSTİ (1 Tatlı Rampa, 2 Tampon, Kaygan Buz)
# ==============================================================================
func _build_map_3_ice_rink() -> void:
	map_title = "3. Dev Buzul Pisti"
	spawn_pos = Vector3(0, 0.7, 3)
	hole_pos = Vector3(0, 2.0, -136)
	hole_radius = 1.4
	par = 5

	# BÖLGE 1: Kaygan Buz Bilardo Pisti (26m x 70m, Z: +8..-62)
	_grass_floor(Vector3(0, -0.5, -27), Vector3(26, 1, 70))
	_border_wall(Vector3(0, 1.1, 8.6), Vector3(28.4, 2.2, 1.2))
	_border_wall(Vector3(-13.6, 1.1, -27), Vector3(1.2, 2.2, 71.2))
	_border_wall(Vector3(13.6, 1.1, -27), Vector3(1.2, 2.2, 71.2))

	_ice_zone(Vector3(0, 0.03, -32), Vector3(24, 0.08, 52))
	_angled_wall(Vector3(-13.6, 1.1, -18), Vector3(-2.0, 1.1, -30), 2.2, 1.2)
	_angled_wall(Vector3(13.6, 1.1, -34), Vector3(2.0, 1.1, -46), 2.2, 1.2)
	_border_wall(Vector3(-11.1, 1.1, -62), Vector3(6.2, 2.2, 1.2))
	_border_wall(Vector3(11.1, 1.1, -62), Vector3(6.2, 2.2, 1.2))

	# Tek Tatlı Rampa (16m genişlik, Y: 0 -> 2.0)
	_grass_ramp_dir(Vector3(0, 0, -62), Vector3(0, 2.0, -80), 16.0)
	_border_ramp_dir(Vector3(-8.6, 1.1, -62), Vector3(-8.6, 3.1, -80), 1.2)
	_border_ramp_dir(Vector3(8.6, 1.1, -62), Vector3(8.6, 3.1, -80), 1.2)

	# BÖLGE 2: Üst Buz Zirvesi (34m x 64m, Z: -80..-144, Y=2.0)
	_grass_floor(Vector3(0, 1.5, -112), Vector3(34, 1, 64))
	_border_wall(Vector3(-17.6, 3.1, -112), Vector3(1.2, 2.2, 65.2))
	_border_wall(Vector3(17.6, 3.1, -112), Vector3(1.2, 2.2, 65.2))
	_border_wall(Vector3(-13.1, 3.1, -80), Vector3(10.2, 2.2, 1.2))
	_border_wall(Vector3(13.1, 3.1, -80), Vector3(10.2, 2.2, 1.2))
	_border_wall(Vector3(0, 3.1, -144.6), Vector3(36.4, 2.2, 1.2))
	_angled_wall(Vector3(-17.6, 3.1, -134), Vector3(-6.5, 3.1, -144.6), 2.2, 1.2)
	_angled_wall(Vector3(17.6, 3.1, -134), Vector3(6.5, 3.1, -144.6), 2.2, 1.2)

	_spinner(Vector3(-7.0, 3.1, -95), 11.0, 1.5)
	_spinner(Vector3(7.0, 3.1, -95), 11.0, -1.5)
	_ice_zone(Vector3(0, 2.03, -108), Vector3(26, 0.08, 22))
	_bumper(Vector3(-6.5, 3.1, -118), 1.6, Color(0.35, 0.85, 0.96))
	_bumper(Vector3(6.5, 3.1, -118), 1.6, Color(0.35, 0.85, 0.96))
	_wind_zone(Vector3(0, 3.2, -127), Vector3(22, 2.4, 10), Vector3(0, 0, -1), 13.0)
	_hole(hole_pos, hole_radius)

	for i in 10:
		var tz := -float(i) * 15.0
		_island_tree(Vector3(-22, -2.5, tz), 1.35, Color(0.65, 0.86, 0.96))
		_island_tree(Vector3(22, -2.5, tz - 5.0), 1.35, Color(0.65, 0.86, 0.96))


# ==============================================================================
# HARİTA 4: GÜN BATIMI KAOS OTOBANI (0 Rampa, 2 Tampon, S-Kıvrım)
# ==============================================================================
func _build_map_4_sunset_highway() -> void:
	map_title = "4. Gün Batımı Otobanı"
	spawn_pos = Vector3(0, 0.7, 3)
	hole_pos = Vector3(0, 0.0, -140)
	hole_radius = 1.4
	par = 6

	# BÖLGE 1 (22m x 40m, Z: +8..-32)
	_grass_floor(Vector3(0, -0.5, -12), Vector3(22, 1, 40))
	_border_wall(Vector3(0, 1.1, 8.6), Vector3(24.4, 2.2, 1.2))
	_border_wall(Vector3(-11.6, 1.1, -12), Vector3(1.2, 2.2, 41.2))
	_border_wall(Vector3(11.6, 1.1, -12), Vector3(1.2, 2.2, 41.2))

	_sand_pit(Vector3(-3.5, 0.03, -12), Vector3(10.0, 0.08, 12.0))
	_booster(Vector3(6.5, 0.04, -12), Vector3(5.0, 0.08, 6.0), Vector3(0, 0, -1), 22.0, 0.0)
	_portal(Vector3(-6.0, 0.05, -26), Vector3(14.0, 0.7, -76), Color(0.95, 0.45, 0.85))

	# BÖLGE 2: Geniş S-Kıvrım Meydanı (36m x 60m, X: -11..+25, Z: -32..-92)
	_grass_floor(Vector3(7, -0.5, -62), Vector3(36, 1, 60))
	_border_wall(Vector3(-11.6, 1.1, -62), Vector3(1.2, 2.2, 61.2))
	_border_wall(Vector3(25.6, 1.1, -62), Vector3(1.2, 2.2, 61.2))
	_border_wall(Vector3(18.6, 1.1, -32), Vector3(15.2, 2.2, 1.2))
	_border_wall(Vector3(21.1, 1.1, -92), Vector3(10.2, 2.2, 1.2))

	_border_wall(Vector3(12.0, 1.1, -50), Vector3(25.0, 2.2, 1.2))
	_gate(Vector3(-5.0, 1.1, -50), 10.0, 5.2, 2.2, 1.6)
	_border_wall(Vector3(-2.0, 1.1, -72), Vector3(18.0, 2.2, 1.2))
	_gate(Vector3(15.5, 1.1, -72), 11.0, 5.6, 2.2, 1.4)

	# BÖLGE 3: Final Arenası (32m x 56m, X: -16..+16, Z: -92..-148)
	_grass_floor(Vector3(0, -0.5, -120), Vector3(32, 1, 56))
	_border_wall(Vector3(-16.6, 1.1, -120), Vector3(1.2, 2.2, 57.2))
	_border_wall(Vector3(16.6, 1.1, -120), Vector3(1.2, 2.2, 57.2))
	_border_wall(Vector3(-14.1, 1.1, -92), Vector3(6.2, 2.2, 1.2))
	_border_wall(Vector3(0, 1.1, -148.6), Vector3(34.4, 2.2, 1.2))
	_angled_wall(Vector3(-16.6, 1.1, -138), Vector3(-6.0, 1.1, -148.6), 2.2, 1.2)
	_angled_wall(Vector3(16.6, 1.1, -138), Vector3(6.0, 1.1, -148.6), 2.2, 1.2)

	_wind_zone(Vector3(0, 1.2, -108), Vector3(30, 2.4, 14), Vector3(-1, 0, 0), 14.0)
	_bumper(Vector3(-7.0, 1.1, -123), 1.8, Color(0.98, 0.52, 0.42))
	_bumper(Vector3(7.0, 1.1, -123), 1.8, Color(0.98, 0.76, 0.32))
	_mover(Vector3(0, 1.1, -132), Vector3(8.5, 2.2, 1.4), Vector3(6.0, 0, 0), 1.8)
	_hole(hole_pos, hole_radius)

	for i in 10:
		var tz := -float(i) * 16.0
		_island_tree(Vector3(-22, -2.5, tz), 1.35, Color(0.86, 0.44, 0.48))
		_island_tree(Vector3(31, -2.5, tz - 5.0), 1.35, Color(0.95, 0.68, 0.42))


# ==============================================================================
# YAPI PARÇALARI & YENİ ENGELLER
# ==============================================================================
func _grass_floor(pos: Vector3, size: Vector3) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _active_floor_tex
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.20, 0.20, 0.20)
	mat.roughness = 0.85
	_make_box(pos, size, mat, true)

	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = _wall_col.darkened(0.25)
	base_mat.roughness = 0.95
	_make_box(pos + Vector3(0, -1.4, 0), Vector3(size.x - 0.5, 2.0, size.z - 0.5), base_mat, false)


func _border_wall(pos: Vector3, size: Vector3) -> void:
	var wood := StandardMaterial3D.new()
	wood.albedo_color = _wall_col
	wood.roughness = 0.85
	var body := _make_box(pos, size, wood, true)

	var cap := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(size.x + 0.08, 0.32, size.z + 0.08)
	cap.mesh = bm
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = _cap_col
	cmat.roughness = 0.75
	cap.material_override = cmat
	cap.position = Vector3(0, size.y * 0.5 - 0.1, 0)
	body.add_child(cap)


func _angled_wall(p1: Vector3, p2: Vector3, height: float, thick: float) -> void:
	var diff := p2 - p1
	var length := diff.length() + thick * 0.4
	var mid := (p1 + p2) * 0.5
	var angle := atan2(diff.x, diff.z)

	var body := StaticBody3D.new()
	body.position = mid
	body.rotation.y = angle
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(thick, height, length)
	col.shape = shape
	body.add_child(col)

	var wood := StandardMaterial3D.new()
	wood.albedo_color = _wall_col
	wood.roughness = 0.85
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(thick, height, length)
	mi.mesh = bm
	mi.material_override = wood
	body.add_child(mi)

	var cap := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(thick + 0.08, 0.32, length + 0.08)
	cap.mesh = cm
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = _bank_col
	cmat.roughness = 0.7
	cap.material_override = cmat
	cap.position = Vector3(0, height * 0.5 - 0.1, 0)
	body.add_child(cap)
	add_child(body)


func _make_box(pos: Vector3, size: Vector3, mat: Material, collide: bool) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	if collide:
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		col.shape = shape
		body.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	body.add_child(mi)
	add_child(body)
	return body


func _grass_ramp_dir(start_top: Vector3, end_top: Vector3, width: float) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _active_floor_tex
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.20, 0.20, 0.20)
	mat.roughness = 0.85
	_ramp_dir(start_top, end_top, width, 1.0, mat)


func _border_ramp_dir(start_top: Vector3, end_top: Vector3, width: float) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _wall_col
	mat.roughness = 0.85
	_ramp_dir(start_top, end_top, width, 2.2, mat)


func _ramp_dir(start_top: Vector3, end_top: Vector3, width: float, thick_y: float, mat: Material) -> void:
	var flat := Vector3(end_top.x - start_top.x, 0.0, end_top.z - start_top.z)
	var horiz_len := flat.length()
	var dy := end_top.y - start_top.y
	var length := sqrt(horiz_len * horiz_len + dy * dy) + 0.35
	var yaw := atan2(-flat.x, -flat.z)
	var pitch := atan2(dy, horiz_len)
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var mid := (start_top + end_top) * 0.5
	var normal := basis * Vector3.UP

	var body := StaticBody3D.new()
	body.transform = Transform3D(basis, mid - normal * (thick_y * 0.5))
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(width, thick_y, length)
	col.shape = shape
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(width, thick_y, length)
	mi.mesh = bm
	mi.material_override = mat
	body.add_child(mi)
	add_child(body)


func _booster(pos: Vector3, size: Vector3, dir: Vector3, target_speed: float, rot_y := 0.0) -> void:
	var area := Area3D.new()
	area.position = pos
	area.rotation.y = rot_y
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size + Vector3(0, 0.8, 0)
	col.shape = shape
	area.add_child(col)

	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	base.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.10, 0.38, 0.28)
	base.material_override = bmat
	area.add_child(base)

	var arrow_col := Color(0.25, 0.92, 0.62)
	for i in 3:
		var z_off := (1 - i) * (size.z * 0.28)
		var amat := StandardMaterial3D.new()
		amat.albedo_color = arrow_col
		amat.emission_enabled = true
		amat.emission = arrow_col
		for side in [-1, 1]:
			var arm := MeshInstance3D.new()
			var am := BoxMesh.new()
			am.size = Vector3(size.x * 0.36, 0.05, 0.24)
			arm.mesh = am
			arm.material_override = amat
			arm.position = Vector3(side * size.x * 0.14, 0.05, z_off)
			arm.rotation.y = side * 0.55
			area.add_child(arm)
		_boost_arrows.append({"mat": amat, "phase": float(i) * 1.4})

	area.body_entered.connect(func(body: Node):
		if multiplayer.is_server() and body is RigidBody3D and not body.get("is_sinking"):
			var d := Vector3(dir.x, 0.0, dir.z).normalized()
			var v: Vector3 = body.linear_velocity
			if v.dot(d) < target_speed:
				body.linear_velocity = Vector3(d.x * target_speed, minf(v.y, 0.0), d.z * target_speed)
			_spawn_sparks_all(pos + Vector3(0, 0.4, 0), arrow_col, 12)
	)
	add_child(area)


func _bumper(pos: Vector3, radius: float, color: Color) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = 1.8
	col.shape = cyl
	body.add_child(col)

	var bmesh := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius * 0.88
	cm.bottom_radius = radius
	cm.height = 1.6
	bmesh.mesh = cm
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.92, 0.88, 0.80)
	dmat.roughness = 0.75
	bmesh.material_override = dmat
	body.add_child(bmesh)

	var ring := MeshInstance3D.new()
	var rcm := CylinderMesh.new()
	rcm.top_radius = radius * 1.06
	rcm.bottom_radius = radius * 1.06
	rcm.height = 0.5
	ring.mesh = rcm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = color
	gmat.roughness = 0.5
	ring.material_override = gmat
	body.add_child(ring)
	add_child(body)

	var area := Area3D.new()
	area.position = pos
	var acol := CollisionShape3D.new()
	var acyl := CylinderShape3D.new()
	acyl.radius = radius + 0.18
	acyl.height = 1.8
	acol.shape = acyl
	area.add_child(acol)
	area.body_entered.connect(func(b: Node):
		if multiplayer.is_server() and b is RigidBody3D and not b.get("is_sinking"):
			var push: Vector3 = (b.global_position - pos)
			push.y = 0.0
			if push.length() > 0.01:
				b.apply_central_impulse(push.normalized() * 14.0)
				_spawn_sparks_all(b.global_position, color, 14)
	)
	add_child(area)


func _mover(base: Vector3, size: Vector3, offset: Vector3, speed: float) -> void:
	var body := AnimatableBody3D.new()
	body.position = base
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _wood_stripe_tex
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.4, 0.4, 0.4)
	mat.roughness = 0.75
	mi.material_override = mat
	body.add_child(mi)
	add_child(body)
	_movers.append({"node": body, "base": base, "offset": offset, "speed": speed})


func _gate(pos: Vector3, gap_width: float, panel_w: float, height: float, speed: float) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _wood_stripe_tex
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.4, 0.4, 0.4)
	mat.roughness = 0.75

	var panels := []
	for side in [-1, 1]:
		var body := AnimatableBody3D.new()
		body.position = Vector3(pos.x + side * (panel_w * 0.5), pos.y, pos.z)
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(panel_w, height, 1.0)
		col.shape = shape
		body.add_child(col)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(panel_w, height, 1.0)
		mi.mesh = bm
		mi.material_override = mat
		body.add_child(mi)
		add_child(body)
		panels.append(body)

	_gates.append({
		"left": panels[0],
		"right": panels[1],
		"cx": pos.x,
		"half_p": panel_w * 0.5,
		"gap": gap_width,
		"speed": speed,
	})


func _wind_zone(pos: Vector3, size: Vector3, dir: Vector3, strength: float) -> void:
	var area := Area3D.new()
	area.position = pos
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	area.add_child(col)

	# Yerde rüzgar yönünü gösteren yarı saydam bantlar
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.65, 0.92, 1.0, 0.25)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(size.x, 0.06, size.z)
	mi.mesh = bm
	mi.material_override = mat
	mi.position = Vector3(0, -size.y * 0.5 + 0.06, 0)
	area.add_child(mi)

	# Rüzgar yönü okları
	var yaw := atan2(-dir.x, -dir.z)
	var amat := StandardMaterial3D.new()
	amat.albedo_color = Color(0.85, 0.98, 1.0, 0.75)
	amat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	amat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for ix in [-1, 0, 1]:
		var holder := Node3D.new()
		holder.position = Vector3(float(ix) * (size.x * 0.25), -size.y * 0.5 + 0.12, 0)
		holder.rotation.y = yaw
		for side in [-1, 1]:
			var arm := MeshInstance3D.new()
			var am := BoxMesh.new()
			am.size = Vector3(1.1, 0.05, 0.28)
			arm.mesh = am
			arm.material_override = amat
			arm.position = Vector3(side * 0.42, 0, 0)
			arm.rotation.y = side * 0.55
			holder.add_child(arm)
		area.add_child(holder)

	add_child(area)
	_winds.append({"area": area, "force": dir.normalized() * strength})


func _sand_pit(pos: Vector3, size: Vector3) -> void:
	var area := Area3D.new()
	area.position = pos + Vector3(0, 0.6, 0)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(size.x, 1.4, size.z)
	col.shape = shape
	area.add_child(col)
	add_child(area)
	_sands.append(area)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.90, 0.78, 0.48)
	mat.roughness = 0.98
	_make_box(pos, size, mat, false)


func _ice_zone(pos: Vector3, size: Vector3) -> void:
	var area := Area3D.new()
	area.position = pos + Vector3(0, 0.6, 0)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(size.x, 1.4, size.z)
	col.shape = shape
	area.add_child(col)
	add_child(area)
	_ices.append(area)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.88, 0.98, 0.72)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.08
	_make_box(pos, size, mat, false)


func _portal(pos_in: Vector3, pos_out: Vector3, col_in: Color) -> void:
	var area := Area3D.new()
	area.position = pos_in
	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 1.6
	cyl.height = 1.8
	col.shape = cyl
	area.add_child(col)

	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.3
	tm.outer_radius = 1.65
	ring.mesh = tm
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = col_in
	rmat.emission_enabled = true
	rmat.emission = col_in
	rmat.emission_energy_multiplier = 1.2
	ring.material_override = rmat
	area.add_child(ring)

	area.body_entered.connect(func(b: Node):
		if not multiplayer.is_server() or not (b is RigidBody3D) or b.get("is_sinking"):
			return
		var now := Time.get_ticks_msec()
		var bid := b.get_instance_id()
		if now - _portal_cd.get(bid, 0) < 1500:
			return
		_portal_cd[bid] = now
		_spawn_sparks_all(pos_in + Vector3(0, 0.4, 0), col_in, 14)
		b.teleport_to(pos_out)
	)
	add_child(area)

	# Çıkış halkası (Turuncu)
	var exit_ring := MeshInstance3D.new()
	var etm := TorusMesh.new()
	etm.inner_radius = 1.3
	etm.outer_radius = 1.65
	exit_ring.mesh = etm
	var emat := StandardMaterial3D.new()
	emat.albedo_color = Color(1.0, 0.58, 0.18)
	emat.emission_enabled = true
	emat.emission = Color(1.0, 0.58, 0.18)
	emat.emission_energy_multiplier = 1.0
	exit_ring.material_override = emat
	exit_ring.position = Vector3(pos_out.x, pos_in.y, pos_out.z)
	add_child(exit_ring)


func _spinner(pos: Vector3, span: float, speed: float) -> void:
	var body := AnimatableBody3D.new()
	body.position = pos
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.86, 0.44, 0.30)
	mat.roughness = 0.7

	for rot in [0.0, PI * 0.5]:
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(span, 1.8, 1.1)
		col.shape = shape
		col.rotation.y = rot
		body.add_child(col)

		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(span, 1.8, 1.1)
		mi.mesh = bm
		mi.material_override = mat
		mi.rotation.y = rot
		body.add_child(mi)

	var hub := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.1
	cm.height = 2.2
	hub.mesh = cm
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = _cap_col
	hub.material_override = hmat
	body.add_child(hub)

	add_child(body)
	_spinners.append({"node": body, "speed": speed})


func _hole(pos: Vector3, radius := 1.4) -> void:
	var hole := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = 0.06
	hole.mesh = cyl
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(0.03, 0.04, 0.05)
	hole.material_override = hmat
	hole.position = pos + Vector3(0, 0.02, 0)
	add_child(hole)

	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = radius - 0.1
	tm.outer_radius = radius + 0.18
	rim.mesh = tm
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.95, 0.85, 0.35)
	rmat.emission_enabled = true
	rmat.emission = Color(0.95, 0.85, 0.35)
	rmat.emission_energy_multiplier = 0.5
	rim.material_override = rmat
	rim.position = pos + Vector3(0, 0.04, 0)
	add_child(rim)

	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.92, 0.92, 0.90)
	_make_box(pos + Vector3(0, 2.2, 0), Vector3(0.14, 4.4, 0.14), pole_mat, false)

	var flag_mat := StandardMaterial3D.new()
	flag_mat.albedo_color = Color(0.94, 0.25, 0.22)
	_make_box(pos + Vector3(0.65, 4.0, 0), Vector3(1.2, 0.7, 0.06), flag_mat, false)


func _island_tree(pos: Vector3, scale_f: float, leaf_col := Color(0.16, 0.48, 0.24)) -> void:
	var imat := StandardMaterial3D.new()
	imat.albedo_color = Color(0.24, 0.60, 0.28) if leaf_col.g > leaf_col.b else Color(0.75, 0.88, 0.96)
	imat.roughness = 0.85
	var base := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 4.0
	cm.bottom_radius = 4.8
	cm.height = 1.6
	base.mesh = cm
	base.material_override = imat
	base.position = pos
	add_child(base)
	_pine_tree(pos + Vector3(0, 0.8, 0), scale_f, leaf_col)


func _pine_tree(pos: Vector3, scale_f: float, leaf_col := Color(0.16, 0.48, 0.24)) -> void:
	var root := Node3D.new()
	root.position = pos
	root.scale = Vector3.ONE * scale_f

	var trunk := MeshInstance3D.new()
	var tc := CylinderMesh.new()
	tc.top_radius = 0.25
	tc.bottom_radius = 0.36
	tc.height = 1.8
	trunk.mesh = tc
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color(0.48, 0.31, 0.20)
	tmat.roughness = 0.9
	trunk.material_override = tmat
	trunk.position = Vector3(0, 0.9, 0)
	root.add_child(trunk)

	var lmat := StandardMaterial3D.new()
	lmat.albedo_color = leaf_col
	lmat.roughness = 0.85

	for i in 3:
		var cone := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 1.8 - float(i) * 0.38
		cm.height = 2.0 - float(i) * 0.2
		cone.mesh = cm
		cone.material_override = lmat
		cone.position = Vector3(0, 2.2 + float(i) * 1.15, 0)
		root.add_child(cone)

	add_child(root)


func _cactus(pos: Vector3, scale_f: float) -> void:
	var root := Node3D.new()
	root.position = pos
	root.scale = Vector3.ONE * scale_f
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.80, 0.65, 0.42)
	var base := MeshInstance3D.new()
	var bc := CylinderMesh.new()
	bc.top_radius = 3.5
	bc.bottom_radius = 4.2
	bc.height = 1.6
	base.mesh = bc
	base.material_override = smat
	root.add_child(base)

	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(0.24, 0.58, 0.28)
	cmat.roughness = 0.8
	var stem := MeshInstance3D.new()
	var sc := CylinderMesh.new()
	sc.top_radius = 0.35
	sc.bottom_radius = 0.35
	sc.height = 3.0
	stem.mesh = sc
	stem.material_override = cmat
	stem.position = Vector3(0, 2.2, 0)
	root.add_child(stem)

	for side in [-1, 1]:
		var arm := MeshInstance3D.new()
		var ac := CylinderMesh.new()
		ac.top_radius = 0.24
		ac.bottom_radius = 0.24
		ac.height = 1.4
		arm.mesh = ac
		arm.material_override = cmat
		arm.position = Vector3(side * 0.55, 2.5 + side * 0.2, 0)
		root.add_child(arm)

	add_child(root)


func _make_checker_tex(c1: Color, c2: Color) -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for x in 64:
		for y in 64:
			var checker := ((x / 32) + (y / 32)) % 2 == 0
			img.set_pixel(x, y, c1 if checker else c2)
	return ImageTexture.create_from_image(img)


func _make_hazard_tex(c1: Color, c2: Color) -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for x in 64:
		for y in 64:
			img.set_pixel(x, y, c1 if ((x + y) / 16) % 2 == 0 else c2)
	return ImageTexture.create_from_image(img)
