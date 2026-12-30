extends RefCounted

const CLEARANCE := .6
const Source = preload("res://scripts/map_import/map_source.gd")

static func apply(plan: PCGBuildingPlan,road: PCGGroundRoad,policy: String) -> Dictionary:
	var next := plan.duplicate(true) as PCGBuildingPlan
	var stored: PCGGroundRoad = null
	for existing in next.ground_roads:
		if existing.id==road.id:
			stored = existing
			break
	if stored==null:
		stored = road.duplicate(true)
		next.ground_roads.append(stored)
	else:
		var manual_edit := not stored.source.is_empty() and (stored.points!=road.points or stored.heights!=road.heights or stored.width!=road.width or stored.kind!=road.kind or stored.elevation!=road.elevation)
		stored.points = road.points.duplicate()
		stored.heights = road.heights.duplicate()
		stored.width = road.width
		stored.kind = road.kind
		stored.elevation = road.elevation
		stored.source = road.source.duplicate(true)
		if manual_edit: stored.source["manual_edit"] = true
	var conflicts := []
	var moved := []
	if policy not in ["protect","retreat","replan"]:
		return {"ok":false,"plan":next,"conflicts":[{"building":"","reason":"未知道路影响策略"}],"moved":[]}
	for footprint in next.footprints:
		if not intersects(footprint,stored):
			continue
		if policy=="protect":
			conflicts.append({"building":footprint.id,"reason":"保护已有建筑：道路与建筑相交"})
			continue
		if policy=="replan" and protected_building(next,footprint):
			conflicts.append({"building":footprint.id,"reason":"重排保护：建筑有人工室内、附着、连接或锁定内容"})
			continue
		var candidates := _candidate_moves(footprint,stored,policy=="replan")
		var placed := false
		for delta in candidates:
			var polygon := Transform2D(0.,delta)*footprint.normalized_polygon()
			if _blocked(next,footprint,polygon) or intersects_polygon(polygon,stored,footprint.ground_elevation+footprint.height()):
				continue
			_translate(footprint,delta)
			moved.append(footprint.id)
			placed = true
			break
		if not placed:
			conflicts.append({"building":footprint.id,"reason":"退让后仍会压入道路、邻楼或禁建区，已保留原位"})
	return {"ok":conflicts.is_empty(),"plan":next,"conflicts":conflicts,"moved":moved}

static func protected_building(plan: PCGBuildingPlan,f: PCGBuildingFootprint) -> bool:
	if not f.mounts.is_empty() or not f.custom_attachments.is_empty() or f.interior_design!=preload("res://scripts/building/interior_routes.gd").DEFAULT:
		return true
	if not plan.connectors_for_building(f.id).is_empty():
		return true
	var entry: Dictionary = plan.map_data.get("sources",{}).get(String(f.id),{})
	return not entry.get("locks",[]).is_empty()

static func intersects(f: PCGBuildingFootprint,road: PCGGroundRoad) -> bool:
	return intersects_polygon(f.normalized_polygon(),road,f.ground_elevation+f.height())

static func intersects_polygon(polygon: PackedVector2Array,road: PCGGroundRoad,building_top := INF) -> bool:
	if polygon.size()<3 or road.points.size()<2:
		return false
	var radius := road.width*.5+CLEARANCE
	for index in road.points.size()-1:
		if road.kind=="elevated" and minf(road.point_height(index),road.point_height(index+1))>building_top+CLEARANCE:
			continue
		var a := road.points[index]
		var b := road.points[index+1]
		if Geometry2D.is_point_in_polygon(a,polygon) or Geometry2D.is_point_in_polygon(b,polygon):
			return true
		for point in polygon:
			if point.distance_to(Geometry2D.get_closest_point_to_segment(point,a,b))<=radius:
				return true
		for edge in polygon.size():
			var c := polygon[edge]
			var d := polygon[(edge+1)%polygon.size()]
			if Geometry2D.segment_intersects_segment(a,b,c,d)!=null:
				return true
			if c.distance_to(Geometry2D.get_closest_point_to_segment(c,a,b))<=radius:
				return true
	return false

static func _candidate_moves(f: PCGBuildingFootprint,road: PCGGroundRoad,replan: bool) -> Array:
	var center := FootprintGeometryOps.polygon_bounds(f.normalized_polygon()).get_center()
	var nearest := road.points[0]
	var segment := road.points[1]-road.points[0]
	var distance := INF
	for index in road.points.size()-1:
		var point := Geometry2D.get_closest_point_to_segment(center,road.points[index],road.points[index+1])
		if center.distance_squared_to(point)<distance:
			distance = center.distance_squared_to(point)
			nearest = point
			segment = road.points[index+1]-road.points[index]
	var away := (center-nearest).normalized()
	if away.is_zero_approx():
		away = Vector2(-segment.y,segment.x).normalized()
	var directions := [away]
	if replan:
		var side := Vector2(-segment.y,segment.x).normalized()
		directions.append_array([-away,side,-side])
	var result := []
	var steps := 64 if replan else 32
	for direction in directions:
		for step in range(1,steps+1):
			result.append(direction*step*.5)
	return result

static func _blocked(plan: PCGBuildingPlan,f: PCGBuildingFootprint,polygon: PackedVector2Array) -> bool:
	for other in plan.footprints:
		if other.id==f.id:
			continue
		if not Geometry2D.intersect_polygons(polygon,other.normalized_polygon()).is_empty():
			return true
	var source := Source.new()
	var problem := source.placement_error(plan,f,polygon)
	return problem!=""

static func _translate(f: PCGBuildingFootprint,delta: Vector2) -> void:
	for section in f.fused_sections if f.is_fused() else [f]:
		var polygon: PackedVector2Array = section.polygon.duplicate()
		for index in polygon.size():
			polygon[index] += delta
		section.polygon = polygon
