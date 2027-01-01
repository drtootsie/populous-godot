extends SceneTree

const TerrainHeightmap := preload("res://scripts/terrain_heightmap.gd")
const TerrainWorld := preload("res://scenes/terrain_world.gd")

var passed: int = 0
var failed: int = 0

func _initialize() -> void:
	await process_frame
	for t: String in [
		"test_autoloads",
		"test_input_actions",
		"test_main_scene_instantiates",
		"test_heightmap_island_generation",
		"test_sculpt_raise_lower_and_slope_constraints",
		"test_waterline_and_cell_classification",
		"test_plateau_detection_regions",
		"test_terrain_mesh_and_world_controls",
	]:
		if call(t) != true:
			failed += 1
			push_error("FAIL %s" % t)
	print("Results: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

func assert_true(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s" % label)

func test_autoloads() -> bool:
	var gs := root.get_node_or_null("GameState")
	var am := root.get_node_or_null("AudioManager")
	assert_true(gs != null, "GameState autoload present")
	assert_true(am != null, "AudioManager autoload present")
	gs.start_new_run(42)
	assert_true(gs.run_active and gs.run_seed == 42, "GameState start_new_run works")
	return true

func test_input_actions() -> bool:
	for action: String in ["move_left", "move_right", "move_up", "move_down", "action_primary", "action_secondary", "action_special", "action_turbo", "pause"]:
		assert_true(InputMap.has_action(action), "InputMap has %s" % action)
	return true

func test_main_scene_instantiates() -> bool:
	var packed := load("res://scenes/main.tscn") as PackedScene
	assert_true(packed != null, "main.tscn loads")
	var inst := packed.instantiate()
	root.add_child(inst)
	assert_true(inst != null, "main.tscn instantiates")
	inst.queue_free()
	return true

func test_heightmap_island_generation() -> bool:
	var hm := TerrainHeightmap.new(12, 12, 2.0)
	hm.generate_island(101)
	assert_true(hm.get_land_cell_count() > 0, "Island has dry/coastal land cells")
	assert_true(hm.get_flat_cell_count() >= 4, "Island has starting flat plateau cells")
	assert_true(hm.is_underwater_vertex(0, 0), "Corner vertex is underwater")
	return true

func test_sculpt_raise_lower_and_slope_constraints() -> bool:
	var hm := TerrainHeightmap.new(8, 8, 2.0)
	# Raise center 4 times -> peak at 4.0, neighbors must step smoothly by <= 1.0
	for i: int in range(4):
		assert_true(hm.raise_at(4, 4, 0), "Raise step %d succeeded" % i)
	assert_true(is_equal_approx(hm.get_vertex_height(4, 4), 4.0), "Center reached height 4.0")
	assert_true(absf(hm.get_vertex_height(4, 4) - hm.get_vertex_height(3, 4)) <= 1.001, "Slope constraint enforced on west neighbor")
	assert_true(absf(hm.get_vertex_height(3, 4) - hm.get_vertex_height(2, 4)) <= 1.001, "Slope constraint propagated to 2-away neighbor")
	assert_true(hm.lower_at(4, 4, 0), "Lower at peak succeeded")
	assert_true(is_equal_approx(hm.get_vertex_height(4, 4), 3.0), "Peak lowered to 3.0")
	return true

func test_waterline_and_cell_classification() -> bool:
	var hm := TerrainHeightmap.new(6, 6, 2.0)
	hm.waterline = 1.0
	assert_true(hm.is_cell_submerged(0, 0), "Zero-height cell is submerged")
	assert_true(not hm.is_cell_dry(0, 0), "Zero-height cell is not dry")
	for vx: int in range(2, 4):
		for vz: int in range(2, 4):
			hm.set_vertex_height(vx, vz, 2.0)
	assert_true(hm.is_cell_dry(2, 2), "Raised cell (2,2) is dry")
	assert_true(hm.is_cell_flat(2, 2), "Uniform raised cell (2,2) is flat")
	return true

func test_plateau_detection_regions() -> bool:
	var hm := TerrainHeightmap.new(8, 8, 2.0)
	hm.waterline = 1.0
	# Create a 2x2 flat plateau at height 2.0
	for vx: int in range(2, 5):
		for vz: int in range(2, 5):
			hm.set_vertex_height(vx, vz, 2.0)
	var plateaus: Array[Dictionary] = hm.detect_plateaus(2)
	assert_true(plateaus.size() == 1, "Detected exactly 1 multi-cell plateau")
	var p: Dictionary = plateaus[0]
	var p_size: int = p["size"] as int
	assert_true(p_size == 4, "2x2 plateau has 4 cells")
	var lookup: Dictionary = hm.get_plateau_at(2, 2)
	assert_true(not lookup.is_empty(), "get_plateau_at finds plateau")
	return true

func test_terrain_mesh_and_world_controls() -> bool:
	var hm := TerrainHeightmap.new(8, 8, 2.0)
	hm.generate_island(7)
	var mesh: ArrayMesh = hm.build_mesh()
	assert_true(mesh != null and mesh.get_surface_count() == 1, "ArrayMesh built with 1 surface")
	var world := TerrainWorld.new()
	root.add_child(world)
	world.move_cursor(2, 1)
	assert_true(world.cursor_vertex == Vector2i(14, 13), "TerrainWorld cursor moved")
	var raised: bool = world.sculpt_raise()
	assert_true(raised, "TerrainWorld sculpt_raise modified terrain")
	world.queue_free()
	return true
