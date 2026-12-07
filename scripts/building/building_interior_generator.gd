@tool
class_name PCGBuildingInteriorGenerator
extends RefCounted

const MeshFactory = preload("res://scripts/building/building_mesh_factory.gd")
const MeshBuildUtil = preload("res://addons/pcg_shared/mesh_build_util.gd")

const SLAB_THICKNESS := 0.12
const WALL_THICKNESS := 0.18
const COLUMN_SIZE := 0.16
const COLUMN_SPACING := 3.0
const MAX_STEP_RISE := 0.18
const MAX_LEVEL_DELTA := 2.0

func build(section_resources: Array) -> Dictionary:
	var sections: Array[PCGBuildingFootprint] = []
	sections.assign(section_resources)
	var root := Node3D.new()
	root.name = "InteriorStructure"
	var triangle_count := 0
	var slab_count := 0
	var column_count := 0
	var connections := 0
	var materials := preload("res://addons/pcg_shared/pcg_material_access.gd").library()
	var material: Material = materials.solid(&"building/interior/slab", Color("9b927f"), 0.9)
	var column_material: Material = materials.solid(&"building/interior/column", Color("776f61"), 0.88)
	var step_material: Material = materials.solid(&"building/interior/steps", Color("a79a82"), 0.86)
	for section in sections:
		var polygon := section.normalized_polygon()
		var slab_parts := Geometry2D.offset_polygon(polygon, -WALL_THICKNESS, Geometry2D.JOIN_MITER)
		for part_index in slab_parts.size():
			var slab_polygon: PackedVector2Array = slab_parts[part_index]
			if absf(PCGBuildingFootprint.signed_area(slab_polygon)) < 0.02:
				continue
			if PCGBuildingFootprint.signed_area(slab_polygon) < 0.0:
				slab_polygon.reverse()
			var slab_mesh := MeshFactory.extrude(slab_polygon, SLAB_THICKNESS)
			for level in range(1, section.floors):
				var slab := MeshInstance3D.new()
				slab.name = "Floor_%s_%d_%d" % [section.id, part_index, level]
				slab.mesh = slab_mesh
				slab.material_override = material
				slab.position.y = section.ground_elevation + float(level) * section.floor_height - SLAB_THICKNESS
				slab.set_meta("structure_kind", &"floor_slab")
				slab.set_meta("section_id", section.id)
				slab.set_meta("floor", level)
				slab.set_meta("wall_inset", WALL_THICKNESS)
				slab.set_meta("elevation", section.ground_elevation + float(level) * section.floor_height)
				root.add_child(slab)
				slab_count += 1
				triangle_count += MeshBuildUtil.triangle_count(slab_mesh)
		var columns := _column_parts(section)
		if not columns.is_empty():
			var visual := MeshInstance3D.new()
			visual.name = "Columns_%s" % section.id
			visual.mesh = MeshBuildUtil.boxes(columns)
			visual.material_override = column_material
			visual.set_meta("structure_kind", &"column_grid")
			visual.set_meta("section_id", section.id)
			root.add_child(visual)
			column_count += columns.size()
			triangle_count += MeshBuildUtil.triangle_count(visual.mesh)
	for first_index in sections.size():
		for second_index in range(first_index + 1, sections.size()):
			var first := sections[first_index]
			var second := sections[second_index]
			var overlap := _largest_intersection(first.normalized_polygon(), second.normalized_polygon())
			if overlap.is_empty():
				continue
			var seen: Dictionary = {}
			for level in first.floors:
				var elevation := first.ground_elevation + float(level) * first.floor_height
				var nearest := _nearest_floor_level(second, elevation)
				if nearest < 0:
					continue
				var other_elevation := second.ground_elevation + float(nearest) * second.floor_height
				var delta := other_elevation - elevation
				if absf(delta) < 0.05 or absf(delta) > MAX_LEVEL_DELTA:
					continue
				var low := minf(elevation, other_elevation)
				var high := maxf(elevation, other_elevation)
				var key := "%d:%d" % [roundi(low * 1000.0), roundi(high * 1000.0)]
				if seen.has(key):
					continue
				seen[key] = true
				var steps := _make_steps(overlap, low, high, first.id, second.id)
				if steps.is_empty():
					continue
				var visual := MeshInstance3D.new()
				visual.name = "FloorSteps_%s_%s_%d" % [first.id, second.id, connections]
				visual.mesh = MeshBuildUtil.boxes(steps)
				visual.material_override = step_material
				visual.set_meta("structure_kind", &"floor_steps")
				visual.set_meta("from_elevation", low)
				visual.set_meta("to_elevation", high)
				visual.set_meta("sections", [String(first.id), String(second.id)])
				root.add_child(visual)
				connections += 1
				triangle_count += MeshBuildUtil.triangle_count(visual.mesh)
	root.set_meta("slab_count", slab_count)
	root.set_meta("column_count", column_count)
	root.set_meta("floor_connection_count", connections)
	return {"root": root, "triangle_count": triangle_count, "connections": connections}

func _column_parts(section: PCGBuildingFootprint) -> Array:
	var polygon := section.normalized_polygon()
	if polygon.is_empty():
		return []
	var bounds := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		bounds = bounds.expand(point)
	var parts: Array = []
	var start := bounds.position + Vector2.ONE * 0.45
	var x: float = ceil(start.x / COLUMN_SPACING) * COLUMN_SPACING
	while x <= bounds.end.x - 0.45:
		var y: float = ceil(start.y / COLUMN_SPACING) * COLUMN_SPACING
		while y <= bounds.end.y - 0.45:
			if Geometry2D.is_point_in_polygon(Vector2(x, y), polygon):
				for level in section.floors:
					var height := section.floor_height - (SLAB_THICKNESS if level < section.floors - 1 else 0.0)
					parts.append({
						"size": Vector3(COLUMN_SIZE, height, COLUMN_SIZE),
						"center": Vector3(x, section.ground_elevation + float(level) * section.floor_height + height * 0.5, y),
					})
			y += COLUMN_SPACING
		x += COLUMN_SPACING
	return parts

func _nearest_floor_level(section: PCGBuildingFootprint, elevation: float) -> int:
	var nearest := -1
	var distance := INF
	for level in section.floors:
		var candidate := absf(section.ground_elevation + float(level) * section.floor_height - elevation)
		if candidate < distance:
			distance = candidate
			nearest = level
	return nearest

func _largest_intersection(first: PackedVector2Array, second: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	var best_area := 0.05
	for part in Geometry2D.intersect_polygons(first, second):
		var area := absf(PCGBuildingFootprint.signed_area(part))
		if area > best_area:
			best_area = area
			result = part
	return result

func _make_steps(overlap: PackedVector2Array, low: float, high: float,
			first_id: StringName, second_id: StringName) -> Array:
	var bounds := Rect2(overlap[0], Vector2.ZERO)
	for point in overlap:
		bounds = bounds.expand(point)
	var along_x := bounds.size.x >= bounds.size.y
	var available_run := maxf(bounds.size.x, bounds.size.y) - 0.3
	var width := minf(0.9, minf(bounds.size.x, bounds.size.y) - 0.3)
	if available_run < 0.3 or width < 0.35:
		return []
	var count := maxi(1, ceili((high - low) / MAX_STEP_RISE))
	var rise := (high - low) / float(count)
	var tread := minf(0.28, available_run / float(count))
	var run := tread * float(count)
	var center := _polygon_anchor(overlap)
	var start := center - (Vector2(run * 0.5, 0.0) if along_x else Vector2(0.0, run * 0.5))
	var parts: Array = []
	for index in count:
		var step_height := rise * float(index + 1)
		var point := start + (Vector2(tread * (float(index) + 0.5), 0.0) if along_x else Vector2(0.0, tread * (float(index) + 0.5)))
		parts.append({
			"size": Vector3(tread + 0.005, step_height, width) if along_x else Vector3(width, step_height, tread + 0.005),
			"center": Vector3(point.x, low + step_height * 0.5, point.y),
			"first_section": first_id,
			"second_section": second_id,
		})
	return parts

func _polygon_anchor(polygon: PackedVector2Array) -> Vector2:
	var center := Vector2.ZERO
	for point in polygon:
		center += point
	center /= float(polygon.size())
	if Geometry2D.is_point_in_polygon(center, polygon):
		return center
	var triangles := Geometry2D.triangulate_polygon(polygon)
	if triangles.is_empty():
		return polygon[0]
	return (polygon[triangles[0]] + polygon[triangles[1]] + polygon[triangles[2]]) / 3.0
