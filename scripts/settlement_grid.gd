extends RefCounted

enum BuildingTier {
	TENT = 1,
	HUT = 2,
	FARM = 3,
	CASTLE = 4,
}

const TIER_NAMES: Dictionary = {
	BuildingTier.TENT: "Tent",
	BuildingTier.HUT: "Hut",
	BuildingTier.FARM: "Farm",
	BuildingTier.CASTLE: "Stone Castle",
}

const TIER_MIN_PLATEAU_CELLS: Dictionary = {
	BuildingTier.TENT: 1,
	BuildingTier.HUT: 2,
	BuildingTier.FARM: 4,
	BuildingTier.CASTLE: 6,
}

const TIER_CAPACITY: Dictionary = {
	BuildingTier.TENT: 3,
	BuildingTier.HUT: 6,
	BuildingTier.FARM: 10,
	BuildingTier.CASTLE: 18,
}

var width: int = 24
var depth: int = 24
var cell_size: float = 2.0
var waterline: float = 1.0
var min_height: float = 0.0
var max_height: float = 8.0
var heights: PackedFloat32Array = PackedFloat32Array()

# cell Vector2i -> settlement Dictionary
var settlements: Dictionary = {}
var followers: Array[Dictionary] = []
var _next_settlement_id: int = 1
var _next_follower_id: int = 1
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

func _init(p_width: int = 24, p_depth: int = 24, p_cell_size: float = 2.0) -> void:
	width = maxi(4, p_width)
	depth = maxi(4, p_depth)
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

func generate_island(seed_val: int = 42) -> void:
	_rng.seed = seed_val
	settlements.clear()
	followers.clear()
	_next_settlement_id = 1
	_next_follower_id = 1

	var center_x: float = float(width) * 0.5
	var center_z: float = float(depth) * 0.5
	var max_dist: float = minf(center_x, center_z) * 0.85

	for vz: int in range(depth + 1):
		for vx: int in range(width + 1):
			var dx: float = float(vx) - center_x
			var dz: float = float(vz) - center_z
			var dist: float = sqrt(dx * dx + dz * dz)
			var falloff: float = clampf(1.0 - (dist / max_dist), 0.0, 1.0)
			var raw_h: float = floorf(falloff * 4.0 + _rng.randf_range(-0.2, 0.4))
			set_vertex_height(vx, vz, clampf(raw_h, min_height, max_height))

	# Carve a 3x2 starting plateau at the center for immediate settlement construction
	var cx: int = int(center_x) - 1
	var cz: int = int(center_z) - 1
	flatten_rect(cx, cz, 3, 2, 2.0)

	# Spawn 3 initial followers on the starting plateau
	for i: int in range(3):
		spawn_follower(Vector2i(cx + i, cz), 0)

func sculpt_delta(vx: int, vz: int, delta: float, radius: int = 0) -> bool:
	if not is_valid_vertex(vx, vz) or is_zero_approx(delta):
		return false
	var changed: bool = false
	var r: int = maxi(0, radius)
	for dz: int in range(-r, r + 1):
		for dx: int in range(-r, r + 1):
			var tx: int = vx + dx
			var tz: int = vz + dz
			if not is_valid_vertex(tx, tz):
				continue
			var old_h: float = get_vertex_height(tx, tz)
			var new_h: float = clampf(old_h + delta, min_height, max_height)
			if not is_equal_approx(old_h, new_h):
				set_vertex_height(tx, tz, new_h)
				changed = true
	if changed:
		_validate_settlements()
	return changed

func is_cell_flat(cx: int, cz: int) -> bool:
	if not is_valid_cell(cx, cz):
		return false
	var h0: float = get_vertex_height(cx, cz)
	if h0 <= waterline:
		return false
	return (
		is_equal_approx(get_vertex_height(cx + 1, cz), h0)
		and is_equal_approx(get_vertex_height(cx + 1, cz + 1), h0)
		and is_equal_approx(get_vertex_height(cx, cz + 1), h0)
	)

func get_plateau_size_at(cx: int, cz: int) -> int:
	if not is_cell_flat(cx, cz):
		return 0
	var target_h: float = get_vertex_height(cx, cz)
	var visited: Dictionary = {}
	var queue: Array[Vector2i] = [Vector2i(cx, cz)]
	visited[Vector2i(cx, cz)] = true
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var head: int = 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		for d: Vector2i in dirs:
			var nxt := Vector2i(cur.x + d.x, cur.y + d.y)
			if visited.has(nxt) or not is_valid_cell(nxt.x, nxt.y):
				continue
			if is_cell_flat(nxt.x, nxt.y) and is_equal_approx(get_vertex_height(nxt.x, nxt.y), target_h):
				visited[nxt] = true
				queue.append(nxt)
	return queue.size()

func count_plateaus() -> int:
	var visited: Dictionary = {}
	var count: int = 0
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for cz: int in range(depth):
		for cx: int in range(width):
			var start := Vector2i(cx, cz)
			if visited.has(start) or not is_cell_flat(cx, cz):
				continue
			count += 1
			var target_h: float = get_vertex_height(cx, cz)
			var queue: Array[Vector2i] = [start]
			visited[start] = true
			var head: int = 0
			while head < queue.size():
				var cur: Vector2i = queue[head]
				head += 1
				for d: Vector2i in dirs:
					var nxt := Vector2i(cur.x + d.x, cur.y + d.y)
					if visited.has(nxt) or not is_valid_cell(nxt.x, nxt.y):
						continue
					if is_cell_flat(nxt.x, nxt.y) and is_equal_approx(get_vertex_height(nxt.x, nxt.y), target_h):
						visited[nxt] = true
						queue.append(nxt)
	return count

func spawn_follower(cell: Vector2i, tribe: int = 0) -> Dictionary:
	var clamped := Vector2i(clampi(cell.x, 0, width - 1), clampi(cell.y, 0, depth - 1))
	var f: Dictionary = {
		"id": _next_follower_id,
		"cell": clamped,
		"tribe": tribe,
		"move_timer": 0.0,
	}
	_next_follower_id += 1
	followers.append(f)
	return f

func _validate_settlements() -> void:
	var to_remove: Array[Vector2i] = []
	for cell_key: Vector2i in settlements.keys():
		if not is_cell_flat(cell_key.x, cell_key.y):
			to_remove.append(cell_key)
	for k: Vector2i in to_remove:
		settlements.erase(k)

func _try_build_at(cell: Vector2i, tribe: int) -> bool:
	if settlements.has(cell) or not is_cell_flat(cell.x, cell.y):
		return false
	settlements[cell] = {
		"id": _next_settlement_id,
		"cell": cell,
		"tribe": tribe,
		"tier": BuildingTier.TENT,
		"population": 1,
		"growth_progress": 0.0,
		"spawn_cooldown": 0.0,
	}
	_next_settlement_id += 1
	return true

func step_simulation(delta: float) -> Dictionary:
	var built_count: int = 0
	var upgraded_count: int = 0

	# 1. Followers move & auto-build tents on unoccupied flat cells
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for f: Dictionary in followers:
		var cell: Vector2i = f["cell"] as Vector2i
		var tribe: int = f["tribe"] as int
		if is_cell_flat(cell.x, cell.y) and not settlements.has(cell):
			if _try_build_at(cell, tribe):
				built_count += 1
				continue

		var timer: float = float(f["move_timer"]) + delta
		if timer >= 0.65:
			timer = 0.0
			# Prefer stepping onto an adjacent flat unoccupied cell
			var best_cell: Vector2i = cell
			for d: Vector2i in dirs:
				var nxt := Vector2i(cell.x + d.x, cell.y + d.y)
				if is_valid_cell(nxt.x, nxt.y) and is_cell_flat(nxt.x, nxt.y) and not settlements.has(nxt):
					best_cell = nxt
					break
			if best_cell == cell:
				var d: Vector2i = dirs[_rng.randi_range(0, dirs.size() - 1)]
				var candidate := Vector2i(cell.x + d.x, cell.y + d.y)
				if is_valid_cell(candidate.x, candidate.y) and is_cell_flat(candidate.x, candidate.y):
					best_cell = candidate
			f["cell"] = best_cell
		f["move_timer"] = timer

	# 2. Settlements grow population, upgrade tiers, and spawn expanding followers
	for cell_key: Vector2i in settlements.keys():
		var s: Dictionary = settlements[cell_key] as Dictionary
		var tier: int = s["tier"] as int
		var cap: int = TIER_CAPACITY[tier] as int
		var pop: int = s["population"] as int
		var plateau_size: int = get_plateau_size_at(cell_key.x, cell_key.y)
		var rate: float = 0.55 + (0.25 if tier == BuildingTier.FARM else 0.0) + float(mini(plateau_size, 6)) * 0.08
		var progress: float = float(s["growth_progress"]) + delta * rate

		if progress >= 1.0:
			progress -= 1.0
			if pop < cap:
				pop += 1
				s["population"] = pop
			else:
				# Spawn a new follower to colonize nearby flat ground
				if followers.size() < 48:
					spawn_follower(cell_key, s["tribe"] as int)

		s["growth_progress"] = progress

		# Upgrade check
		if tier < BuildingTier.CASTLE:
			var next_tier: int = tier + 1
			var req_cells: int = TIER_MIN_PLATEAU_CELLS[next_tier] as int
			if pop >= cap and plateau_size >= req_cells:
				s["tier"] = next_tier
				upgraded_count += 1

	return {
		"built": built_count,
		"upgraded": upgraded_count,
	}

func get_settlement_counts() -> Dictionary:
	var tents: int = 0
	var huts: int = 0
	var farms: int = 0
	var castles: int = 0
	for s_val: Variant in settlements.values():
		var s: Dictionary = s_val as Dictionary
		var tier: int = s["tier"] as int
		match tier:
			BuildingTier.TENT:
				tents += 1
			BuildingTier.HUT:
				huts += 1
			BuildingTier.FARM:
				farms += 1
			BuildingTier.CASTLE:
				castles += 1
	return {
		"tents": tents,
		"huts": huts,
		"farms": farms,
		"castles": castles,
		"total": settlements.size(),
	}

func get_total_population() -> int:
	var total: int = followers.size()
	for s_val: Variant in settlements.values():
		var s: Dictionary = s_val as Dictionary
		total += s["population"] as int
	return total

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
	if is_flat:
		return Color("#4ADE80")
	if h >= 5.0:
		return Color("#94A3B8")
	return Color("#22C55E")
