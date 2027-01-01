extends SceneTree

const TerrainHeightmap := preload("res://scripts/terrain_heightmap.gd")
const TerrainWorld := preload("res://scenes/terrain_world.gd")
const SettlementGrid := preload("res://scripts/settlement_grid.gd")
const SettlementWorld := preload("res://scenes/settlement_world.gd")
const MiracleArena := preload("res://scripts/miracle_arena.gd")
const MiracleWorld := preload("res://scenes/miracle_world.gd")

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
		"test_follower_auto_builds_tent_on_flat_ground",
		"test_settlement_upgrades_tent_hut_farm_castle_by_plateau_size",
		"test_settlement_blocked_on_sloped_or_underwater_cell",
		"test_sculpting_destroys_settlement_when_unflattened",
		"test_settlement_world_instantiates_and_moves",
		"test_papal_magnet_rallies_player_followers",
		"test_earthquake_and_volcano_destroy_rival_settlements",
		"test_flood_raises_and_restores_waterline",
		"test_armageddon_triggers_clash_and_victory",
		"test_miracle_world_cycles_and_casts",
	]:
		if call(t) != true:
			failed += 1
			push_error("FAIL %s" % t)
	print("Results: %d passed, 0 failed" % passed if failed == 0 else "Results: %d passed, %d failed" % [passed, failed])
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

func test_follower_auto_builds_tent_on_flat_ground() -> bool:
	var sg := SettlementGrid.new(10, 10, 2.0)
	sg.flatten_rect(3, 3, 2, 2, 2.0)
	sg.spawn_follower(Vector2i(4, 4), 0)
	var res: Dictionary = sg.step_simulation(0.5)
	var built: int = res["built"] as int
	assert_true(built == 1, "Follower auto-built 1 tent on flat cell")
	var counts: Dictionary = sg.get_settlement_counts()
	var tents: int = counts["tents"] as int
	assert_true(tents == 1, "Settlement count has 1 tent")
	return true

func test_settlement_upgrades_tent_hut_farm_castle_by_plateau_size() -> bool:
	var sg := SettlementGrid.new(12, 12, 2.0)
	# 3x2 = 6 flat cells -> enough for CASTLE (min 6)
	sg.flatten_rect(3, 3, 3, 2, 2.0)
	sg.spawn_follower(Vector2i(4, 4), 0)
	for i: int in range(60):
		sg.step_simulation(1.0)
	var s: Dictionary = sg.settlements[Vector2i(4, 4)] as Dictionary
	var tier: int = s["tier"] as int
	assert_true(tier == SettlementGrid.BuildingTier.CASTLE, "6-cell plateau upgraded settlement all the way to Stone Castle")

	# Small 1-cell plateau should cap at TENT
	var sg_small := SettlementGrid.new(8, 8, 2.0)
	sg_small.flatten_rect(2, 2, 1, 1, 2.0)
	sg_small.spawn_follower(Vector2i(2, 2), 0)
	for i: int in range(30):
		sg_small.step_simulation(1.0)
	var s_small: Dictionary = sg_small.settlements[Vector2i(2, 2)] as Dictionary
	var small_tier: int = s_small["tier"] as int
	assert_true(small_tier == SettlementGrid.BuildingTier.TENT, "1-cell plateau remains a Tent")
	return true

func test_settlement_blocked_on_sloped_or_underwater_cell() -> bool:
	var sg := SettlementGrid.new(8, 8, 2.0)
	# Underwater cell (height 0 <= waterline 1.0)
	sg.spawn_follower(Vector2i(1, 1), 0)
	# Sloped cell (only 1 corner raised)
	sg.set_vertex_height(4, 4, 3.0)
	sg.spawn_follower(Vector2i(4, 4), 0)
	var res: Dictionary = sg.step_simulation(0.5)
	var built: int = res["built"] as int
	assert_true(built == 0, "No settlements built on underwater or sloped cells")
	return true

func test_sculpting_destroys_settlement_when_unflattened() -> bool:
	var sg := SettlementGrid.new(8, 8, 2.0)
	sg.flatten_rect(2, 2, 2, 2, 2.0)
	sg.spawn_follower(Vector2i(2, 2), 0)
	sg.step_simulation(0.5)
	assert_true(sg.settlements.has(Vector2i(2, 2)), "Settlement exists before sculpting")
	sg.sculpt_delta(2, 2, -1.0, 0)
	assert_true(not sg.settlements.has(Vector2i(2, 2)), "Settlement destroyed when corner vertex lowered")
	return true

func test_settlement_world_instantiates_and_moves() -> bool:
	var world := SettlementWorld.new()
	root.add_child(world)
	world.move_cursor(1, -2)
	assert_true(world.cursor_vertex == Vector2i(13, 10), "SettlementWorld cursor moved")
	assert_true(world.grid.followers.size() >= 3, "Initial followers spawned")
	world.queue_free()
	return true

func test_papal_magnet_rallies_player_followers() -> bool:
	var arena := MiracleArena.new(24, 24, 2.0)
	arena.setup_arena(10)
	var target := Vector2i(14, 11)
	assert_true(arena.cast_miracle(MiracleArena.MiracleType.PAPAL_MAGNET, target), "Papal magnet cast succeeded")
	assert_true(arena.papal_magnet_cell == target, "Papal magnet cell updated")
	for i: int in range(15):
		arena.step_simulation(0.6)
	var moved_closer: bool = false
	for f: Dictionary in arena.followers:
		if (f["tribe"] as int) == MiracleArena.Tribe.PLAYER:
			var fcell: Vector2i = f["cell"] as Vector2i
			if fcell.x > 6:
				moved_closer = true
				break
	assert_true(moved_closer, "Player followers rallied east toward Papal Magnet")
	return true

func test_earthquake_and_volcano_destroy_rival_settlements() -> bool:
	var arena := MiracleArena.new(24, 24, 2.0)
	arena.setup_arena(10)
	arena.mana = 200.0
	var initial_rival: int = arena.get_tribe_settlement_count(MiracleArena.Tribe.RIVAL)
	assert_true(initial_rival == 2, "Rival starts with 2 settlements")
	assert_true(arena.cast_miracle(MiracleArena.MiracleType.EARTHQUAKE, Vector2i(19, 11)), "Earthquake cast succeeded")
	assert_true(arena.get_tribe_settlement_count(MiracleArena.Tribe.RIVAL) < initial_rival, "Earthquake destroyed rival settlement(s)")

	arena.setup_arena(10)
	arena.mana = 200.0
	assert_true(arena.cast_miracle(MiracleArena.MiracleType.VOLCANO, Vector2i(19, 11)), "Volcano cast succeeded")
	assert_true(arena.get_vertex_height(19, 11) >= 6.0, "Volcano raised volcanic peak")
	assert_true(arena.get_tribe_settlement_count(MiracleArena.Tribe.RIVAL) == 0, "Volcano wiped out rival plateau settlements")
	return true

func test_flood_raises_and_restores_waterline() -> bool:
	var arena := MiracleArena.new(24, 24, 2.0)
	arena.setup_arena(10)
	arena.mana = 200.0
	assert_true(arena.cast_miracle(MiracleArena.MiracleType.FLOOD, Vector2i(12, 12)), "Flood cast succeeded")
	assert_true(arena.waterline > arena.base_waterline, "Flood raised waterline")
	assert_true(arena.get_tribe_settlement_count(MiracleArena.Tribe.RIVAL) == 0, "Low-lying rival settlements submerged by flood")
	for i: int in range(20):
		arena.step_simulation(0.5)
	assert_true(is_equal_approx(arena.waterline, arena.base_waterline), "Waterline restored after flood timer")
	return true

func test_armageddon_triggers_clash_and_victory() -> bool:
	var arena := MiracleArena.new(24, 24, 2.0)
	arena.setup_arena(10)
	arena.mana = 200.0
	# Clear rival settlements so follower clash decides Armageddon
	arena.settlements.erase(Vector2i(19, 11))
	arena.settlements.erase(Vector2i(20, 12))
	assert_true(arena.cast_miracle(MiracleArena.MiracleType.ARMAGEDDON, Vector2i(12, 12)), "Armageddon cast succeeded")
	assert_true(arena.armageddon_active, "Armageddon flag active")
	for i: int in range(80):
		arena.step_simulation(0.4)
		if arena.winner_tribe != -1:
			break
	assert_true(arena.winner_tribe == MiracleArena.Tribe.PLAYER, "Player won Armageddon showdown")
	return true

func test_miracle_world_cycles_and_casts() -> bool:
	var world := MiracleWorld.new()
	root.add_child(world)
	world.cycle_miracle()
	assert_true(world.selected_miracle == MiracleArena.MiracleType.EARTHQUAKE, "Cycle miracle advanced to Earthquake")
	world.move_cursor(2, 0)
	assert_true(world.cursor_cell == Vector2i(14, 12), "MiracleWorld cursor moved")
	assert_true(world.cast_selected_miracle(), "MiracleWorld cast selected miracle")
	world.queue_free()
	return true
