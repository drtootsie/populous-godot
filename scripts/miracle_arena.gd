extends RefCounted

enum Tribe {
	PLAYER = 0,
	RIVAL = 1,
}

enum MiracleType {
	PAPAL_MAGNET = 0,
	EARTHQUAKE = 1,
	VOLCANO = 2,
	FLOOD = 3,
	ARMAGEDDON = 4,
}

const MIRACLE_NAMES: Dictionary = {
	MiracleType.PAPAL_MAGNET: "Papal Magnet",
	MiracleType.EARTHQUAKE: "Earthquake",
	MiracleType.VOLCANO: "Volcano",
	MiracleType.FLOOD: "Flood",
	MiracleType.ARMAGEDDON: "Armageddon",
}

const MIRACLE_COSTS: Dictionary = {
	MiracleType.PAPAL_MAGNET: 20.0,
	MiracleType.EARTHQUAKE: 35.0,
	MiracleType.VOLCANO: 55.0,
	MiracleType.FLOOD: 60.0,
	MiracleType.ARMAGEDDON: 100.0,
}

var width: int = 24
var depth: int = 24
var cell_size: float = 2.0
var base_waterline: float = 1.0
var waterline: float = 1.0
var min_height: float = 0.0
var max_height: float = 9.0
var heights: PackedFloat32Array = PackedFloat32Array()

var mana: float = 100.0
var max_mana: float = 200.0
var papal_magnet_cell: Vector2i = Vector2i(-1, -1)
var flood_timer: float = 0.0
var armageddon_active: bool = false
var winner_tribe: int = -1

# cell Vector2i -> { "tribe": int, "hp": int }
var settlements: Dictionary = {}
# Array of { "id": int, "cell": Vector2i, "tribe": int, "hp": int, "move_timer": float }
var followers: Array[Dictionary] = []
var _next_id: int = 1
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

func _init(p_width: int = 24, p_depth: int = 24, p_cell_size: float = 2.0) -> void:
	width = maxi(6, p_width)
	depth = maxi(6, p_depth)
	cell_size = maxf(0.5, p_cell_size)
	heights.resize((width + 1) * (depth + 1))
	heights.fill(0.0)
	_rng.seed = 42

func _v_idx(vx: int, vz: int) -> int:
	return vz * (width + 1) + vx

func is_valid_vertex(vx: int, vz: int) -> bool:
	return vx >= 0 and vx <= width and vz >= 0 and vz <= depth

func is_valid_cell(cx: int, cz: int) -> bool:
	return cx >= 0 and cx < width and cz >= 0 and cz < depth

func get_vertex_height(vx: int, vz: int) -> float:
	if not is_valid_vertex(vx, vz):
		return min_height
	return heights[_v_idx(vx, vz)]

func set_vertex_height(vx: int, vz: int, value: float) -> void:
	if not is_valid_vertex(vx, vz):
		return
	heights[_v_idx(vx, vz)] = clampf(value, min_height, max_height)

func flatten_rect(start_cx: int, start_cz: int, rect_w: int, rect_d: int, h: float) -> void:
	for vz: int in range(start_cz, start_cz + rect_d + 1):
		for vx: int in range(start_cx, start_cx + rect_w + 1):
			set_vertex_height(vx, vz, h)

func is_cell_dry(cx: int, cz: int) -> bool:
	if not is_valid_cell(cx, cz):
		return false
	return (
		get_vertex_height(cx, cz) > waterline
		and get_vertex_height(cx + 1, cz) > waterline
		and get_vertex_height(cx + 1, cz + 1) > waterline
		and get_vertex_height(cx, cz + 1) > waterline
	)

func is_cell_flat(cx: int, cz: int) -> bool:
	if not is_cell_dry(cx, cz):
		return false
	var h0: float = get_vertex_height(cx, cz)
	return (
		is_equal_approx(get_vertex_height(cx + 1, cz), h0)
		and is_equal_approx(get_vertex_height(cx + 1, cz + 1), h0)
		and is_equal_approx(get_vertex_height(cx, cz + 1), h0)
	)

func setup_arena(seed_val: int = 42) -> void:
	_rng.seed = seed_val
	settlements.clear()
	followers.clear()
	_next_id = 1
	waterline = base_waterline
	mana = 100.0
	papal_magnet_cell = Vector2i(-1, -1)
	flood_timer = 0.0
	armageddon_active = false
	winner_tribe = -1

	# Create a broad central landmass above waterline
	for vz: int in range(depth + 1):
		for vx: int in range(width + 1):
			var edge: bool = vx <= 1 or vx >= width - 1 or vz <= 1 or vz >= depth - 1
			set_vertex_height(vx, vz, 0.0 if edge else 2.0)

	# Player plateau (West)
	var py: int = depth / 2 - 1
	flatten_rect(3, py, 3, 2, 3.0)
	settlements[Vector2i(4, py)] = {"tribe": Tribe.PLAYER, "hp": 3}
	settlements[Vector2i(5, py + 1)] = {"tribe": Tribe.PLAYER, "hp": 3}
	for i: int in range(5):
		spawn_follower(Vector2i(4 + (i % 2), py + (i / 2) % 2), Tribe.PLAYER)

	# Rival plateau (East)
	var rx: int = width - 6
	flatten_rect(rx, py, 3, 2, 2.0)
	settlements[Vector2i(rx + 1, py)] = {"tribe": Tribe.RIVAL, "hp": 3}
	settlements[Vector2i(rx + 2, py + 1)] = {"tribe": Tribe.RIVAL, "hp": 3}
	for i: int in range(5):
		spawn_follower(Vector2i(rx + 1 + (i % 2), py + (i / 2) % 2), Tribe.RIVAL)

func spawn_follower(cell: Vector2i, tribe: int) -> Dictionary:
	var clamped := Vector2i(clampi(cell.x, 0, width - 1), clampi(cell.y, 0, depth - 1))
	var f: Dictionary = {
		"id": _next_id,
		"cell": clamped,
		"tribe": tribe,
		"hp": 2,
		"move_timer": 0.0,
	}
	_next_id += 1
	followers.append(f)
	return f

func can_cast_miracle(miracle: int) -> bool:
	var cost: float = float(MIRACLE_COSTS.get(miracle, 999.0))
	return mana >= cost and winner_tribe == -1

func cast_miracle(miracle: int, target_cell: Vector2i) -> bool:
	if not can_cast_miracle(miracle):
		return false
	var cost: float = float(MIRACLE_COSTS[miracle])
	mana -= cost
	var cx: int = clampi(target_cell.x, 0, width - 1)
	var cz: int = clampi(target_cell.y, 0, depth - 1)

	match miracle:
		MiracleType.PAPAL_MAGNET:
			papal_magnet_cell = Vector2i(cx, cz)
		MiracleType.EARTHQUAKE:
			_apply_earthquake(cx, cz, 2)
		MiracleType.VOLCANO:
			_apply_volcano(cx, cz)
		MiracleType.FLOOD:
			waterline = base_waterline + 1.5
			flood_timer = 8.0
			_prune_submerged()
		MiracleType.ARMAGEDDON:
			armageddon_active = true
			papal_magnet_cell = Vector2i(width / 2, depth / 2)
	return true

func _apply_earthquake(cx: int, cz: int, radius: int) -> void:
	for dz: int in range(-radius, radius + 2):
		for dx: int in range(-radius, radius + 2):
			var vx: int = cx + dx
			var vz: int = cz + dz
			if not is_valid_vertex(vx, vz):
				continue
			var delta: float = -1.0 if ((vx + vz) % 2 == 0) else 2.0
			set_vertex_height(vx, vz, get_vertex_height(vx, vz) + delta)

	# Destroy settlements in radius and scatter/damage followers
	var to_erase: Array[Vector2i] = []
	for cell_key: Vector2i in settlements.keys():
		if cell_key.distance_to(Vector2i(cx, cz)) <= float(radius) or not is_cell_flat(cell_key.x, cell_key.y):
			to_erase.append(cell_key)
	for k: Vector2i in to_erase:
		settlements.erase(k)

	for i: int in range(followers.size() - 1, -1, -1):
		var f: Dictionary = followers[i]
		var fcell: Vector2i = f["cell"] as Vector2i
		if fcell.distance_to(Vector2i(cx, cz)) <= float(radius):
			var hp: int = (f["hp"] as int) - 1
			if hp <= 0:
				followers.remove_at(i)
			else:
				f["hp"] = hp

func _apply_volcano(cx: int, cz: int) -> void:
	for dz: int in range(-2, 3):
		for dx: int in range(-2, 3):
			var vx: int = cx + dx
			var vz: int = cz + dz
			if not is_valid_vertex(vx, vz):
				continue
			var d: float = Vector2(float(dx), float(dz)).length()
			if d <= 0.6:
				set_vertex_height(vx, vz, get_vertex_height(vx, vz) + 5.0)
			elif d <= 1.6:
				set_vertex_height(vx, vz, get_vertex_height(vx, vz) + 3.0)
			elif d <= 2.4:
				set_vertex_height(vx, vz, get_vertex_height(vx, vz) + 1.0)

	var to_erase: Array[Vector2i] = []
	for cell_key: Vector2i in settlements.keys():
		if cell_key.distance_to(Vector2i(cx, cz)) <= 2.5 or not is_cell_flat(cell_key.x, cell_key.y):
			to_erase.append(cell_key)
	for k: Vector2i in to_erase:
		settlements.erase(k)

	for i: int in range(followers.size() - 1, -1, -1):
		var f: Dictionary = followers[i]
		var fcell: Vector2i = f["cell"] as Vector2i
		if fcell.distance_to(Vector2i(cx, cz)) <= 2.0:
			followers.remove_at(i)

func _prune_submerged() -> void:
	var to_erase: Array[Vector2i] = []
	for cell_key: Vector2i in settlements.keys():
		if not is_cell_dry(cell_key.x, cell_key.y):
			to_erase.append(cell_key)
	for k: Vector2i in to_erase:
		settlements.erase(k)

	for i: int in range(followers.size() - 1, -1, -1):
		var f: Dictionary = followers[i]
		var fcell: Vector2i = f["cell"] as Vector2i
		if not is_cell_dry(fcell.x, fcell.y):
			followers.remove_at(i)

func step_simulation(delta: float) -> void:
	# Flood timer always recedes even after victory
	if flood_timer > 0.0:
		flood_timer = maxf(0.0, flood_timer - delta)
		if is_zero_approx(flood_timer):
			waterline = base_waterline

	if winner_tribe != -1:
		return

	# Regenerate mana from player followers & settlements
	var player_pop: int = get_tribe_follower_count(Tribe.PLAYER)
	var player_sites: int = get_tribe_settlement_count(Tribe.PLAYER)
	mana = minf(max_mana, mana + delta * (3.0 + float(player_pop) * 0.5 + float(player_sites) * 1.5))

	# Move followers
	var arena_center := Vector2i(width / 2, depth / 2)
	for f: Dictionary in followers:
		var timer: float = float(f["move_timer"]) + delta
		var step_interval: float = 0.35 if armageddon_active else 0.55
		if timer >= step_interval:
			timer = 0.0
			var cur: Vector2i = f["cell"] as Vector2i
			var tribe: int = f["tribe"] as int
			var target: Vector2i = cur
			if armageddon_active:
				target = arena_center
			elif tribe == Tribe.PLAYER and papal_magnet_cell.x >= 0:
				target = papal_magnet_cell
			else:
				# Wander slightly
				var dx: int = _rng.randi_range(-1, 1)
				var dz: int = _rng.randi_range(-1, 1)
				target = Vector2i(clampi(cur.x + dx, 0, width - 1), clampi(cur.y + dz, 0, depth - 1))

			if target != cur:
				var sx: int = signi(target.x - cur.x)
				var sz: int = signi(target.y - cur.y)
				var nxt := Vector2i(clampi(cur.x + sx, 0, width - 1), clampi(cur.y + sz, 0, depth - 1))
				if is_cell_dry(nxt.x, nxt.y):
					f["cell"] = nxt
		f["move_timer"] = timer

	# Resolve combat between opposing followers in close proximity
	_resolve_combat()

	# Check victory condition
	var p_strength: int = get_tribe_follower_count(Tribe.PLAYER) + get_tribe_settlement_count(Tribe.PLAYER)
	var r_strength: int = get_tribe_follower_count(Tribe.RIVAL) + get_tribe_settlement_count(Tribe.RIVAL)
	if r_strength == 0 and p_strength > 0:
		winner_tribe = Tribe.PLAYER
	elif p_strength == 0 and r_strength > 0:
		winner_tribe = Tribe.RIVAL

func _resolve_combat() -> void:
	var dead_ids: Dictionary = {}
	for i: int in range(followers.size()):
		var fi: Dictionary = followers[i]
		var id_i: int = fi["id"] as int
		if dead_ids.has(id_i):
			continue
		var tribe_i: int = fi["tribe"] as int
		var cell_i: Vector2i = fi["cell"] as Vector2i
		for j: int in range(i + 1, followers.size()):
			var fj: Dictionary = followers[j]
			var id_j: int = fj["id"] as int
			if dead_ids.has(id_j):
				continue
			var tribe_j: int = fj["tribe"] as int
			if tribe_i == tribe_j:
				continue
			var cell_j: Vector2i = fj["cell"] as Vector2i
			if cell_i.distance_to(cell_j) <= 1.5:
				# Player has slight edge when rallied by Papal Magnet
				var player_bonus: bool = (tribe_i == Tribe.PLAYER and papal_magnet_cell.x >= 0) or (tribe_j == Tribe.PLAYER and papal_magnet_cell.x >= 0)
				if player_bonus:
					if tribe_i == Tribe.RIVAL:
						dead_ids[id_i] = true
					else:
						dead_ids[id_j] = true
				else:
					dead_ids[id_j] = true
				break

	if not dead_ids.is_empty():
		for k: int in range(followers.size() - 1, -1, -1):
			var fk: Dictionary = followers[k]
			var fk_id: int = fk["id"] as int
			if dead_ids.has(fk_id):
				followers.remove_at(k)

	# Followers also capture/destroy undefended rival settlements on contact
	var captured: Array[Vector2i] = []
	for f: Dictionary in followers:
		var fcell: Vector2i = f["cell"] as Vector2i
		var ftribe: int = f["tribe"] as int
		if settlements.has(fcell):
			var s: Dictionary = settlements[fcell] as Dictionary
			if (s["tribe"] as int) != ftribe:
				captured.append(fcell)
	for c: Vector2i in captured:
		settlements.erase(c)

func get_tribe_follower_count(tribe: int) -> int:
	var count: int = 0
	for f: Dictionary in followers:
		if (f["tribe"] as int) == tribe:
			count += 1
	return count

func get_tribe_settlement_count(tribe: int) -> int:
	var count: int = 0
	for s_val: Variant in settlements.values():
		var s: Dictionary = s_val as Dictionary
		if (s["tribe"] as int) == tribe:
			count += 1
	return count

func build_terrain_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for cz: int in range(depth):
		for cx: int in range(width):
			var h00: float = get_vertex_height(cx, cz)
			var h10: float = get_vertex_height(cx + 1, cz)
			var h11: float = get_vertex_height(cx + 1, cz + 1)
			var h01: float = get_vertex_height(cx, cz + 1)

			var p00 := Vector3(float(cx) * cell_size, h00, float(cz) * cell_size)
			var p10 := Vector3(float(cx + 1) * cell_size, h10, float(cz) * cell_size)
			var p11 := Vector3(float(cx + 1) * cell_size, h11, float(cz + 1) * cell_size)
			var p01 := Vector3(float(cx) * cell_size, h01, float(cz + 1) * cell_size)

			var flat: bool = is_cell_flat(cx, cz)
			var c00: Color = _color_for(h00, flat)
			var c10: Color = _color_for(h10, flat)
			var c11: Color = _color_for(h11, flat)
			var c01: Color = _color_for(h01, flat)

			st.set_color(c00); st.add_vertex(p00)
			st.set_color(c10); st.add_vertex(p10)
			st.set_color(c11); st.add_vertex(p11)

			st.set_color(c00); st.add_vertex(p00)
			st.set_color(c11); st.add_vertex(p11)
			st.set_color(c01); st.add_vertex(p01)
	st.generate_normals()
	return st.commit()

func _color_for(h: float, is_flat: bool) -> Color:
	if h <= waterline * 0.5:
		return Color("#1E3A8A")
	if h <= waterline:
		return Color("#D4A373")
	if h >= 5.5:
		return Color("#DC2626") # Volcanic peak
	if is_flat:
		return Color("#4ADE80")
	return Color("#22C55E")
