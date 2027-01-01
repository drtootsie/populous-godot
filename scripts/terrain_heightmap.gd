class_name TerrainHeightmap
extends RefCounted

const DEFAULT_WIDTH: int = 24
const DEFAULT_DEPTH: int = 24
const DEFAULT_CELL_SIZE: float = 2.0

var width: int = DEFAULT_WIDTH
var depth: int = DEFAULT_DEPTH
var cell_size: float = DEFAULT_CELL_SIZE
var waterline: float = 1.0
var min_height: float = 0.0
var max_height: float = 8.0
var max_slope_step: float = 1.0

var heights: PackedFloat32Array = PackedFloat32Array()

func _init(p_width: int = DEFAULT_WIDTH, p_depth: int = DEFAULT_DEPTH, p_cell_size: float = DEFAULT_CELL_SIZE) -> void:
	width = maxi(4, p_width)
	depth = maxi(4, p_depth)
	cell_size = maxf(0.5, p_cell_size)
	_allocate_heights()

func _allocate_heights() -> void:
	var count: int = (width + 1) * (depth + 1)
	heights.resize(count)
	heights.fill(0.0)

func _v_index(vx: int, vz: int) -> int:
	return vz * (width + 1) + vx

func is_valid_vertex(vx: int, vz: int) -> bool:
	return vx >= 0 and vx <= width and vz >= 0 and vz <= depth

func is_valid_cell(cx: int, cz: int) -> bool:
	return cx >= 0 and cx < width and cz >= 0 and cz < depth

func get_vertex_height(vx: int, vz: int) -> float:
	if not is_valid_vertex(vx, vz):
		return min_height
	return heights[_v_index(vx, vz)]

func set_vertex_height(vx: int, vz: int, value: float) -> void:
	if not is_valid_vertex(vx, vz):
		return
	heights[_v_index(vx, vz)] = clampf(value, min_height, max_height)

func generate_island(seed_val: int = 42) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var center_x: float = float(width) * 0.5
	var center_z: float = float(depth) * 0.5
	var max_dist: float = minf(center_x, center_z) * 0.85

	for vz: int in range(depth + 1):
		for vx: int in range(width + 1):
			var dx: float = float(vx) - center_x
			var dz: float = float(vz) - center_z
			var dist: float = sqrt(dx * dx + dz * dz)
			var falloff: float = clampf(1.0 - (dist / max_dist), 0.0, 1.0)
			var raw_h: float = floorf(falloff * 4.0 + rng.randf_range(-0.3, 0.5))
			set_vertex_height(vx, vz, clampf(raw_h, min_height, max_height))

	# Carve a guaranteed starting plateau near the center
	var cx: int = int(center_x)
	var cz: int = int(center_z)
	for dz_i: int in range(-1, 2):
		for dx_i: int in range(-1, 2):
			set_vertex_height(cx + dx_i, cz + dz_i, maxf(waterline + 1.0, 2.0))
	_enforce_slope_constraints(cx, cz)

func raise_at(vx: int, vz: int, radius: int = 0) -> bool:
	return sculpt_brush(vx, vz, 1.0, radius) > 0

func lower_at(vx: int, vz: int, radius: int = 0) -> bool:
	return sculpt_brush(vx, vz, -1.0, radius) > 0

func sculpt_brush(vx: int, vz: int, delta: float, radius: int = 0) -> int:
	if not is_valid_vertex(vx, vz) or is_zero_approx(delta):
		return 0
	var changed: int = 0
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
				changed += 1
	if changed > 0:
		_enforce_slope_constraints(vx, vz, r)
	return changed

func _enforce_slope_constraints(origin_x: int, origin_z: int, radius: int = 0) -> void:
	# Breadth-first relaxation from modified vertices so adjacent vertices never exceed max_slope_step
	var queue: Array[Vector2i] = []
	var visited: Dictionary = {}
	for dz: int in range(-radius, radius + 1):
		for dx: int in range(-radius, radius + 1):
			var sx: int = origin_x + dx
			var sz: int = origin_z + dz
			if is_valid_vertex(sx, sz):
				var p := Vector2i(sx, sz)
				queue.append(p)
				visited[p] = true

	var head: int = 0
	var dirs: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)
	]
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		var cur_h: float = get_vertex_height(cur.x, cur.y)
		for d: Vector2i in dirs:
			var nx: int = cur.x + d.x
			var nz: int = cur.y + d.y
			if not is_valid_vertex(nx, nz):
				continue
			var nh: float = get_vertex_height(nx, nz)
			var diff: float = cur_h - nh
			if absf(diff) > max_slope_step:
				var target_h: float = cur_h - signf(diff) * max_slope_step
				set_vertex_height(nx, nz, target_h)
				var np := Vector2i(nx, nz)
				if not visited.has(np):
					visited[np] = true
					queue.append(np)

func is_underwater_vertex(vx: int, vz: int) -> bool:
	return get_vertex_height(vx, vz) <= waterline

func get_cell_corners(cx: int, cz: int) -> PackedFloat32Array:
	var corners := PackedFloat32Array()
	if not is_valid_cell(cx, cz):
		return corners
	corners.append(get_vertex_height(cx, cz))
	corners.append(get_vertex_height(cx + 1, cz))
	corners.append(get_vertex_height(cx + 1, cz + 1))
	corners.append(get_vertex_height(cx, cz + 1))
	return corners

func is_cell_submerged(cx: int, cz: int) -> bool:
	var corners: PackedFloat32Array = get_cell_corners(cx, cz)
	if corners.is_empty():
		return true
	for h: float in corners:
		if h > waterline:
			return false
	return true

func is_cell_dry(cx: int, cz: int) -> bool:
	var corners: PackedFloat32Array = get_cell_corners(cx, cz)
	if corners.is_empty():
		return false
	for h: float in corners:
		if h <= waterline:
			return false
	return true

func is_cell_flat(cx: int, cz: int) -> bool:
	var corners: PackedFloat32Array = get_cell_corners(cx, cz)
	if corners.is_empty():
		return false
	var h0: float = corners[0]
	if h0 <= waterline:
		return false
	for i: int in range(1, corners.size()):
		if not is_equal_approx(corners[i], h0):
			return false
	return true

func get_land_cell_count() -> int:
	var count: int = 0
	for cz: int in range(depth):
		for cx: int in range(width):
			if not is_cell_submerged(cx, cz):
				count += 1
	return count

func get_flat_cell_count() -> int:
	var count: int = 0
	for cz: int in range(depth):
		for cx: int in range(width):
			if is_cell_flat(cx, cz):
				count += 1
	return count

func detect_plateaus(min_size: int = 1) -> Array[Dictionary]:
	var plateaus: Array[Dictionary] = []
	var visited: Dictionary = {}
	var dirs: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)
	]
	var next_id: int = 1

	for cz: int in range(depth):
		for cx: int in range(width):
			var start := Vector2i(cx, cz)
			if visited.has(start) or not is_cell_flat(cx, cz):
				continue
			var target_h: float = get_vertex_height(cx, cz)
			var region_cells: Array[Vector2i] = []
			var queue: Array[Vector2i] = [start]
			visited[start] = true
			var min_x: int = cx
			var max_x: int = cx
			var min_z: int = cz
			var max_z: int = cz
			var sum_x: int = 0
			var sum_z: int = 0

			var head: int = 0
			while head < queue.size():
				var cur: Vector2i = queue[head]
				head += 1
				region_cells.append(cur)
				min_x = mini(min_x, cur.x)
				max_x = maxi(max_x, cur.x)
				min_z = mini(min_z, cur.y)
				max_z = maxi(max_z, cur.y)
				sum_x += cur.x
				sum_z += cur.y

				for d: Vector2i in dirs:
					var nxt := Vector2i(cur.x + d.x, cur.y + d.y)
					if visited.has(nxt) or not is_valid_cell(nxt.x, nxt.y):
						continue
					if is_cell_flat(nxt.x, nxt.y) and is_equal_approx(get_vertex_height(nxt.x, nxt.y), target_h):
						visited[nxt] = true
						queue.append(nxt)

			if region_cells.size() >= min_size:
				var center := Vector2i(
					int(round(float(sum_x) / float(region_cells.size()))),
					int(round(float(sum_z) / float(region_cells.size())))
				)
				plateaus.append({
					"id": next_id,
					"height": target_h,
					"cells": region_cells,
					"size": region_cells.size(),
					"bounds": Rect2i(min_x, min_z, max_x - min_x + 1, max_z - min_z + 1),
					"center": center,
				})
				next_id += 1

	return plateaus

func get_plateau_at(cx: int, cz: int) -> Dictionary:
	if not is_cell_flat(cx, cz):
		return {}
	var target := Vector2i(cx, cz)
	for p: Dictionary in detect_plateaus(1):
		var cells: Array = p["cells"] as Array
		if target in cells:
			return p
	return {}

func build_mesh() -> ArrayMesh:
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

			var cell_flat: bool = is_cell_flat(cx, cz)
			var c00: Color = _color_for_height(h00, cell_flat)
			var c10: Color = _color_for_height(h10, cell_flat)
			var c11: Color = _color_for_height(h11, cell_flat)
			var c01: Color = _color_for_height(h01, cell_flat)

			# Triangle 1: p00 -> p10 -> p11
			st.set_color(c00)
			st.add_vertex(p00)
			st.set_color(c10)
			st.add_vertex(p10)
			st.set_color(c11)
			st.add_vertex(p11)

			# Triangle 2: p00 -> p11 -> p01
			st.set_color(c00)
			st.add_vertex(p00)
			st.set_color(c11)
			st.add_vertex(p11)
			st.set_color(c01)
			st.add_vertex(p01)

	st.generate_normals()
	return st.commit()

func _color_for_height(h: float, is_flat_plateau: bool) -> Color:
	if h <= waterline * 0.5:
		return Color("#1E3A8A") # Deep seabed
	if h <= waterline:
		return Color("#D4A373") # Shoreline sand
	if is_flat_plateau:
		return Color("#4ADE80") # Highlighted buildable plateau
	if h >= 5.0:
		return Color("#94A3B8") # Highland rock
	return Color("#22C55E") # Sloped grass
