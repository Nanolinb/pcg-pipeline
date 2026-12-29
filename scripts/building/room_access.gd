extends RefCounted

const Routes = preload("res://scripts/building/interior_routes.gd")
const EPS := .0001

# Temporarily seal doors using the actual clipped wall strips. Sweep the
# remaining floor in vertical slabs; adjacent trapezoids that share a free
# interval are in the same space. This also handles nested and shared walls.
static func _edges(poly:PackedVector2Array,sign_value:int,edges:Array,xs:Dictionary):
	if PCGBuildingFootprint.signed_area(poly)<0: sign_value *= -1
	for i in poly.size():
		var a := poly[i-1]
		var b := poly[i]
		xs[a.x] = true
		if absf(b.x-a.x)<EPS: continue
		edges.append({"a":a,"b":b,"delta":sign_value if b.x>a.x else -sign_value})

static func _y(edge:Dictionary,x:float) -> float:
	return edge.a.y+(x-edge.a.x)*(edge.b.y-edge.a.y)/(edge.b.x-edge.a.x)

static func _root(cells:Array,index:int) -> int:
	while cells[index].parent!=index:
		cells[index].parent = cells[cells[index].parent].parent
		index = cells[index].parent
	return index

static func _spaces(skin:Array,walls:Array) -> Dictionary:
	var edges := []
	var xs := {}
	for poly in skin: _edges(poly,1,edges,xs)
	for wall in walls: _edges(wall.zone,-1,edges,xs)
	for i in edges.size():
		var a:Dictionary = edges[i]
		for j in i:
			var b:Dictionary = edges[j]
			var cross = Geometry2D.segment_intersects_segment(a.a,a.b,b.a,b.b)
			if cross!=null: xs[cross.x] = true
	var cuts := xs.keys()
	cuts.sort()
	var cells := []
	var previous := []
	var left:float = cuts[0]
	for right in cuts:
		if right-left<EPS: continue
		var mid:float = (left+right)*.5
		var hits := []
		for edge in edges:
			if (edge.a.x<mid)!=(edge.b.x<mid):
				edge.y = _y(edge,mid)
				hits.append(edge)
		hits.sort_custom(func(a,b): return a.y<b.y)
		var depth := 0
		var top := {}
		var current := []
		for hit in hits:
			depth += hit.delta
			if depth==1:
				top = hit
			elif not top.is_empty():
				if hit.y-top.y>EPS:
					var id := cells.size()
					var low := Vector2(_y(top,left),_y(hit,left))
					var high := Vector2(_y(top,right),_y(hit,right))
					var poly := PackedVector2Array([Vector2(left,low.x),Vector2(right,high.x),Vector2(right,high.y),Vector2(left,low.y)])
					cells.append({"parent":id,"poly":poly,"high":high,"area":(right-left)*(hit.y-top.y),
						"point":Vector2(mid,(top.y+hit.y)*.5)})
					current.append(id)
					for other in previous:
						var span:Vector2 = cells[other].high
						if minf(span.y,low.y)-maxf(span.x,low.x)>EPS:
							cells[_root(cells,other)].parent = id
				top = {}
		previous = current
		left = right
	var spaces := {}
	for i in cells.size():
		var id := _root(cells,i)
		if not spaces.has(id):
			spaces[id] = {"cells":[],"area":0.,"largest":0.,"doors":[],"hall":false}
		var space:Dictionary = spaces[id]
		space.cells.append(cells[i].poly)
		space.area += cells[i].area
		if cells[i].area>space.largest:
			space.largest = cells[i].area
			space.point = cells[i].point
	return spaces

static func _which(spaces:Dictionary,p:Vector2) -> int:
	for id in spaces:
		for cell in spaces[id].cells:
			if Geometry2D.is_point_in_polygon(p,cell): return id
	return -1

# Test the outward normal against actual strip edges. A nearby hall around
# a corner or behind the room is not a direct entrance.
static func _facing(center:Vector2,outward:Vector2,skin:Array,plan:Dictionary,own:Dictionary) -> Dictionary:
	var nearest := INF
	for hall in plan.halls:
		var zone:PackedVector2Array = hall.zone
		for i in zone.size():
			var a := zone[i-1]-center
			var b := zone[i]-center
			var d := b-a
			var det := outward.cross(d)
			if absf(det)<EPS: continue
			var t := a.cross(d)/det
			var u := a.cross(outward)/det
			if t>0 and u>=-EPS and u<=1.+EPS:
				nearest = minf(nearest,t)
	var door := {"center":center,"normal":outward,"state":"away" if not plan.halls.is_empty() else "unmarked"}
	if is_inf(nearest): return door
	var end := center+outward*nearest
	var path := {"zone":Routes._strip(center,end,Routes.DOOR_WIDTH-.002)}
	door.state = "blocked"
	var inside := false
	for poly in skin:
		if Geometry2D.clip_polygons(path.zone,poly).is_empty(): inside = true
	if not inside: return door
	for zone in plan.get("floor_holes",[]):
		if not Geometry2D.intersect_polygons(path.zone,zone).is_empty(): return door
	for wall in plan.walls:
		if wall!=own and not Routes._free(path,[wall]): return door
	for key in ["stair","incoming"]:
		var stair:Dictionary = plan.get(key,{})
		if not stair.is_empty() and not Routes._free(path,[stair]): return door
	door.state = "ok"
	door.end = end
	return door

static func inspect(f:PCGBuildingFootprint,plan:Dictionary) -> Dictionary:
	var result := {"rooms":[],"missing":0,"away":0,"blocked":0,"unmarked":0,"ok":0}
	if plan.walls.is_empty(): return result
	var skin := FootprintGeometryOps.wall_rooms(f.normalized_polygon(),Routes.INSET)
	if skin.is_empty(): return result
	var barriers:Array = plan.walls.duplicate()
	for zone in plan.get("floor_holes",[]): barriers.append({"zone":zone})
	var spaces := _spaces(skin,barriers)
	for hall in plan.halls:
		var id := _which(spaces,(hall.a+hall.b)*.5)
		if id>=0: spaces[id].hall = true
	for wall in plan.walls:
		var n:Vector2 = wall.axis.orthogonal()
		for door in wall.doors:
			var center:Vector2 = (door.a+door.b)*.5
			var a := _which(spaces,center+n*(Routes.PARTITION*.5+.003))
			var b := _which(spaces,center-n*(Routes.PARTITION*.5+.003))
			if a==b: continue
			for id in [a,b]:
				if id<0 or spaces[id].hall: continue
				spaces[id].doors.append(_facing(center,-n if id==a else n,skin,plan,wall))
	for room in spaces.values():
		if room.hall or room.area<.001: continue
		room.state = "missing"
		for door in room.doors:
			if door.state=="ok":
				room.state = "ok"
				break
			if room.state!="blocked": room.state = door.state
		result[room.state] += 1
		result.rooms.append(room)
	return result

# Inspect each distinct affected floor. A standard floor may inherit its walls
# but have different corridors, incoming flights or stairs on different levels.
static func report(f:PCGBuildingFootprint,solved:Dictionary,level:int) -> Dictionary:
	var cache := {}
	var worst := {"issues":-1}
	var affected := []
	for i in solved.levels.size():
		if level>=0 and i!=level: continue
		if level<0 and f.interior_design.get("levels",{}).get(str(i),{}).has("walls"): continue
		var plan:Dictionary = solved.levels[i]
		var key := [Routes.effective(f.interior_design,i).halls,plan.stair.get("zone"),plan.incoming.get("zone"),plan.get("floor_holes",[])]
		if not cache.has(key): cache[key] = inspect(f,plan)
		var item:Dictionary = cache[key]
		var issues:int = item.missing+item.away+item.blocked
		if issues>0: affected.append(str(i+1)+"F")
		if issues>worst.issues or (issues==worst.issues and item.unmarked>worst.unmarked):
			worst = item.duplicate()
			worst.issues = issues
			worst.level = i
	if worst.issues<0:
		worst = inspect(f,solved)
		worst.issues = worst.missing+worst.away+worst.blocked
		worst.level = -1
	worst.affected = affected
	return worst
