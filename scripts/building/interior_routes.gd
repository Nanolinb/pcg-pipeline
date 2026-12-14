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
	var d: Vector2 = (route.b-route.a).normalized()
	var zone: PackedVector2Array = route.zone.duplicate()
	for i in 4:
		zone[i] += d*pad*(1 if i in [1,2] else -1)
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

static func solve(f) -> Dictionary:
	var spec: Dictionary = f.interior_design
	var out := {"error":"","warning":"","stair":{},"halls":[],"zones":[]}
	if spec.size()!=3 or not USES.has(spec.get("use")) or not spec.get("stairs") is Array or not spec.get("halls") is Array or spec.halls.size()>12:
		out.error = "用途或路线数据错误，每栋最多 12 段通道"
		return out
	for coords in spec.halls:
		if not _valid_line(coords):
			out.error = "通道坐标错误"
			return out
		var hall := line(f,coords,AISLE[spec.use])
		if hall.a.distance_to(hall.b)<.5 or not _fits(f,hall,0):
			out.error = "通道过短或超出内墙，请向内移动"
			return out
		out.halls.append(hall)
		out.zones.append(hall.zone)
	var count := ceili(f.floor_height/MAX_RISE)
	var width: float = STAIR[spec.use]
	if not spec.stairs.is_empty():
		if not _valid_line(spec.stairs):
			out.error = "梯段坐标错误"
			return out
		var flight := line(f,spec.stairs,width)
		if flight.a.distance_to(flight.b)<count*.21:
			out.error = "梯段至少 %.2f m，箭头指向上层" % (count*.21)
		elif not _fits(f,flight,.48):
			out.error = "梯段须在内墙内，起止各留 0.48 m 平台"
		elif not _free(flight,out.halls):
			out.error = "通道不能穿越梯洞，请接至楼梯平台"
		else:
			out.stair = flight
	elif f.floors>1:
		var p: PackedVector2Array = f.normalized_polygon()
		for k in p.size():
			var a := p[k]
			var b := p[(k+1)%p.size()]
			var axis := (b-a).normalized()
			var n := Vector2(-axis.y,axis.x)
			var run := minf(.26*count,a.distance_to(b)-1.5)
			if run<.21*count:
				continue
			for dist in [.52+width*.5,2.35,3.5]:
				var mid: Vector2 = (a+b)*.5+n*dist
				var flight := line(f,encode(f,mid-axis*run*.5,mid+axis*run*.5),width)
				if _fits(f,flight,.48) and _free(flight,out.halls):
					out.stair = flight
					break
			if not out.stair.is_empty():
				break
		if out.stair.is_empty():
			out.warning = "无合适直梯位置，请扩大轮廓或手绘"
	if not out.stair.is_empty() and f.floors>1:
		out.zones.append(out.stair.zone)
	return out

static func parts(route: Dictionary,low: float,high: float,stairs: bool) -> Array:
	var delta: Vector2 = route.b-route.a
	var count := ceili((high-low)/MAX_RISE) if stairs else 1
	var parts_out := []
	for i in count:
		var pos: Vector2 = route.a+delta*(float(i)+.5)/count
		var top := lerpf(low,high,float(i+1)/count)
		var thick := minf(.16,top-low) if stairs else .018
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
