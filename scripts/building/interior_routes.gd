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
	for inner in Geometry2D.offset_polygon(outer,-INSET-.025,Geometry2D.JOIN_MITER):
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

# A split changes each local frame. Assign authored lines in world space
# before the source polygon is replaced, then validate both new rooms.
static func split(source: PCGBuildingFootprint,first: PackedVector2Array,second: PackedVector2Array) -> Dictionary:
	var rooms := [source.duplicate(true),source.duplicate(true)]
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
			for coords in [input[field]] if field=="stairs" else input[field]:
				var route := line(source,coords,width)
				var placed := false
				for room in rooms:
					if not _fits(room,route,LANDING if field=="stairs" else 0.):
						continue
					var target: Dictionary = room.interior_design if scope=="" else room.interior_design.levels[scope]
					var mapped := encode(room,route.a,route.b)
					if field=="stairs":
						target[field] = mapped
					else:
						target[field].append(mapped)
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
		if int(key)==f.floors-1 and changes.has("stairs") and not changes.stairs.is_empty():
			return _empty("顶层不能设置上行梯，请先恢复该层")
	var standard := _solve_floor(f,effective(spec,-1),{},true)
	if standard.error!="":
		standard.error = "标准层 · "+standard.error
		return standard
	var levels := []
	var incoming := {}
	var zones := []
	var warnings := PackedStringArray()
	for index in f.floors:
		var floor_plan := _solve_floor(f,effective(spec,index),incoming,index<f.floors-1)
		if floor_plan.error!="":
			return _empty("%dF · %s" % [index+1,floor_plan.error])
		if floor_plan.warning!="":
			warnings.append("%dF · %s" % [index+1,floor_plan.warning])
		levels.append(floor_plan)
		incoming = floor_plan.stair
		zones.append_array(floor_plan.zones)
	standard.levels = levels
	standard.zones = zones
	standard.warning = " / ".join(warnings)
	return standard

static func _padded(route: Dictionary, pad: float) -> Dictionary:
	var zone: PackedVector2Array = route.zone.duplicate()
	var axis: Vector2 = (route.b-route.a).normalized()
	for i in 4:
		zone[i] += axis*pad*(1 if i in [1,2] else -1)
	return {"zone":zone}

static func _clear(flight: Dictionary, out: Dictionary) -> bool:
	var full := _padded(flight,LANDING)
	if not _free(flight,out.halls) or not _free(full,out.walls):
		return false
	var below: Dictionary = out.incoming
	if below.is_empty() or (flight.a.is_equal_approx(below.a) and flight.b.is_equal_approx(below.b) and is_equal_approx(flight.width,below.width)):
		return true
	return _free(full,[below]) and _free(flight,[_padded(below,LANDING)])

static func _solve_floor(f,spec: Dictionary,incoming: Dictionary,up: bool) -> Dictionary:
	var out := _empty()
	out.incoming = incoming
	if not spec.stairs is Array or not spec.halls is Array or not spec.walls is Array or spec.halls.size()>12 or spec.walls.size()>32:
		return _empty("每层最多 12 段通道、32 段隔墙")
	for field in ["halls","walls"]:
		var wall: bool = field=="walls"
		for coords in spec[field]:
			if not _valid_line(coords):
				return _empty("划线坐标错误")
			var route := line(f,coords,PARTITION if wall else AISLE[spec.use])
			if route.a.distance_to(route.b)<.5 or not _fits(f,route,0):
				return _empty("线段需至少 0.5 m，且完整落在内墙以内")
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
	if not spec.stairs.is_empty():
		if not _valid_line(spec.stairs):
			return _empty("梯段坐标错误")
		var flight := line(f,spec.stairs,width)
		if flight.a.distance_to(flight.b)<count*.21:
			return _empty("梯段至少 %.2f m，箭头指向上层" % (count*.21))
		if not _fits(f,flight,LANDING):
			return _empty("梯段须在内墙内，起止各留 0.48 m 平台")
		if not _clear(flight,out):
			return _empty("楼梯与通道、隔墙或下层梯洞冲突")
		out.stair = flight
	elif f.floors>1:
		out.stair = _auto_stair(f,count,width,out)
		if out.stair.is_empty():
			out.warning = "无可用梯位，请扩大轮廓或调整划线"
	if not out.stair.is_empty():
		out.zones.append(_padded(out.stair,LANDING).zone)
	return out

static func _auto_stair(f,count: int,width: float,out: Dictionary) -> Dictionary:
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
			for dist in [.52+span*.5,.22+span*.5,2.35,3.5]:
				var mid: Vector2 = (a+b)*.5+n*dist
				var flight := line(f,encode(f,mid-axis*run*.5,mid+axis*run*.5),span)
				if _fits(f,flight,LANDING) and _clear(flight,out):
					flight.folded = folded
					return flight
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
		var mid: Vector2 = (hole[0]+hole[2])*.5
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
