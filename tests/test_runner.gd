extends SceneTree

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
