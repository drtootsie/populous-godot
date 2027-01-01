extends Node3D

const MiracleArena := preload("res://scripts/miracle_arena.gd")

signal arena_updated(mana: float, miracle_name: String, player_pop: int, rival_pop: int, winner: int, flood_active: bool, armageddon_active: bool)

var arena: MiracleArena = MiracleArena.new(24, 24, 2.0)
var cursor_cell: Vector2i = Vector2i(12, 12)
var selected_miracle: int = MiracleArena.MiracleType.PAPAL_MAGNET
var _move_cooldown: float = 0.0
var _sim_timer: float = 0.0

var _terrain_mesh: MeshInstance3D = MeshInstance3D.new()
var _water_mesh: MeshInstance3D = MeshInstance3D.new()
var _cursor_mesh: MeshInstance3D = MeshInstance3D.new()
var _magnet_mesh: MeshInstance3D = MeshInstance3D.new()
var _entities_root: Node3D = Node3D.new()
var _camera: Camera3D = Camera3D.new()

func _ready() -> void:
	_setup_environment()
	_setup_meshes()
	var gs: Node = get_node_or_null("/root/GameState")
	var initial_seed: int = int(gs.get("run_seed")) if gs != null and int(gs.get("run_seed")) > 0 else 42
	reset_world(initial_seed)

func _setup_environment() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, 35.0, 0.0)
	sun.light_energy = 1.2
	add_child(sun)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0F172A")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#94A3B8")
	env.ambient_light_energy = 0.45
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var map_center := Vector3(
		float(arena.width) * arena.cell_size * 0.5,
		0.0,
		float(arena.depth) * arena.cell_size * 0.5
	)
	_camera.current = true
	add_child(_camera)
	_camera.look_at_from_position(map_center + Vector3(0.0, 28.0, 28.0), map_center, Vector3.UP)

func _setup_meshes() -> void:
	var terrain_mat := StandardMaterial3D.new()
	terrain_mat.vertex_color_use_as_albedo = true
	terrain_mat.roughness = 0.85
	_terrain_mesh.material_override = terrain_mat
	add_child(_terrain_mesh)

	var water_plane := PlaneMesh.new()
	var total_w: float = float(arena.width) * arena.cell_size
	var total_d: float = float(arena.depth) * arena.cell_size
	water_plane.size = Vector2(total_w, total_d)
	_water_mesh.mesh = water_plane
	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.15, 0.55, 0.9, 0.65)
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_water_mesh.material_override = water_mat
	add_child(_water_mesh)

	var cursor_box := BoxMesh.new()
	cursor_box.size = Vector3(1.5, 0.35, 1.5)
	_cursor_mesh.mesh = cursor_box
	var cursor_mat := StandardMaterial3D.new()
	cursor_mat.albedo_color = Color("#FACC15")
	cursor_mat.emission_enabled = true
	cursor_mat.emission = Color("#FACC15")
	_cursor_mesh.material_override = cursor_mat
	add_child(_cursor_mesh)

	var magnet_cyl := CylinderMesh.new()
	magnet_cyl.top_radius = 0.15
	magnet_cyl.bottom_radius = 0.45
	magnet_cyl.height = 2.6
	_magnet_mesh.mesh = magnet_cyl
	var magnet_mat := StandardMaterial3D.new()
	magnet_mat.albedo_color = Color("#38BDF8")
	magnet_mat.emission_enabled = true
	magnet_mat.emission = Color("#38BDF8")
	_magnet_mesh.material_override = magnet_mat
	_magnet_mesh.visible = false
	add_child(_magnet_mesh)

	add_child(_entities_root)

func reset_world(seed_val: int = 42) -> void:
	arena.setup_arena(seed_val)
	cursor_cell = Vector2i(arena.width / 2, arena.depth / 2)
	selected_miracle = MiracleArena.MiracleType.PAPAL_MAGNET
	refresh_all()

func _process(delta: float) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and not bool(gs.get("run_active")):
		return

	_move_cooldown = maxf(0.0, _move_cooldown - delta)
	var move_dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if move_dir.length() > 0.25 and _move_cooldown <= 0.0:
		var sx: int = 1 if move_dir.x > 0.35 else (-1 if move_dir.x < -0.35 else 0)
		var sz: int = 1 if move_dir.y > 0.35 else (-1 if move_dir.y < -0.35 else 0)
		if sx != 0 or sz != 0:
			move_cursor(sx, sz)
			_move_cooldown = 0.07 if Input.is_action_pressed("action_turbo") else 0.13

	var sim_step: float = delta * (3.0 if Input.is_action_pressed("action_turbo") else 1.0)
	_sim_timer += sim_step
	if _sim_timer >= 0.25:
		arena.step_simulation(_sim_timer)
		_sim_timer = 0.0
		_update_water_transform()
		_rebuild_entities()
		_emit_stats()

func _unhandled_input(event: InputEvent) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and not bool(gs.get("run_active")):
		return
	if event.is_action_pressed("action_primary"):
		cast_selected_miracle()
	elif event.is_action_pressed("action_secondary"):
		cycle_miracle()
	elif event.is_action_pressed("action_special"):
		if arena.cast_miracle(MiracleArena.MiracleType.PAPAL_MAGNET, cursor_cell):
			_on_miracle_cast()

func move_cursor(dx: int, dz: int) -> void:
	cursor_cell.x = clampi(cursor_cell.x + dx, 0, arena.width - 1)
	cursor_cell.y = clampi(cursor_cell.y + dz, 0, arena.depth - 1)
	_update_cursor_transform()

func cycle_miracle() -> void:
	selected_miracle = (selected_miracle + 1) % 5
	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null:
		am.call("play_confirm")
	_emit_stats()

func cast_selected_miracle() -> bool:
	var ok: bool = arena.cast_miracle(selected_miracle, cursor_cell)
	if ok:
		_on_miracle_cast()
	return ok

func _on_miracle_cast() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.call("add_score", 30)
	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null:
		am.call("play_confirm")
	refresh_all()

func refresh_all() -> void:
	_terrain_mesh.mesh = arena.build_terrain_mesh()
	_update_water_transform()
	_update_cursor_transform()
	_rebuild_entities()
	_emit_stats()

func _update_water_transform() -> void:
	var total_w: float = float(arena.width) * arena.cell_size
	var total_d: float = float(arena.depth) * arena.cell_size
	_water_mesh.position = Vector3(total_w * 0.5, arena.waterline + 0.02, total_d * 0.5)

func _update_cursor_transform() -> void:
	var h: float = arena.get_vertex_height(cursor_cell.x, cursor_cell.y)
	_cursor_mesh.position = Vector3(
		(float(cursor_cell.x) + 0.5) * arena.cell_size,
		h + 0.25,
		(float(cursor_cell.y) + 0.5) * arena.cell_size
	)
	if arena.papal_magnet_cell.x >= 0:
		var mh: float = arena.get_vertex_height(arena.papal_magnet_cell.x, arena.papal_magnet_cell.y)
		_magnet_mesh.position = Vector3(
			(float(arena.papal_magnet_cell.x) + 0.5) * arena.cell_size,
			mh + 1.3,
			(float(arena.papal_magnet_cell.y) + 0.5) * arena.cell_size
		)
		_magnet_mesh.visible = true
	else:
		_magnet_mesh.visible = false

func _rebuild_entities() -> void:
	for child: Node in _entities_root.get_children():
		child.queue_free()

	for cell_key: Vector2i in arena.settlements.keys():
		var s: Dictionary = arena.settlements[cell_key] as Dictionary
		var tribe: int = s["tribe"] as int
		var h: float = arena.get_vertex_height(cell_key.x, cell_key.y)
		var b := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.2, 1.2, 1.2)
		b.mesh = box
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("#2563EB") if tribe == MiracleArena.Tribe.PLAYER else Color("#DC2626")
		b.material_override = mat
		b.position = Vector3((float(cell_key.x) + 0.5) * arena.cell_size, h + 0.6, (float(cell_key.y) + 0.5) * arena.cell_size)
		_entities_root.add_child(b)

	for f: Dictionary in arena.followers:
		var cell: Vector2i = f["cell"] as Vector2i
		var tribe: int = f["tribe"] as int
		var h: float = arena.get_vertex_height(cell.x, cell.y)
		var node := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = 0.22
		cap.height = 0.65
		node.mesh = cap
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("#60A5FA") if tribe == MiracleArena.Tribe.PLAYER else Color("#F87171")
		node.material_override = mat
		node.position = Vector3((float(cell.x) + 0.5) * arena.cell_size, h + 0.45, (float(cell.y) + 0.5) * arena.cell_size)
		_entities_root.add_child(node)

func _emit_stats() -> void:
	var m_name: String = str(MiracleArena.MIRACLE_NAMES.get(selected_miracle, "Papal Magnet"))
	arena_updated.emit(
		arena.mana,
		m_name,
		arena.get_tribe_follower_count(MiracleArena.Tribe.PLAYER),
		arena.get_tribe_follower_count(MiracleArena.Tribe.RIVAL),
		arena.winner_tribe,
		arena.flood_timer > 0.0,
		arena.armageddon_active
	)
