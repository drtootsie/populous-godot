extends Node3D

const SettlementGrid := preload("res://scripts/settlement_grid.gd")

signal settlement_stats_changed(population: int, counts: Dictionary, plateau_count: int, cursor_pos: Vector2i)

var grid: SettlementGrid = SettlementGrid.new(24, 24, 2.0)
var cursor_vertex: Vector2i = Vector2i(12, 12)
var _move_cooldown: float = 0.0
var _sculpt_cooldown: float = 0.0
var _sim_timer: float = 0.0

var _terrain_mesh: MeshInstance3D = MeshInstance3D.new()
var _water_mesh: MeshInstance3D = MeshInstance3D.new()
var _cursor_mesh: MeshInstance3D = MeshInstance3D.new()
var _buildings_root: Node3D = Node3D.new()
var _followers_root: Node3D = Node3D.new()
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
		float(grid.width) * grid.cell_size * 0.5,
		0.0,
		float(grid.depth) * grid.cell_size * 0.5
	)
	_camera.current = true
	add_child(_camera)
	_camera.look_at_from_position(map_center + Vector3(0.0, 26.0, 26.0), map_center, Vector3.UP)

func _setup_meshes() -> void:
	var terrain_mat := StandardMaterial3D.new()
	terrain_mat.vertex_color_use_as_albedo = true
	terrain_mat.roughness = 0.85
	_terrain_mesh.material_override = terrain_mat
	add_child(_terrain_mesh)

	var water_plane := PlaneMesh.new()
	var total_w: float = float(grid.width) * grid.cell_size
	var total_d: float = float(grid.depth) * grid.cell_size
	water_plane.size = Vector2(total_w, total_d)
	_water_mesh.mesh = water_plane
	_water_mesh.position = Vector3(total_w * 0.5, grid.waterline + 0.02, total_d * 0.5)
	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.15, 0.55, 0.9, 0.65)
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_water_mesh.material_override = water_mat
	add_child(_water_mesh)

	var cursor_box := BoxMesh.new()
	cursor_box.size = Vector3(1.1, 0.35, 1.1)
	_cursor_mesh.mesh = cursor_box
	var cursor_mat := StandardMaterial3D.new()
	cursor_mat.albedo_color = Color("#FACC15")
	cursor_mat.emission_enabled = true
	cursor_mat.emission = Color("#FACC15")
	_cursor_mesh.material_override = cursor_mat
	add_child(_cursor_mesh)

	add_child(_buildings_root)
	add_child(_followers_root)

func reset_world(seed_val: int = 42) -> void:
	grid.generate_island(seed_val)
	cursor_vertex = Vector2i(grid.width / 2, grid.depth / 2)
	refresh_all()

func _process(delta: float) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and not bool(gs.get("run_active")):
		return

	_move_cooldown = maxf(0.0, _move_cooldown - delta)
	_sculpt_cooldown = maxf(0.0, _sculpt_cooldown - delta)

	var move_dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if move_dir.length() > 0.25 and _move_cooldown <= 0.0:
		var sx: int = 1 if move_dir.x > 0.35 else (-1 if move_dir.x < -0.35 else 0)
		var sz: int = 1 if move_dir.y > 0.35 else (-1 if move_dir.y < -0.35 else 0)
		if sx != 0 or sz != 0:
			move_cursor(sx, sz)
			_move_cooldown = 0.07 if Input.is_action_pressed("action_turbo") else 0.13

	if _sculpt_cooldown <= 0.0:
		if Input.is_action_pressed("action_primary"):
			if grid.sculpt_delta(cursor_vertex.x, cursor_vertex.y, 1.0, 0):
				_on_sculpted()
			_sculpt_cooldown = 0.18
		elif Input.is_action_pressed("action_secondary"):
			if grid.sculpt_delta(cursor_vertex.x, cursor_vertex.y, -1.0, 0):
				_on_sculpted()
			_sculpt_cooldown = 0.18

	var sim_step: float = delta * (3.0 if Input.is_action_pressed("action_turbo") else 1.0)
	_sim_timer += sim_step
	if _sim_timer >= 0.35:
		var res: Dictionary = grid.step_simulation(_sim_timer)
		_sim_timer = 0.0
		var built: int = res["built"] as int
		var upgraded: int = res["upgraded"] as int
		if built > 0 or upgraded > 0:
			if gs != null:
				gs.call("add_score", built * 25 + upgraded * 50)
		_rebuild_entities()
		_emit_stats()

func _unhandled_input(event: InputEvent) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and not bool(gs.get("run_active")):
		return
	if event.is_action_pressed("action_special"):
		var cx: int = clampi(cursor_vertex.x, 0, grid.width - 1)
		var cz: int = clampi(cursor_vertex.y, 0, grid.depth - 1)
		grid.spawn_follower(Vector2i(cx, cz), 0)
		_rebuild_entities()
		_emit_stats()

func move_cursor(dx: int, dz: int) -> void:
	cursor_vertex.x = clampi(cursor_vertex.x + dx, 0, grid.width)
	cursor_vertex.y = clampi(cursor_vertex.y + dz, 0, grid.depth)
	_update_cursor_transform()
	_emit_stats()

func _on_sculpted() -> void:
	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null:
		am.call("play_confirm")
	refresh_all()

func refresh_all() -> void:
	_terrain_mesh.mesh = grid.build_terrain_mesh()
	_update_cursor_transform()
	_rebuild_entities()
	_emit_stats()

func _update_cursor_transform() -> void:
	var h: float = grid.get_vertex_height(cursor_vertex.x, cursor_vertex.y)
	_cursor_mesh.position = Vector3(
		float(cursor_vertex.x) * grid.cell_size,
		h + 0.22,
		float(cursor_vertex.y) * grid.cell_size
	)

func _rebuild_entities() -> void:
	for child: Node in _buildings_root.get_children():
		child.queue_free()
	for child: Node in _followers_root.get_children():
		child.queue_free()

	for s_val: Variant in grid.settlements.values():
		var s: Dictionary = s_val as Dictionary
		var cell: Vector2i = s["cell"] as Vector2i
		var tier: int = s["tier"] as int
		var h: float = grid.get_vertex_height(cell.x, cell.y)
		var b_node := MeshInstance3D.new()
		var mat := StandardMaterial3D.new()
		match tier:
			SettlementGrid.BuildingTier.TENT:
				var cone := CylinderMesh.new()
				cone.top_radius = 0.05
				cone.bottom_radius = 0.6
				cone.height = 0.9
				b_node.mesh = cone
				mat.albedo_color = Color("#F59E0B")
			SettlementGrid.BuildingTier.HUT:
				var box := BoxMesh.new()
				box.size = Vector3(1.1, 1.0, 1.1)
				b_node.mesh = box
				mat.albedo_color = Color("#EA580C")
			SettlementGrid.BuildingTier.FARM:
				var farm := BoxMesh.new()
				farm.size = Vector3(1.4, 0.7, 1.4)
				b_node.mesh = farm
				mat.albedo_color = Color("#EAB308")
			SettlementGrid.BuildingTier.CASTLE:
				var castle := BoxMesh.new()
				castle.size = Vector3(1.5, 2.0, 1.5)
				b_node.mesh = castle
				mat.albedo_color = Color("#CBD5E1")
		b_node.material_override = mat
		b_node.position = Vector3(
			(float(cell.x) + 0.5) * grid.cell_size,
			h + 0.5,
			(float(cell.y) + 0.5) * grid.cell_size
		)
		_buildings_root.add_child(b_node)

	for f: Dictionary in grid.followers:
		var cell: Vector2i = f["cell"] as Vector2i
		var h: float = grid.get_vertex_height(cell.x, cell.y)
		var f_node := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = 0.2
		cap.height = 0.6
		f_node.mesh = cap
		var f_mat := StandardMaterial3D.new()
		f_mat.albedo_color = Color("#38BDF8")
		f_node.material_override = f_mat
		f_node.position = Vector3(
			(float(cell.x) + 0.5) * grid.cell_size,
			h + 0.45,
			(float(cell.y) + 0.5) * grid.cell_size
		)
		_followers_root.add_child(f_node)

func _emit_stats() -> void:
	settlement_stats_changed.emit(
		grid.get_total_population(),
		grid.get_settlement_counts(),
		grid.count_plateaus(),
		cursor_vertex
	)
