extends SceneTree

const SettlementGrid := preload("res://scripts/settlement_grid.gd")
const SettlementWorld := preload("res://scenes/settlement_world.gd")

var passed: int = 0
var failed: int = 0

func _initialize() -> void:
	await process_frame
	for t: String in [
		"test_autoloads",
		"test_input_actions",
		"test_main_scene_instantiates",
		"test_follower_auto_builds_tent_on_flat_ground",
		"test_settlement_upgrades_tent_hut_farm_castle_by_plateau_size",
		"test_settlement_blocked_on_sloped_or_underwater_cell",
		"test_sculpting_destroys_settlement_when_unflattened",
		"test_settlement_world_instantiates_and_moves",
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
