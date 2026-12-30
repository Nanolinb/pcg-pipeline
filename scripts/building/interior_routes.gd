@tool
extends RefCounted

# Dimensions in metres are gameplay defaults. Saved gestures are integer mm
# in the footprint frame, so translating or rotating the building moves them.
const USES = {"warehouse":"仓库","workshop":"车间","office":"写字楼","housing":"住宅"}
const AISLE = {"warehouse":2.4,"workshop":2.0,"office":1.5,"housing":1.2}
const STAIR = {"warehouse":1.5,"workshop":1.4,"office":1.25,"housing":1.1}
const DEFAULT = {"use":"housing","stairs":[],"halls":[]}
const MAX_RISE = .18
const INSET = .18
const ROUTE_CLEARANCE = .025
const HALL_ERROR = "通道至少 0.5 m，整条通道须在内墙以内"
const Hangar = preload("res://scripts/building/hangar_space.gd")
const Roof = preload("res://scripts/building/roof.gd")
const Factory = preload("res://scripts/building/building_mesh_factory.gd")

static func frame(f) -> Transform2D:
	var p: PackedVector2Array = f.normalized_polygon()
	return Transform2D((p[1]-p[0]).angle(),p[0])

static func encode(f,a: Vector2,b: Vector2) -> Array:
	var inv := frame(f).affine_inverse()
	var p := inv*a*1000
	var q := inv*b*1000
	return [roundi(p.x),roundi(p.y),roundi(q.x),roundi(q.y)]

static func line(f,coords: Array,width: float) -> Dictionary:
	var tf := frame(f)
	var a := tf*(Vector2(coords[0],coords[1])*.001)
	var b := tf*(Vector2(coords[2],coords[3])*.001)
	var axis := (b-a).normalized()
	var side := Vector2(-axis.y,axis.x)*width*.5
	return {"a":a,"b":b,"width":width,"zone":PackedVector2Array([a-side,b-side,b+side,a+side])}

static func _valid_line(coords: Variant) -> bool:
	if not coords is Array or coords.size()!=4:
		return false
	for i in 4:
		var v: Variant = coords[i]
		if not (v is int or v is float) or not is_finite(v) or absf(v)>1000000 or floor(v)!=v:
			return false
		coords[i] = int(v)
	return true

static func _fits(f,route: Dictionary,pad: float) -> bool:
	var zone: PackedVector2Array = _padded(route,pad).zone
	var outer: PackedVector2Array = f.normalized_polygon()
	for inner in Geometry2D.offset_polygon(outer,-INSET-ROUTE_CLEARANCE,Geometry2D.JOIN_MITER):
		if Geometry2D.clip_polygons(zone,inner).is_empty():
			return true
	return false

static func _free(route: Dictionary,halls: Array) -> bool:
	for hall in halls:
		if not Geometry2D.intersect_polygons(route.zone,hall.zone).is_empty():
			return false
	return true

const PARTITION = .12
const LANDING = .48

# Wall endpoints snap to the actual inside face. The guide stays in its
# original frame, so opening offsets survive moves, rotations and splits.
const SNAP = .32
const DOOR_WIDTH = 1.
const JAMB = .12

# Position new gestures only. Stored lines, split/reload and AI inputs keep
# their exact coordinates and must pass the same full-width fit check.
static func hall_gesture(f,a: Vector2,b: Vector2,grid := 0.) -> Dictionary:
	var width: float = AISLE[f.interior_design.use]
	var poly: PackedVector2Array = f.normalized_polygon()
	var p := a.snapped(Vector2.ONE*grid) if grid>0 else a
	var q := b.snapped(Vector2.ONE*grid) if grid>0 else b
	var direction := (b-a).normalized()
	var best := INF
	var snap_normal := Vector2.ZERO
	# A parallel drag references the outer edge of the strip, not its axis.
	# Use the unsnapped gesture to recognize rotated and off-grid facades.
	for i in poly.size():
		var corner := poly[i]
		var edge := poly[(i+1)%poly.size()]-corner
		var tangent := edge.normalized()
		if absf(direction.cross(tangent))>.05:
			continue
		var inward := Vector2(-tangent.y,tangent.x)
		var center := (a+b)*.5-corner
		if center.dot(tangent)<0 or center.dot(tangent)>edge.length():
			continue
		var distance := center.dot(inward)
		var target := INSET+ROUTE_CLEARANCE+width*.5
		if distance < -SNAP or distance > target+SNAP or absf(distance-target)>=best:
			continue
		best = absf(distance-target)
		p = a+inward*(target-(a-corner).dot(inward))
		q = b+inward*(target-(b-corner).dot(inward))
		snap_normal = inward
	var original := encode(f,p,q)
	if a.distance_to(b)<.49999 or p.is_equal_approx(q):
		return {"coords":original,"snapped":false,"valid":false}
	var axis := (q-p).normalized()
	for rounding in [0.,.001]:
		# A 1 mm inward retry handles quantization at rotated walls.
		var start := _hall_tip(poly,p+snap_normal*rounding,axis,width,rounding)
		var end := _hall_tip(poly,q+snap_normal*rounding,-axis,width,rounding)
		var coords := encode(f,start,end)
		var route := line(f,coords,width)
		if (route.b-route.a).dot(axis)>=.49999 and _fits(f,route,0):
			return {"coords":coords,"snapped":snap_normal!=Vector2.ZERO or coords!=original,"valid":true}
	return {"coords":original,"snapped":false,"valid":false}

static func _hall_tip(poly: PackedVector2Array,tip: Vector2,axis: Vector2,width: float,rounding: float) -> Vector2:
	var best := INF
	var result := tip
	for i in poly.size():
		var corner := poly[i]
		var edge := poly[(i+1)%poly.size()]-corner
		var tangent := edge.normalized()
		var normal := Vector2(-tangent.y,tangent.x)
		var approach := normal.dot(axis)
		if approach<.25:
			continue
		# At an oblique wall the nearer of the two end corners limits travel.
		var projected := absf(axis.dot(tangent))*width*.5
		var offset := (tip-corner).dot(normal)
		var gap := offset-(INSET+ROUTE_CLEARANCE+projected)
		if offset < -SNAP or gap>SNAP or absf(gap)>=best:
			continue
		var shift := (rounding-gap)/approach
		if absf(shift)>width+.5:
			continue
		var candidate := tip+axis*shift
		var along := (candidate-corner).dot(tangent)
		if along<0 or along>edge.length():
			continue
		result = candidate
		best = absf(gap)
	return result

static func _strip(a: Vector2,b: Vector2,width: float) -> PackedVector2Array:
	var axis := (b-a).normalized()
	var side := Vector2(-axis.y,axis.x)*width*.5
	return PackedVector2Array([a-side,b-side,b+side,a+side])

static func wall_path(f,a: Vector2,b: Vector2) -> Dictionary:
	if a.distance_to(b)<.1:
		return {}
	var axis := (b-a).normalized()
	var probe := PackedVector2Array([a-axis*(SNAP+.01),b+axis*(SNAP+.01)])
	for room in FootprintGeometryOps.wall_rooms(f.normalized_polygon(),INSET):
		for segment in Geometry2D.intersect_polyline_with_polygon(probe,room):
			var first: Vector2 = segment[0]
			var last: Vector2 = segment[-1]
			if (last-first).dot(axis)<0:
				var temp := first
				first = last
				last = temp
			var left := first.distance_to(a)<=SNAP+.001
			var right := last.distance_to(b)<=SNAP+.001
			if not left and (first-a).dot(axis)>0 or not right and (last-b).dot(axis)<0:
				continue
			var p := first if left else a
			var q := last if right else b
			if (q-p).dot(axis)<.4999:
				continue
			# Trim the *full thickness*, including diagonal end faces. A strip
			# across a courtyard must never turn into two disconnected walls.
			var shape := _strip(p-axis*(.5 if left else 0.),q+axis*(.5 if right else 0.),PARTITION)
			var pieces := Geometry2D.intersect_polygons(shape,room)
			if pieces.size()!=1:
				continue
			var zone: PackedVector2Array = pieces[0]
			if PCGBuildingFootprint.signed_area(zone)<0:
				zone.reverse()
			return {"a":p,"b":q,"width":PARTITION,"zone":zone,"origin":a,"axis":axis,
				"left":left,"right":right,"doors":[],"solid":[]}
	return {}

static func _pier(wall: Dictionary,a: Vector2,b: Vector2):
	var start := a
	var end := b
	if a.is_equal_approx(wall.a):
		start -= wall.axis*.51
	if b.is_equal_approx(wall.b):
		end += wall.axis*.51
	for shape in Geometry2D.intersect_polygons(wall.zone,_strip(start,end,PARTITION+.02)):
		if PCGBuildingFootprint.signed_area(shape)<0:
			shape.reverse()
		wall.solid.append(shape)

static func _openings(wall: Dictionary,doors: Array) -> String:
	if doors.size()>16:
		return "一段隔墙最多 16 个门洞"
	var cursor: Vector2 = wall.a
	for door in doors:
		if not door is Dictionary or door.size()!=2 or door.get("kind") not in ["open","leaf"]:
			return "门洞类型错误"
		var mm: Variant = door.get("at")
		if not (mm is int or mm is float) or not is_finite(mm) or mm!=floor(mm) or mm<0 or mm>3000000:
			return "门洞位置错误"
		door.at = int(mm)
		var center: Vector2 = wall.origin+wall.axis*door.at*.001
		var a: Vector2 = center-wall.axis*DOOR_WIDTH*.5
		var b: Vector2 = center+wall.axis*DOOR_WIDTH*.5
		if (a-cursor).dot(wall.axis)<JAMB-.0001 or (wall.b-b).dot(wall.axis)<JAMB-.0001:
			return "门洞宽 1 m，距墙端和其他洞口至少 0.12 m"
		var zone := _strip(a,b,PARTITION-.002)
		if not Geometry2D.clip_polygons(zone,wall.zone).is_empty():
			return "门洞超出墙面，请向中间移动"
		_pier(wall,cursor,a)
		wall.doors.append({"a":a,"b":b,"kind":door.kind,"zone":zone})
		cursor = b
	if doors.is_empty():
		wall.solid.append(wall.zone)
	else:
		_pier(wall,cursor,wall.b)
	return ""

# Legacy walls are four integers. Only walls with openings need extra fields.
static func _wall(f,item: Variant) -> Dictionary:
	var coords: Variant = item
	var doors := []
	if item is Dictionary:
		if item.size()!=2 or not item.get("doors") is Array or item.doors.is_empty():
			return {"error":"门洞数据错误"}
		coords = item.get("line")
		doors = item.doors
	if not _valid_line(coords):
		return {"error":"隔墙坐标错误"}
	var guide := line(f,coords,PARTITION)
	var wall := wall_path(f,guide.a,guide.b)
	if wall.is_empty():
		return {"error":"隔墙须在房间内连续延伸至少 0.5 m"}
	wall.error = _openings(wall,doors)
	return wall

static func set_door(spec: Dictionary,level: int,walls: Array,point: Vector2,kind: String,tolerance: float) -> String:
	var index := -1
	var distance := tolerance
	for i in walls.size():
		var q := Geometry2D.get_closest_point_to_segment(point,walls[i].a,walls[i].b)
		if point.distance_to(q)<=distance:
			distance = q.distance_to(point)
			index = i
	if index<0:
		return "请点在隔墙或已有门洞上"
	var wall: Dictionary = walls[index]
	var items: Array = effective(spec,level).walls.duplicate(true)
	var item: Variant = items[index]
	var coords: Array = item.line if item is Dictionary else item
	var doors: Array = item.doors if item is Dictionary else []
	var at := roundi((point-wall.origin).dot(wall.axis)*1000.)
	var hit := -1
	for i in doors.size():
		if absf(doors[i].at-at)<=DOOR_WIDTH*500.+1:
			hit = i
			break
	if kind=="solid":
		if hit<0:
			return "请点击要补回实墙的门洞"
		doors.remove_at(hit)
	elif hit>=0:
		doors[hit].kind = kind
	else:
		doors.append({"at":at,"kind":kind})
		doors.sort_custom(func(x,y): return x.at<y.at)
	items[index] = coords if doors.is_empty() else {"line":coords,"doors":doors}
	if level<0:
		spec.walls = items
	else:
		if not spec.has("levels"):
			spec.levels = {}
		if not spec.levels.has(str(level)):
			spec.levels[str(level)] = {}
		spec.levels[str(level)].walls = items
	return ""

static func effective(spec: Dictionary, level: int) -> Dictionary:
	var merged := {"use":spec.use,"stairs":spec.stairs,"halls":spec.halls,"walls":spec.get("walls",[])}
	if level >= 0:
		merged.merge(spec.get("levels",{}).get(str(level),{}),true)
	return merged

# Only override the field edited. Other fields still follow the standard plan.
static func edit(spec: Dictionary, level: int, field: String, coords: Array) -> void:
	var dest := spec
	if level >= 0:
		if not spec.has("levels"):
			spec.levels = {}
		if not spec.levels.has(str(level)):
			spec.levels[str(level)] = {}
		dest = spec.levels[str(level)]
	if field=="stairs" or coords.is_empty():
		dest[field] = coords
	else:
		dest[field] = dest.get(field,spec.get(field,[])).duplicate(true)
		dest[field].append(coords)

static func reset(spec: Dictionary, level: int) -> void:
	if spec.has("levels"):
		spec.levels.erase(str(level))
		if spec.levels.is_empty():
			spec.erase("levels")

# Editing the first facade changes the local frame. Always re-encode from
# the initial gestures so a long drag does not accumulate rounding error.
static func reframe(f: PCGBuildingFootprint,original: Transform2D,design: Dictionary):
	if f.normalized_polygon().size()<3:
		return
	var next := design.duplicate(true)
	var change := frame(f).affine_inverse()*original
	if not change.is_equal_approx(Transform2D.IDENTITY):
		var scopes := [next]
		scopes.append_array(next.get("levels",{}).values())
		for scope in scopes:
			for key in ["walls","halls","stairs"]:
				if not scope.has(key) or scope[key].is_empty():
					continue
				for item in [scope[key]] if key=="stairs" else scope[key]:
					var coords: Array = item.line if item is Dictionary else item
					for i in [0,2]:
						var pt := change*(Vector2(coords[i],coords[i+1])*.001)
						coords[i] = roundi(pt.x*1000.)
						coords[i+1] = roundi(pt.y*1000.)
	f.interior_design = next

# A split changes each local frame. Assign authored lines in world space
# before the source polygon is replaced, then validate both new rooms.
static func split(source: PCGBuildingFootprint,first: PackedVector2Array,second: PackedVector2Array) -> Dictionary:
	var rooms := [source.duplicate(true),source.duplicate(true)]
	for room in rooms:
		room.handles = PackedVector2Array()
	rooms[0].polygon = first
	rooms[1].polygon = second
	var spec := source.interior_design
	var scopes := [""]
	scopes.append_array(spec.get("levels",{}).keys())
	for scope in scopes:
		var input: Dictionary = spec if scope=="" else spec.levels[scope]
		var title := "标准层" if scope=="" else "%dF" % (int(scope)+1)
		for field in ["stairs","walls","halls"]:
			if not input.has(field) or input[field].is_empty():
				continue
			for room in rooms:
				var target: Dictionary = room.interior_design if scope=="" else room.interior_design.levels[scope]
				target[field] = []
			var width: float = {"stairs":STAIR[spec.use],"walls":PARTITION,"halls":AISLE[spec.use]}[field]
			for item in [input[field]] if field=="stairs" else input[field]:
				var coords: Array = item.line if item is Dictionary else item
				var route := line(source,coords,width)
				var placed := false
				for room in rooms:
					if field=="walls":
						var original := _wall(source,item)
						var clipped := wall_path(room,route.a,route.b)
						if clipped.is_empty() or clipped.a.distance_to(original.a)>.002 or clipped.b.distance_to(original.b)>.002:
							continue
					elif not _fits(room,route,LANDING if field=="stairs" else 0.):
						continue
					var target: Dictionary = room.interior_design if scope=="" else room.interior_design.levels[scope]
					var mapped := encode(room,route.a,route.b)
					if field=="stairs":
						target[field] = mapped
					else:
						target[field].append({"line":mapped,"doors":item.doors.duplicate(true)} if item is Dictionary else mapped)
					placed = true
					break
				if not placed:
					var label: String = {"stairs":"楼梯","walls":"隔墙","halls":"通道"}[field]
					return {"error":"%s 的%s与切分边冲突，已保留原平面。" % [title,label]}
	for room in rooms:
		var result := solve(room)
		if result.error!="":
			return {"error":result.error}
	return {"error":"","first":rooms[0].interior_design,"second":rooms[1].interior_design}

static func _empty(message := "") -> Dictionary:
	return {"error":message,"warning":"","stair":{},"incoming":{},"halls":[],"walls":[],"zones":[]}

static func solve(f) -> Dictionary:
	var spec: Dictionary = f.interior_design
	if not USES.has(spec.get("use")) or not spec.has_all(["stairs","halls"]) or not spec.get("levels",{}) is Dictionary:
		return _empty("用途或路线数据错误")
	for key in spec:
		if key not in ["use","stairs","halls","walls","levels"]:
			return _empty("未知室内字段")
	for key in spec.get("levels",{}):
		if not key is String or not key.is_valid_int() or str(int(key))!=key or int(key)<0 or int(key)>=f.floors:
			return _empty("楼层有独立布局，请先恢复标准层再减层")
		var changes: Variant = spec.levels[key]
		if not changes is Dictionary or changes.is_empty():
			return _empty("楼层布局错误")
		for field in changes:
			if field not in ["stairs","halls","walls"] or not changes[field] is Array:
				return _empty("楼层字段错误")
		if not Roof.attic(f) and int(key)==f.floors-1 and changes.has("stairs") and not changes.stairs.is_empty():
			return _empty("顶层不能设置上行梯，请先恢复该层")
	var space := Hangar.solve(f)
	if space.error!="": return _empty(space.error)
	var standard := _solve_floor(f,effective(spec,-1),{},true,false,Hangar.voids(space,0.))
	if standard.error!="":
		standard.error = "标准层 · "+standard.error
		return standard
	var levels := []
	var incoming := {}
	var zones := []
	var warnings := PackedStringArray()
	for index in f.floors:
		var attic:bool = index==f.floors-1 and Roof.attic(f)
		var holes := Hangar.voids(space,index*f.floor_height)
		var floor_plan := _solve_floor(f,effective(spec,index),incoming,index<f.floors-1 or attic,attic,holes,index)
		if not holes.is_empty() and floor_plan.warning!="":
			return _empty("%dF · 回廊无可用梯位，请加宽回廊或调整楼梯" % (index+1))
		if floor_plan.error!="":
			return _empty("%dF · %s" % [index+1,floor_plan.error])
		if floor_plan.warning!="":
			warnings.append("%dF · %s" % [index+1,floor_plan.warning])
		levels.append(floor_plan)
		incoming = floor_plan.stair
		zones.append_array(floor_plan.zones)
	standard.hangar = space
	standard.levels = levels
	standard.zones = zones
	standard.warning = " / ".join(warnings)
	return standard

static func lost_stair(before: Dictionary,after: Dictionary) -> String:
	for i in before.levels.size():
		if not before.levels[i].stair.is_empty() and after.levels[i].stair.is_empty():
			return "%dF 原有楼梯将被阻断，请调整位置" % [i+1]
	return ""

static func _padded(route: Dictionary, pad: float) -> Dictionary:
	var zone: PackedVector2Array = route.zone.duplicate()
	var axis: Vector2 = (route.b-route.a).normalized()
	for i in 4:
		zone[i] += axis*pad*(1 if i in [1,2] else -1)
	return {"zone":zone}

static func _clear(flight: Dictionary, out: Dictionary) -> bool:
	var full := _padded(flight,LANDING)
	if not _free(full,out.get("reserved",[])): return false
	if not _free(flight,out.halls) or not _free(full,out.walls) or not _free(full,out.get("ports",[])):
		return false
	var below: Dictionary = out.incoming
	if below.is_empty() or (flight.a.is_equal_approx(below.a) and flight.b.is_equal_approx(below.b) and is_equal_approx(flight.width,below.width)):
		return true
	return _free(full,[below]) and _free(flight,[_padded(below,LANDING)])

static func _solve_floor(f,spec: Dictionary,incoming: Dictionary,up: bool,attic := false,voids:=[],index:=0) -> Dictionary:
	var out := _empty()
	out.incoming = incoming
	out.voids = voids
	out.floor_holes = voids if index>0 else []
	out.reserved = []
	for zone in voids:
		out.reserved.append({"zone":zone})
		out.zones.append(zone)
	if attic:
		out.ports = f.attic_ports
		for port in out.ports:
			if not _free(port,out.reserved): return _empty("挑空区与阁楼廊桥入口冲突")
			if not incoming.is_empty() and not _free(port,[incoming]):
				return _empty("下层梯洞与廊桥入口冲突，请调整下层楼梯")
			out.zones.append(port.zone)
	if not spec.stairs is Array or not spec.halls is Array or not spec.walls is Array or spec.halls.size()>12 or spec.walls.size()>32:
		return _empty("每层最多 12 段通道、32 段隔墙")
	for field in ["halls","walls"]:
		var wall: bool = field=="walls"
		for coords in spec[field]:
			var route: Dictionary
			if wall:
				route = _wall(f,coords)
				if route.error!="":
					return _empty(route.error)
				for previous in out.walls:
					if not _free(previous,route.doors) or not _free(route,previous.doors):
						return _empty("门洞与其他隔墙相交")
			else:
				if not _valid_line(coords):
					return _empty("通道坐标错误")
				route = line(f,coords,AISLE[spec.use])
				if route.a.distance_to(route.b)<.5 or not _fits(f,route,0):
					return _empty(HALL_ERROR)
			if (wall or index>0) and not _free(route,out.reserved):
				return _empty("保留手绘隔墙和通道，请避开机库挑空区及门口")
			if wall and attic and not _free(route,out.ports):
				return _empty("保留手绘墙 · 请为廊桥预留入口")
			if wall and not _free(route,out.halls):
				return _empty("隔墙不能截断通道")
			if not incoming.is_empty() and not _free(route,[_padded(incoming,LANDING if wall else 0.)]):
				return _empty("请避开下层梯洞和平台")
			out[field].append(route)
			out.zones.append(route.zone)
	if not up:
		return out
	var count := ceili(f.floor_height/MAX_RISE)
	var width: float = STAIR[spec.use]
	var patches := Roof.clearance_patches(f) if attic else []
	if not spec.stairs.is_empty():
		if not _valid_line(spec.stairs):
			return _empty("梯段坐标错误")
		var flight := line(f,spec.stairs,width)
		if flight.a.distance_to(flight.b)<count*.21:
			return _empty("梯段至少 %.2f m，箭头指向上层" % (count*.21))
		if not _fits(f,flight,LANDING):
			return _empty("梯段须在内墙内，起止各留 0.48 m 平台")
		if attic and not _free(_padded(flight,LANDING),out.ports):
			return _empty("保留手绘梯 · 请避开廊桥入口")
		if not _free(_padded(flight,LANDING),out.reserved): return _empty("保留手绘梯，请避开挑空区和机库门")
		if not _clear(flight,out):
			return _empty("楼梯与通道、隔墙或下层梯洞冲突")
		if attic:
			var clearance := Roof.headroom(flight,flight_parts(flight,-f.floor_height,0),patches)
			if clearance<1.999:
				return _empty("保留手绘梯 · 净高 %.2f m，缺少 %d cm" % [clearance,ceili((2.-clearance)*100.-.01)])
		out.stair = flight
	elif f.floors>1 or attic:
		out.stair = _auto_stair(f,count,width,out,patches)
		if attic and out.stair.is_empty():
			return _empty("阁楼无可用梯位，需 2 m 净高。请增高屋顶或调整坡向")
		if out.stair.is_empty():
			out.warning = "无可用梯位，请扩大轮廓或调整划线"
	if not out.stair.is_empty():
		out.zones.append(_padded(out.stair,LANDING).zone)
	return out

static func _auto_stair(f,count: int,width: float,out: Dictionary,patches := []) -> Dictionary:
	var p: PackedVector2Array = f.normalized_polygon()
	for folded in [false,true]:
		var span := width*2+.08 if folded else width
		var steps := ceili(count*.5) if folded else count
		var landing := LANDING if folded else 0.
		for k in p.size():
			var a := p[k]
			var b := p[(k+1)%p.size()]
			var axis := (b-a).normalized()
			var n := Vector2(-axis.y,axis.x)
			var run := minf(.26*steps+landing,a.distance_to(b)-1.4)
			if run<.21*steps+landing:
				continue
			var offsets := [.52+span*.5,.22+span*.5,2.35,3.5]
			if not patches.is_empty():
				var center := Roof.BOUNDS.polygon_bounds(p).get_center()
				offsets.append((center-a).dot(n))
			var shifts := [0.]
			if not out.get("reserved",[]).is_empty(): shifts.append_array([-.25,.25,-.45,.45])
			elif not patches.is_empty():
				shifts.append_array([-.25,.25])
			for shift in shifts:
				for dist in offsets:
					var mid:Vector2 = (a+b)*.5+n*dist+axis*(a.distance_to(b)-run-1.4)*shift
					var delta := axis*run*.5
					var flight := line(f,encode(f,mid-delta,mid+delta),span)
					if not _fits(f,flight,LANDING) or not _clear(flight,out): continue
					flight.folded = folded
					if patches.is_empty(): return flight
					for direction in [flight,line(f,encode(f,mid+delta,mid-delta),span)]:
						direction.folded = folded
						if Roof.headroom(direction,flight_parts(direction,-f.floor_height,0),patches)>=1.999:
							return direction
	return {}

static func flight_parts(route: Dictionary,low: float,high: float) -> Array:
	if not route.get("folded",false):
		return parts(route,low,high,true)
	var axis: Vector2 = (route.b-route.a).normalized()
	var width: float = (route.width-.08)*.5
	var side := Vector2(-axis.y,axis.x)*((width+.08)*.5)
	var turn: Vector2 = route.b-axis*LANDING
	var mid := (high+low)*.5
	var result := parts({"a":route.a-side,"b":turn-side,"width":width},low,mid,true)
	var center := turn+axis*LANDING*.5
	result.append({"size":Vector3(LANDING,.12,route.width),"center":Vector3(center.x,mid-.06,center.y),"basis":Basis(Vector3.UP,-axis.angle())})
	result.append_array(parts({"a":turn+side,"b":route.a+side,"width":width},mid,high,true))
	return result

static func parts(route: Dictionary,low: float,high: float,stairs: bool) -> Array:
	var delta: Vector2 = route.b-route.a
	var count := ceili((high-low)/MAX_RISE-.00001) if stairs else 1
	var parts_out := []
	for i in count:
		var pos: Vector2 = route.a+delta*(float(i)+.5)/count
		var top := lerpf(low,high,float(i+1)/count)
		var thick := (high-low)/count if stairs else .018
		parts_out.append({"size":Vector3(delta.length()/count,thick,route.width),
			"center":Vector3(pos.x,top-thick*.5,pos.y),"basis":Basis(Vector3.UP,-delta.angle())})
	return parts_out

# Split through each hole before subtraction so an interior ring never becomes
# a filled cap. Each remaining simple polygon is extruded independently.
static func slab(poly: PackedVector2Array,holes: Array,thickness: float) -> ArrayMesh:
	if holes.is_empty():
		return Factory.extrude(poly,thickness)
	var pieces := [poly]
	for hole in holes:
		var next := []
		var mid := FootprintGeometryOps.polygon_bounds(hole).get_center()
		for shape in pieces:
			if Geometry2D.intersect_polygons(shape,hole).is_empty():
				next.append(shape)
				continue
			for side in [-1,1]:
				var clip := PackedVector2Array([mid+Vector2(0,-5000),mid+Vector2(5000*side,-5000),
					mid+Vector2(5000*side,5000),mid+Vector2(0,5000)])
				for half in Geometry2D.intersect_polygons(shape,clip):
					next.append_array(Geometry2D.clip_polygons(half,hole))
		pieces = next
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for piece in pieces:
		if absf(PCGBuildingFootprint.signed_area(piece))<.0001:
			continue
		if PCGBuildingFootprint.signed_area(piece)<0:
			piece.reverse()
		st.append_from(Factory.extrude(piece,thickness),0,Transform3D.IDENTITY)
	return st.commit()
