extends Control

const SettlementWorld := preload("res://scenes/settlement_world.gd")

@onready var _title_label: Label = Label.new()
@onready var _status_label: Label = Label.new()
@onready var _hud_label: Label = Label.new()
@onready var _controls_label: Label = Label.new()
@onready var _start_btn: Button = Button.new()
@onready var _menu_overlay: CenterContainer = CenterContainer.new()
@onready var _world: SettlementWorld = SettlementWorld.new()

func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#0F172A")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var vp_container := SubViewportContainer.new()
	vp_container.stretch = true
	vp_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(vp_container)

	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp_container.add_child(vp)
	vp.add_child(_world)
	_world.settlement_stats_changed.connect(_on_stats_changed)

	var hud_panel := PanelContainer.new()
	hud_panel.position = Vector2(16, 16)
	add_child(hud_panel)

	var hud_vbox := VBoxContainer.new()
	hud_vbox.add_theme_constant_override("separation", 6)
	hud_panel.add_child(hud_vbox)

	_hud_label.text = "Pop: 0 | Tents: 0 Huts: 0 Farms: 0 Castles: 0 | Plateaus: 0"
	hud_vbox.add_child(_hud_label)

	_controls_label.text = "Stick/D-Pad: Move | A/Space: Raise | B/E: Lower | X/Q: Spawn Follower | RB/Shift: Fast Sim | Start/Esc: Menu"
	hud_vbox.add_child(_controls_label)

	_menu_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_menu_overlay)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 18)
	_menu_overlay.add_child(vbox)

	_title_label.text = "Populous Godot"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", 42)
	vbox.add_child(_title_label)

	var sub := Label.new()
	sub.text = "Auto-Building Settlements — Tents, Huts, Farms & Stone Castles"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub)

	_status_label.text = "Press A / Space to start run"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_status_label)

	_start_btn.text = "Start Run (Gamepad A)"
	_start_btn.pressed.connect(_on_start_pressed)
	vbox.add_child(_start_btn)
	_start_btn.grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and GameState.run_active:
		_menu_overlay.visible = not _menu_overlay.visible
		if _menu_overlay.visible:
			_start_btn.grab_focus()
	elif event.is_action_pressed("action_primary") and _menu_overlay.visible:
		_on_start_pressed()

func _on_start_pressed() -> void:
	GameState.start_new_run()
	AudioManager.play_confirm()
	_world.reset_world(GameState.run_seed)
	_menu_overlay.visible = false
	_status_label.text = "Run active | Seed: %d | Score: %d" % [GameState.run_seed, GameState.score]

func _on_stats_changed(population: int, counts: Dictionary, plateau_count: int, cursor_pos: Vector2i) -> void:
	var tents: int = counts["tents"] as int
	var huts: int = counts["huts"] as int
	var farms: int = counts["farms"] as int
	var castles: int = counts["castles"] as int
	_hud_label.text = "Pop: %d | Tents: %d Huts: %d Farms: %d Castles: %d | Plateaus: %d | Cursor: (%d, %d)" % [
		population, tents, huts, farms, castles, plateau_count, cursor_pos.x, cursor_pos.y
	]
