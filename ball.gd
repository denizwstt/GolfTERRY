extends RigidBody3D

const MAX_POWER := 32.0
const MAX_SPEED := 34.0
const BALL_RADIUS := 0.5
const FX := preload("res://GolfFX.gd")

signal shot_taken
@export var sync_pos := Vector3.ZERO
@export var speed_sync := 0.0
@export var skin_id := "classic":
	set(value):
		skin_id = value
		if is_node_ready():
			_apply_skin()

var spawn_pos := Vector3(0, 1, 0)
var last_shot_pos := Vector3(0, 1, 0)
var is_sinking := false

var _visual: Node3D
var _squash: Node3D
var _mesh: MeshInstance3D
var _hat_mount: Node3D
var _name_tag: Label3D
var _trail: CPUParticles3D
var _default_mesh: Mesh
var _prev_pos := Vector3.ZERO
var _anim_tween: Tween
var _last_bounce_ms := 0


func _enter_tree() -> void:
	var cfg := SceneReplicationConfig.new()
	for path in [^".:sync_pos", ^".:speed_sync"]:
		cfg.add_property(path)
		cfg.property_set_replication_mode(path, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	cfg.add_property(^".:skin_id")
	cfg.property_set_replication_mode(^".:skin_id", SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	$Sync.replication_config = cfg
	$Sync.replication_interval = 0.03


func _ready() -> void:
	_setup_nodes()
	_apply_skin()
	sync_pos = position
	last_shot_pos = position
	_prev_pos = global_position
	_play_pop_in()

	if multiplayer.is_server():
		lock_rotation = true
		var pm := PhysicsMaterial.new()
		pm.bounce = 0.78
		pm.friction = 0.0
		physics_material_override = pm
		linear_damp = 0.65
		continuous_cd = true
		contact_monitor = true
		max_contacts_reported = 4
		body_entered.connect(_on_body_entered)
	else:
		freeze = true


func _setup_nodes() -> void:
	_mesh = $Mesh
	_default_mesh = _mesh.mesh

	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)

	_squash = Node3D.new()
	_squash.name = "Squash"
	_visual.add_child(_squash)
	_mesh.reparent(_squash, false)

	_hat_mount = Node3D.new()
	_hat_mount.name = "HatMount"
	_hat_mount.position = Vector3(0, BALL_RADIUS, 0)
	_visual.add_child(_hat_mount)

	_name_tag = Label3D.new()
	_name_tag.text = "P" + str(name)
	_name_tag.position = Vector3(0, 1.15, 0)
	_name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_tag.font_size = 42
	_name_tag.outline_size = 10
	_name_tag.modulate = Color.WHITE
	_name_tag.outline_modulate = Color(0.08, 0.1, 0.14)
	_name_tag.visible = (str(name).to_int() != multiplayer.get_unique_id())
	add_child(_name_tag)

	_trail = CPUParticles3D.new()
	_trail.emitting = false
	_trail.amount = 18
	_trail.lifetime = 0.3
	_trail.local_coords = false
	var pm := SphereMesh.new()
	pm.radius = 0.16
	pm.height = 0.32
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.material = mat
	_trail.mesh = pm
	_trail.scale_amount_curve = _make_fade_curve()
	add_child(_trail)


func _make_fade_curve() -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0, 1))
	c.add_point(Vector2(1, 0))
	return c


func _apply_skin() -> void:
	var skin : BallSkin = SkinDB.get_skin(skin_id)
	_mesh.mesh = skin.mesh_override if skin.mesh_override else _default_mesh
	_mesh.material_override = skin.material

	for c in _hat_mount.get_children():
		c.queue_free()
	if skin.hat_scene:
		_hat_mount.add_child(skin.hat_scene.instantiate())

	if _trail and _trail.mesh and _trail.mesh.material:
		_trail.mesh.material.albedo_color = skin.trail_color


func _process(delta: float) -> void:
	if not multiplayer.is_server() and not is_sinking:
		if position.distance_squared_to(sync_pos) > 25.0:
			position = sync_pos
		else:
			position = position.lerp(sync_pos, minf(1.0, 24.0 * delta))

	var diff := global_position - _prev_pos
	_prev_pos = global_position
	var horiz := Vector3(diff.x, 0.0, diff.z)
	var dist := horiz.length()

	if dist > 0.0005 and not is_sinking:
		var world_axis := Vector3.UP.cross(horiz).normalized()
		var squash_inv := _squash.global_transform.basis.orthonormalized().inverse()
		var local_axis := (squash_inv * world_axis).normalized()
		_mesh.basis = Basis(local_axis, dist / BALL_RADIUS) * _mesh.basis
		_mesh.basis = _mesh.basis.orthonormalized()
		_hat_mount.rotation.x = lerpf(_hat_mount.rotation.x, clampf(-horiz.z * 3.0, -0.25, 0.25), 10.0 * delta)
		_hat_mount.rotation.z = lerpf(_hat_mount.rotation.z, clampf(horiz.x * 3.0, -0.25, 0.25), 10.0 * delta)
	else:
		_hat_mount.rotation = _hat_mount.rotation.lerp(Vector3.ZERO, 8.0 * delta)

	var skin : BallSkin = SkinDB.get_skin(skin_id)
	_trail.emitting = skin.trail_enabled and not is_sinking and speed_sync > 1.8


func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server() or is_sinking:
		return

	# Aşırı hız ve yukarı fırlamayı kes (harita dışına uçmayı önler)
	var hvel := Vector2(linear_velocity.x, linear_velocity.z)
	if hvel.length() > MAX_SPEED:
		var clamped := hvel.normalized() * MAX_SPEED
		linear_velocity.x = clamped.x
		linear_velocity.z = clamped.y
	if linear_velocity.y > 6.5:
		linear_velocity.y = 6.5

	var spd := linear_velocity.length()
	if spd < 4.0 and spd > 0.01:
		linear_damp = lerpf(0.65, 2.4, 1.0 - spd / 4.0)
	else:
		linear_damp = 0.65

	if Vector2(linear_velocity.x, linear_velocity.z).length() < 0.45 and absf(linear_velocity.y) < 0.45:
		linear_velocity = Vector3.ZERO

	speed_sync = linear_velocity.length()
	sync_pos = position

	if global_position.y < -3.0:
		respawn(last_shot_pos)


func _on_body_entered(body: Node) -> void:
	if is_sinking or (not body is RigidBody3D and linear_velocity.length() < 3.2):
		return
	var now := Time.get_ticks_msec()
	if now - _last_bounce_ms < 120:
		return
	_last_bounce_ms = now
	var strength := clampf(linear_velocity.length() / MAX_POWER, 0.2, 1.0)
	_fx_bounce.rpc(strength)


func shoot(dir: Vector3, power: float) -> void:
	if is_sinking or linear_velocity.length() > 1.2:
		return
	dir.y = 0.0
	if dir.length() < 0.01:
		return
	last_shot_pos = global_position
	var p := clampf(power, 0.0, 1.0)
	var n := dir.normalized()
	apply_central_impulse(n * p * MAX_POWER)
	_fx_shoot.rpc(n, p)


@rpc("any_peer", "call_remote", "reliable")
func request_shoot(dir: Vector3, power: float) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() == str(name).to_int():
		shoot(dir, power)


func teleport_to(pos: Vector3) -> void:
	global_position = pos
	sync_pos = position
	_prev_pos = pos
	_fx_teleport.rpc(pos)


func sink_and_wait(hole_pos: Vector3) -> void:
	if is_sinking:
		return
	is_sinking = true
	linear_velocity = Vector3.ZERO
	freeze = true
	_fx_sink.rpc(hole_pos)


func reset_for_hole(pos: Vector3) -> void:
	freeze = false
	is_sinking = false
	spawn_pos = pos
	last_shot_pos = pos
	respawn(pos)


func respawn(pos: Vector3) -> void:
	global_position = pos
	sync_pos = position
	_prev_pos = pos
	linear_velocity = Vector3.ZERO
	_fx_respawn.rpc(pos)


func _reset_tween() -> Tween:
	if _anim_tween and _anim_tween.is_valid():
		_anim_tween.kill()
	_anim_tween = create_tween()
	return _anim_tween


@rpc("authority", "call_local", "unreliable")
func _fx_shoot(dir: Vector3, power: float) -> void:
	shot_taken.emit()
	var prev_mesh_basis := _mesh.global_transform.basis.orthonormalized()
	if dir.length_squared() > 0.0001:
		_squash.look_at(global_position + dir, Vector3.UP)
	_mesh.basis = _squash.global_transform.basis.orthonormalized().inverse() * prev_mesh_basis

	var s := 1.0 + 0.45 * power
	_squash.scale = Vector3(1.0 / sqrt(s), 1.0 / sqrt(s), s)
	var tw := _reset_tween()
	tw.tween_property(_squash, "scale", Vector3.ONE, 0.22).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	FX.sparks(get_parent(), global_position, Color.WHITE, 10)
	FX.play_sfx(get_parent(), "hit", 220.0, 85.0, 0.08, 0.35, 0.9 + power * 0.25)


@rpc("authority", "call_local", "unreliable")
func _fx_bounce(strength: float) -> void:
	var sq := 1.0 - 0.28 * strength
	_squash.scale = Vector3(1.0 / sq, sq, 1.0 / sq)
	var tw := _reset_tween()
	tw.tween_property(_squash, "scale", Vector3.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	FX.sparks(get_parent(), global_position, Color(1, 0.8, 0.3), 10)
	FX.play_sfx(get_parent(), "bounce", 420.0, 240.0, 0.045, 0.22 * strength, randf_range(0.92, 1.08))


@rpc("authority", "call_local", "reliable")
func _fx_teleport(pos: Vector3) -> void:
	global_position = pos
	sync_pos = position
	_prev_pos = pos
	FX.sparks(get_parent(), pos, Color(0.35, 0.9, 1.0), 16)
	FX.play_sfx(get_parent(), "portal", 340.0, 680.0, 0.16, 0.35)


@rpc("authority", "call_local", "reliable")
func _fx_sink(hole_pos: Vector3) -> void:
	is_sinking = true
	if _name_tag:
		_name_tag.visible = false
	var tw := _reset_tween().set_parallel(true)
	tw.tween_property(_visual, "global_position", hole_pos + Vector3(0, -0.6, 0), 0.75).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(_visual, "scale", Vector3.ZERO, 0.75).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_property(_visual, "rotation:y", _visual.rotation.y + TAU * 3.0, 0.75)
	FX.confetti(get_parent(), hole_pos)
	FX.play_sfx(get_parent(), "sink", 520.0, 880.0, 0.22, 0.4)


@rpc("authority", "call_local", "reliable")
func _fx_respawn(pos: Vector3) -> void:
	is_sinking = false
	if _name_tag:
		_name_tag.visible = (str(name).to_int() != multiplayer.get_unique_id())
	global_position = pos
	sync_pos = position
	_prev_pos = pos
	_play_pop_in()


func _play_pop_in() -> void:
	_visual.position = Vector3.ZERO
	_visual.rotation = Vector3.ZERO
	_visual.scale = Vector3.ZERO
	_squash.rotation = Vector3.ZERO
	_squash.scale = Vector3.ONE
	var tw := _reset_tween()
	tw.tween_property(_visual, "scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
