extends RefCounted

const CLEARANCE := 0.6

static func solve(state: Dictionary, road: PCGGroundRoad, policy: String) -> Dictionary:
	var result := {"moves":{},"conflicts":[]}
	if policy not in ["protect","retreat","replan"]:
		result.conflicts.append({"building":&"","reason":"未知道路影响策略"})
		return result
	if road==null:
		result.conflicts.append({"building":&"","reason":"缺少道路"})
		return result
	var problems := road.validation_errors()
	if not problems.is_empty():
		result.conflicts.append({"building":&"","reason":problems[0]})
		return result
	if int(state.get("version",0))!=1:
		result.conflicts.append({"building":&"","reason":"道路快照版本不兼容"})
		return result
	var ids := {}
	var current_polygons := {}
	var bounds := {}
	var targets := []
	for item in state.get("buildings",[]):
		var building: Dictionary = item
		var id: StringName = building.get("id",&"")
		if id.is_empty() or ids.has(id) or not building.get("polygon") is PackedVector2Array:
			result.conflicts.append({"building":id,"reason":"建筑 ID 或轮廓无效"})
			continue
		ids[id] = true
		current_polygons[id] = (building.polygon as PackedVector2Array).duplicate()
		bounds[id] = FootprintGeometryOps.polygon_bounds(building.polygon)
		if intersects_polygon(building.polygon,road,float(building.get("top",INF))):
			targets.append(building)
	targets.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.get("id",&"")) < String(b.get("id",&"")))
	for building in targets:
		var id: StringName = building.id
		var protected_reason: String = str(building.get("protected_reason",""))
		if policy=="protect":
			result.conflicts.append({"building":id,"reason":protected_reason if not protected_reason.is_empty() else "保护已有建筑：道路与建筑相交"})
			continue
		if not protected_reason.is_empty():
			result.conflicts.append({"building":id,"reason":protected_reason})
			continue
		var placed := false
		for delta in _candidate_moves(building.polygon,road,policy=="replan"):
			var polygon: PackedVector2Array = Transform2D(0.,delta)*(building.polygon as PackedVector2Array)
			if intersects_polygon(polygon,road,float(building.get("top",INF))): continue
			var swept := Geometry2D.convex_hull((building.polygon as PackedVector2Array)+polygon)
			if _blocked(state,building,swept,road,current_polygons,bounds):
				continue
			result.moves[id] = delta
			current_polygons[id] = polygon
			bounds[id] = FootprintGeometryOps.polygon_bounds(polygon)
			placed = true
			break
		if not placed:
			result.conflicts.append({"building":id,"reason":"退让后仍会压入道路、邻楼、其他道路或禁建区，已保留原位"})
	return result

static func intersects_polygon(polygon: PackedVector2Array,road: PCGGroundRoad,top: float = INF) -> bool:
	if polygon.size()<3 or road==null or road.points.size()<2:
		return false
	var radius := road.width*.5+CLEARANCE
	for index in road.points.size()-1:
		if road.kind=="elevated" and minf(road.point_height(index),road.point_height(index+1))>top+CLEARANCE:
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
			if a.distance_to(Geometry2D.get_closest_point_to_segment(a,c,d))<=radius:
				return true
			if b.distance_to(Geometry2D.get_closest_point_to_segment(b,c,d))<=radius:
				return true
	return false

static func _candidate_moves(polygon: PackedVector2Array,road: PCGGroundRoad,replan: bool) -> Array:
	var center := FootprintGeometryOps.polygon_bounds(polygon).get_center()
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

static func _blocked(state: Dictionary,building: Dictionary,polygon: PackedVector2Array,road: PCGGroundRoad,current_polygons: Dictionary,bounds: Dictionary) -> bool:
	var id: StringName = building.id
	var extent := FootprintGeometryOps.polygon_bounds(polygon)
	for other in state.get("buildings",[]):
		if other.get("id",&"")==id or not other.get("polygon") is PackedVector2Array:
			continue
		if not bounds.has(other.id) or not extent.intersects(bounds[other.id],true): continue
		var other_poly: PackedVector2Array = current_polygons[other.id]
		if not Geometry2D.intersect_polygons(polygon,other_poly).is_empty():
			return true
	for other_road in state.get("roads",[]):
		if not other_road is PCGGroundRoad or other_road.id==road.id:
			continue
		if intersects_polygon(polygon,other_road,float(building.get("top",INF))):
			return true
	for area in state.get("site",{}).get("barriers",[]):
		if not Geometry2D.intersect_polygons(polygon,area).is_empty():
			return true
	if building.get("inferred",false):
		var growth: Array = state.get("site",{}).get("growth",[])
		if not growth.is_empty() and not growth.any(func(region): return Geometry2D.clip_polygons(polygon,region).is_empty()):
			return true
	return false
