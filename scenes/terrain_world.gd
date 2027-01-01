extends Node3D

const TerrainHeightmap := preload("res://scripts/terrain_heightmap.gd")

signal terrain_updated(land_cells: int, flat_cells: int, plateau_count: int, cursor_pos: Vector2i, cursor_height: float, brush_radius: int)

var heightmap: TerrainHeightmap = TerrainHeightmap.new(24, 24, 2.0)
var cursor_vertex: Vector2i = Vector2i(12, 12)
var brush_radius: int = 0
var _move_cooldown: float = 0.0
var _sculpt_cooldown: float = 0.0

var _terrain_mesh: MeshInstance3D = MeshInstance3D.new()
var _water_mesh: MeshInstance3D = MeshInstance3D.new()
var _cursor_mesh: MeshInstance3D = MeshInstance3D.new()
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
		float(heightmap.width) * heightmap.cell_size * 0.5,
		0.0,
		float(heightmap.depth) * heightmap.cell_size * 0.5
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
	var total_w: float = float(heightmap.width) * heightmap.cell_size
	var total_d: float = float(heightmap.depth) * heightmap.cell_size
	water_plane.size = Vector2(total_w, total_d)
	_water_mesh.mesh = water_plane
	_water_mesh.position = Vector3(total_w * 0.5, heightmap.waterline + 0.02, total_d * 0.5)
	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.15, 0.55, 0.9, 0.65)
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water_mat.roughness = 0.2
	_water_mesh.material_override = water_mat
	add_child(_water_mesh)

	var cursor_box := BoxMesh.new()
	cursor_box.size = Vector3(1.1, 0.35, 1.1)
	_cursor_mesh.mesh = cursor_box
	var cursor_mat := StandardMaterial3D.new()
	cursor_mat.albedo_color = Color("#FACC15")
	cursor_mat.emission_enabled = true
	cursor_mat.emission = Color("#FACC15")
	cursor_mat.emission_energy_multiplier = 0.8
	_cursor_mesh.material_override = cursor_mat
	add_child(_cursor_mesh)

func reset_world(seed_val: int = 42) -> void:
	heightmap.generate_island(seed_val)
	cursor_vertex = Vector2i(heightmap.width / 2, heightmap.depth / 2)
	refresh_visuals()

func _process(delta: float) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and not bool(gs.get("run_active")):
		return
	_move_cooldown = maxf(0.0, _move_cooldown - delta)
	_sculpt_cooldown = maxf(0.0, _sculpt_cooldown - delta)

	var move_dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if move_dir.length() > 0.25 and _move_cooldown <= 0.0:
		var step_x: int = 1 if move_dir.x > 0.35 else (-1 if move_dir.x < -0.35 else 0)
		var step_z: int = 1 if move_dir.y > 0.35 else (-1 if move_dir.y < -0.35 else 0)
		if step_x != 0 or step_z != 0:
			move_cursor(step_x, step_z)
			_move_cooldown = 0.07 if Input.is_action_pressed("action_turbo") else 0.13

	if _sculpt_cooldown <= 0.0:
		if Input.is_action_pressed("action_primary"):
			sculpt_raise()
			_sculpt_cooldown = 0.12 if Input.is_action_pressed("action_turbo") else 0.22
		elif Input.is_action_pressed("action_secondary"):
			sculpt_lower()
			_sculpt_cooldown = 0.12 if Input.is_action_pressed("action_turbo") else 0.22

func _unhandled_input(event: InputEvent) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and not bool(gs.get("run_active")):
		return
	if event.is_action_pressed("action_special"):
		brush_radius = (brush_radius + 1) % 3
		var am: Node = get_node_or_null("/root/AudioManager")
		if am != null:
			am.call("play_confirm")
		_emit_stats()

func move_cursor(dx: int, dz: int) -> void:
	cursor_vertex.x = clampi(cursor_vertex.x + dx, 0, heightmap.width)
	cursor_vertex.y = clampi(cursor_vertex.y + dz, 0, heightmap.depth)
	_update_cursor_transform()
	_emit_stats()

func sculpt_raise() -> bool:
	var changed: bool = heightmap.raise_at(cursor_vertex.x, cursor_vertex.y, brush_radius)
	if changed:
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null:
			gs.call("add_score", 10)
		var am: Node = get_node_or_null("/root/AudioManager")
		if am != null:
			am.call("play_confirm")
		refresh_visuals()
	return changed

func sculpt_lower() -> bool:
	var changed: bool = heightmap.lower_at(cursor_vertex.x, cursor_vertex.y, brush_radius)
	if changed:
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null:
			gs.call("add_score", 10)
		var am: Node = get_node_or_null("/root/AudioManager")
		if am != null:
			am.call("play_confirm")
		refresh_visuals()
	return changed

func refresh_visuals() -> void:
	_terrain_mesh.mesh = heightmap.build_mesh()
	_update_cursor_transform()
	_emit_stats()

func _update_cursor_transform() -> void:
	var h: float = heightmap.get_vertex_height(cursor_vertex.x, cursor_vertex.y)
	_cursor_mesh.position = Vector3(
		float(cursor_vertex.x) * heightmap.cell_size,
		h + 0.22,
		float(cursor_vertex.y) * heightmap.cell_size
	)
	var scale_factor: float = 1.0 + float(brush_radius) * 1.4
	_cursor_mesh.scale = Vector3(scale_factor, 1.0, scale_factor)

func _emit_stats() -> void:
	var plateaus: Array[Dictionary] = heightmap.detect_plateaus(1)
	var h: float = heightmap.get_vertex_height(cursor_vertex.x, cursor_vertex.y)
	terrain_updated.emit(
		heightmap.get_land_cell_count(),
		heightmap.get_flat_cell_count(),
		plateaus.size(),
		cursor_vertex,
		h,
		brush_radius
	)
