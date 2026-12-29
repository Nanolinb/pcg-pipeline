extends RefCounted

const Routes = preload("res://scripts/building/interior_routes.gd")
const CELL := 0.25
const MIN_ROOM_AREA := 1.5
const HALL_REACH := 2.0

static func inspect_solution(f: PCGBuildingFootprint, solution: Dictionary) -> Dictionary:
	var result := {"ok":false,"rooms_total":0,"missing_doors":[],"off_hall_doors":[],"messages":PackedStringArray(),"repair_points":[]}
	if solution.get("error","")!="":
		result.messages.append(solution.get("error","室内路线无效"))
		return result
	var levels: Array = solution.get("levels",[])
	if levels.is_empty() and solution.has("walls"):
		levels = [solution]
	var seen := {}
	for level in levels.size():
		var check := inspect_plan(f,levels[level])
		result.rooms_total += check.rooms_total
		for key in ["missing_doors","off_hall_doors","repair_points"]:
			for item in check[key]:
				var marker := str(level)+str(item)
				if seen.has(key+marker):
					continue
				seen[key+marker] = true
				var entry: Variant = item.duplicate(true) if item is Dictionary else item
				if entry is Dictionary:
					entry["level"] = level
				result[key].append(entry)
		for message in check.messages:
			result.messages.append("%dF · %s" % [level+1,message])
	result.ok = result.missing_doors.is_empty() and result.off_hall_doors.is_empty()
	return result

static func inspect_plan(f: PCGBuildingFootprint, plan: Dictionary) -> Dictionary:
	var result := {"ok":false,"rooms_total":0,"missing_doors":[],"off_hall_doors":[],"messages":PackedStringArray(),"repair_points":[]}
	if plan.get("walls",[]).is_empty():
		result.ok = true
		return result
	var inv := Routes.frame(f).affine_inverse()
	var regions := Geometry2D.offset_polygon(inv*f.normalized_polygon(),-Routes.INSET,Geometry2D.JOIN_MITER)
	if regions.is_empty():
		result.messages.append("内墙空间不足，无法检查房间")
		return result
	var bounds := FootprintGeometryOps.polygon_bounds(regions[0])
	for region in regions:
		bounds = bounds.merge(FootprintGeometryOps.polygon_bounds(region))
	var columns := maxi(1,ceili(bounds.size.x/CELL))
	var rows := maxi(1,ceili(bounds.size.y/CELL))
	var cells := PackedInt32Array()
	cells.resize(columns*rows)
	cells.fill(-1)
	var walls := []
	var halls := []
	for wall in plan.walls:
		walls.append({"a":inv*wall.a,"b":inv*wall.b,"axis":inv.basis_xform(wall.axis).normalized(),
			"zone":inv*wall.zone,"solid":wall.solid,"doors":wall.doors})
	for hall in plan.halls:
		halls.append(inv*hall.zone)
	for y in rows:
		for x in columns:
			var point := bounds.position+Vector2(x+.5,y+.5)*CELL
			if not _inside_regions(point,regions) or _blocked(point,walls):
				continue
			cells[y*columns+x] = -2
	var components := []
	var hall_components := {}
	for index in cells.size():
		if cells[index]!=-2:
			continue
		var component := components.size()
		var queue := [index]
		cells[index] = component
		var area := 0
		var center := Vector2.ZERO
		var hall := false
		var cursor := 0
		while cursor<queue.size():
			var current: int = queue[cursor]
			cursor += 1
			var point := bounds.position+Vector2(current%columns+.5,current/columns+.5)*CELL
			area += 1
			center += point
			for zone in halls:
				if Geometry2D.is_point_in_polygon(point,zone):
					hall = true
					break
			for offset in [-1,1,-columns,columns]:
				var next: int = current+offset
				if next<0 or next>=cells.size() or cells[next]!=-2:
					continue
				if offset in [-1,1] and next/columns!=current/columns:
					continue
				cells[next] = component
				queue.append(next)
		components.append({"area":area*CELL*CELL,"center":center/maxi(1,area)})
		if hall:
			hall_components[component] = true
	var links := {}
	var room_has_hall := {}
	for wall_index in walls.size():
		var wall: Dictionary = walls[wall_index]
		for door in wall.doors:
			var mid: Vector2 = inv*((door.a+door.b)*.5)
			var sides := _door_sides(mid,wall.axis,bounds,columns,rows,cells)
			var linked := []
			for component in sides:
				if component>=0 and component not in linked:
					linked.append(component)
			if linked.size()>1:
				for component in linked:
					for other in linked:
						if other!=component:
							links[str(component)+":"+str(other)] = true
			var faces_hall := false
			for component in linked:
				if hall_components.has(component):
					faces_hall = true
					for other in linked:
						room_has_hall[other] = true
			if not faces_hall:
				faces_hall = _faces_hall(mid,wall.axis,halls,walls)
			if not faces_hall:
				result.off_hall_doors.append({"center":Routes.frame(f)*mid,"level":0})
	for component in components.size():
		if hall_components.has(component) or components[component].area<MIN_ROOM_AREA:
			continue
		result.rooms_total += 1
		var connected := false
		for key in links:
			if key.begins_with(str(component)+":") or key.ends_with(":"+str(component)):
				connected = true
				break
		var center: Vector2 = components[component].center
		if not connected:
			result.missing_doors.append({"center":Routes.frame(f)*center,"area":components[component].area})
		if not room_has_hall.get(component,false):
			var candidate := _repair_candidate(component,walls,hall_components,bounds,columns,rows,cells,center)
			if not candidate.is_empty():
				candidate["point"] = Routes.frame(f)*candidate.point
				candidate["level"] = 0
				result.repair_points.append(candidate)
	result.ok = result.missing_doors.is_empty() and result.off_hall_doors.is_empty()
	for room in result.missing_doors:
		result.messages.append("房间无门洞 · 面积 %.1f m² · (%.1f, %.1f)" % [room.area,room.center.x,room.center.y])
	for door in result.off_hall_doors:
		result.messages.append("门洞未朝向通道 · (%.1f, %.1f)" % [door.center.x,door.center.y])
	return result

static func repair(f: PCGBuildingFootprint,level := -1) -> Dictionary:
	var preview := f.duplicate(true) as PCGBuildingFootprint
	var repaired := 0
	for pass_index in 12:
		var solved := Routes.solve(preview)
		if solved.error!="":
			return {"error":solved.error,"spec":f.interior_design.duplicate(true),"repaired":0}
		var check := inspect_solution(preview,solved)
		if check.ok or check.repair_points.is_empty():
			return {"error":"","spec":preview.interior_design,"room_check":check,"repaired":repaired}
		var changed := false
		for candidate in check.repair_points:
			var floor_index: int = candidate.level
			if level>=0 and floor_index!=level:
				continue
			var before: Dictionary = preview.interior_design.duplicate(true)
			var spec := preview.interior_design.duplicate(true)
			var floor_plan: Dictionary = solved.levels[floor_index]
			var error := Routes.set_door(spec,floor_index,floor_plan.walls,candidate.point,"open",.35)
			if error!="":
				continue
			preview.interior_design = spec
			var next := Routes.solve(preview)
			if next.error=="":
				var after := inspect_solution(preview,next)
				if after.missing_doors.size()+after.off_hall_doors.size()<check.missing_doors.size()+check.off_hall_doors.size():
					repaired += 1
					changed = true
					break
			preview.interior_design = before
		if not changed:
			return {"error":"","spec":preview.interior_design,"room_check":check,"repaired":repaired}
	var final_check := inspect_solution(preview,Routes.solve(preview))
	return {"error":"","spec":preview.interior_design,"room_check":final_check,"repaired":repaired}

static func _inside_regions(point: Vector2,regions: Array) -> bool:
	for region in regions:
		if Geometry2D.is_point_in_polygon(point,region):
			return true
	return false

static func _blocked(point: Vector2,walls: Array) -> bool:
	for wall in walls:
		var closest := Geometry2D.get_closest_point_to_segment(point,wall.a,wall.b)
		if point.distance_to(closest)<=Routes.PARTITION*.5+.025:
			return true
	return false

static func _cell(point: Vector2,bounds: Rect2,columns: int,rows: int,cells: PackedInt32Array) -> int:
	var grid := (point-bounds.position)/CELL
	var x := floori(grid.x)
	var y := floori(grid.y)
	if x<0 or y<0 or x>=columns or y>=rows:
		return -1
	return cells[y*columns+x]

static func _door_sides(mid: Vector2,axis: Vector2,bounds: Rect2,columns: int,rows: int,cells: PackedInt32Array) -> Array:
	var result := []
	var normal := Vector2(-axis.y,axis.x)
	for side in [-1,1]:
		var found := -1
		for distance in [.2,.32,.48]:
			found = _cell(mid+normal*distance*side,bounds,columns,rows,cells)
			if found>=0:
				break
		result.append(found)
	return result

static func _faces_hall(mid: Vector2,axis: Vector2,halls: Array,walls: Array) -> bool:
	var normal := Vector2(-axis.y,axis.x)
	for side in [-1,1]:
		for distance in [.3,.55,.9,1.35,HALL_REACH]:
			var point: Vector2 = mid+normal*distance*side
			var blocked := false
			for wall in walls:
				for solid in wall.solid:
					if Geometry2D.is_point_in_polygon(point,solid):
						blocked = true
						break
			if blocked:
				break
			for hall in halls:
				if Geometry2D.is_point_in_polygon(point,hall):
					return true
	return false

static func _repair_candidate(component: int,walls: Array,hall_components: Dictionary,bounds: Rect2,columns: int,rows: int,cells: PackedInt32Array,center: Vector2) -> Dictionary:
	var best := {}
	var best_distance := INF
	for wall in walls:
		var length: float = wall.a.distance_to(wall.b)
		var at := Routes.DOOR_WIDTH*.5+Routes.JAMB+.03
		while at<=length-Routes.DOOR_WIDTH*.5-Routes.JAMB-.03:
			var point: Vector2 = wall.a+wall.axis*at
			var sides := _door_sides(point,wall.axis,bounds,columns,rows,cells)
			for side in 2:
				var other: int = sides[1-side]
				if sides[side]==component and hall_components.has(other):
					var distance := point.distance_squared_to(center)
					if distance<best_distance:
						best_distance = distance
						best = {"point":point}
			at += CELL
	return best
