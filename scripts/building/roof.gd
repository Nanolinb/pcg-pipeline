@tool
extends RefCounted

const TYPES := ["flat","shed","gable","hip","saw","arch"]
const LABELS := ["平顶","单坡","双坡","四坡","锯齿","拱形"]
const BOUNDS := preload("res://scripts/building/footprint_geometry_ops.gd")
const RANGES := {"rise":[.1,30.],"angle":[-180.,180.],"overhang":[0.,2.],"bays":[1,16],"cut":[.05,.95],"total":[2.,1600.],"storey":[2.,24.]}

static func valid(r:Dictionary) -> bool:
	if r.is_empty():
		return true
	if not r.get("space","closed") in ["open","attic","closed"] or not r.get("type") in TYPES or not r.get("split","auto") in ["auto","whole","manual"]:
		return false
	for k in RANGES:
		if not r.has(k):
			continue
		var v = r[k]
		if not (v is float or v is int) or not is_finite(v) or v<RANGES[k][0] or v>RANGES[k][1] or (k=="bays" and floor(v)!=v):
			return false
	return r.get("group",false) is bool and r.get("horizontal",false) is bool

static func pitched(r:Dictionary) -> bool:
	return r.get("type","flat")!="flat"

static func rise(r:Dictionary) -> float:
	return r.get("rise",3.) if pitched(r) else 0.

static func constraints(f) -> String:
	var r:Dictionary = f.roof
	if not valid(r):
		return "屋顶类型或参数越界"
	if r.has("total") and absf(f.height()+rise(r)-r.total)>.005:
		return "总高已锁定，请先解除总高锁或调整层高"
	if r.has("storey") and absf(f.floor_height-r.storey)>.001:
		return "层高已锁定"
	return ""

static func rectangle(a:Vector2,b:Vector2) -> PackedVector2Array:
	return PackedVector2Array([a,Vector2(b.x,a.y),b,Vector2(a.x,b.y)])

# Split in plan space before orienting the roof. An L's inside corner stays
# fixed when a designer extends the free end of the secondary wing.
static func zones(poly:PackedVector2Array,r:Dictionary) -> Array:
	if r.get("split","auto")=="whole":
		return [poly]
	var bounds := BOUNDS.polygon_bounds(poly)
	var axis := 0
	var position := bounds.position.x+bounds.size.x*float(r.get("cut",.5))
	if r.get("split","auto")=="auto":
		if poly.size()<6 or poly.size()>32:
			return [poly]
		var found := false
		for i in poly.size():
			var a := poly[i]-poly[i-1]
			var b := poly[(i+1)%poly.size()]-poly[i]
			if absf(a.x*a.y)>.001 or absf(b.x*b.y)>.001:
				return [poly]
			if a.cross(b)*(-1 if Geometry2D.is_polygon_clockwise(poly) else 1)<-.001:
				axis = 1 if bounds.size.x>bounds.size.y else 0
				position = poly[i][axis]
				found = true
		if not found:
			return [poly]
	elif r.get("horizontal",false):
		axis = 1
		position = bounds.position.y+bounds.size.y*float(r.get("cut",.5))
	var left := bounds.end
	var right := bounds.position
	left[axis] = position
	right[axis] = position
	var pieces := Geometry2D.intersect_polygons(poly,rectangle(bounds.position,left))
	pieces.append_array(Geometry2D.intersect_polygons(poly,rectangle(right,bounds.end)))
	return pieces if pieces.size()>1 else [poly]

static func frame(r:Dictionary) -> Transform2D:
	return Transform2D(deg_to_rad(float(r.get("angle",0))),Vector2.ZERO)

static func profile(kind:String,t:float) -> float:
	t = clampf(t,0.,1.)
	match kind:
		"arch": return sqrt(maxf(0.,4*t*(1.-t)))
		"gable": return 1.-absf(2*t-1.)
	return t

# Each patch has a linear height function, shared by collision, visuals and clearance.
static func patches(zone:PackedVector2Array,r:Dictionary) -> Array:
	var tf := frame(r)
	var local := tf.affine_inverse()*zone
	var bounds := BOUNDS.polygon_bounds(local)
	var a := bounds.position
	var b := bounds.end
	var c := bounds.get_center()
	var patches_out := []
	var kind:String = r.type
	if kind=="hip":
		var radius := minf(bounds.size.x,bounds.size.y)*.5
		var corners := rectangle(a,b)
		for i in 4:
			var p := corners[i]
			var q := corners[(i+1)%4]
			var u := p+(c-p).sign()*radius
			var v := q+(c-q).sign()*radius
			var face := PackedVector2Array([p,q,v])
			if not u.is_equal_approx(v): face.append(u)
			var d := (q-p).normalized()
			patches_out.append([face,p,Vector2(-d.y,d.x)/radius,0.])
	else:
		var n:int = {"shed":1,"gable":2,"saw":int(r.get("bays",4)),"arch":24}[kind]
		for i in n:
			var t := float(i)/n
			var s := float(i+1)/n
			var p := Vector2(lerpf(a.x,b.x,t),a.y)
			var q := Vector2(lerpf(a.x,b.x,s),b.y)
			var h0 := 0. if kind=="saw" else profile(kind,t)
			var h1 := 1. if kind=="saw" else profile(kind,s)
			patches_out.append([rectangle(p,q),p,Vector2((h1-h0)/(q.x-p.x),0),h0])
	var result := []
	for patch in patches_out:
		for part in Geometry2D.intersect_polygons(local,patch[0]):
			result.append({"poly":tf*part,"start":tf*patch[1],"slope":tf.basis_xform(patch[2]),"offset":patch[3],"rise":rise(r)})
	return result

static func level(patch:Dictionary,p:Vector2) -> float:
	return patch.rise*clampf((p-patch.start).dot(patch.slope)+patch.offset,0.,1.)

static func triangle(st:SurfaceTool,a:Vector3,b:Vector3,c:Vector3):
	var normal := (c-a).cross(b-a)
	if normal.length_squared()<1e-12:
		return
	if normal.y<-.00001:
		var tmp := b
		b = c
		c = tmp
		normal = -normal
	for p in [a,b,c]:
		st.set_normal(normal.normalized())
		st.set_uv(Vector2(p.x,p.z) if absf(normal.y)>.00001 else Vector2(p.x+p.z,p.y))
		st.add_vertex(p)

static func boundary(p:Vector2,zone:PackedVector2Array) -> bool:
	for i in zone.size():
		if Geometry2D.get_closest_point_to_segment(p,zone[i-1],zone[i]).distance_to(p)<.001:
			return true
	return false

static func build(root:Node3D,poly:PackedVector2Array,r:Dictionary,height:float) -> int:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var parts := zones(poly,r)
	var area := 0.
	for zone in parts:
		var outer:PackedVector2Array = zone
		if parts.size()==1 and r.get("overhang",0)>0:
			var expanded := Geometry2D.offset_polygon(zone,r.overhang,Geometry2D.JOIN_MITER)
			if expanded.size()==1: outer = expanded[0]
		for patch in patches(outer,r):
			var points:PackedVector2Array = patch.poly
			var verts := PackedVector3Array()
			for p in points:
				verts.append(Vector3(p.x,height+level(patch,p),p.y))
			var indices := Geometry2D.triangulate_polygon(points)
			for i in range(0,indices.size(),3):
				var a := verts[indices[i]]
				var b := verts[indices[i+1]]
				var c := verts[indices[i+2]]
				area += (b-a).cross(c-a).length()*.5
				triangle(st,a,b,c)
			for i in verts.size():
				var a := verts[i-1]
				var b := verts[i]
				if not boundary((points[i-1]+points[i])*.5,outer) and r.type!="saw":
					continue
				var u := Vector3(a.x,height,a.z)
				var v := Vector3(b.x,height,b.z)
				triangle(st,a,u,v)
				triangle(st,a,v,b)
	if area<.001:
		return 0
	var visual := MeshInstance3D.new()
	visual.name = "RoofSurface"
	visual.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color("667783")
	mat.roughness = .76
	visual.material_override = mat
	visual.set_meta("roof_area",area)
	visual.set_meta("roof_zones",parts.size())
	visual.set_meta("roof_kind",r.type)
	root.add_child(visual)
	var collision := StaticBody3D.new()
	collision.name = "RoofCollision"
	var shape := CollisionShape3D.new()
	var hull := visual.mesh.create_trimesh_shape()
	hull.backface_collision = true
	shape.shape = hull
	collision.add_child(shape)
	root.add_child(collision)
	return hull.get_faces().size()/3

static func combined(f) -> bool:
	if not f.is_fused():
		return false
	var first = f.fused_sections[0]
	if attic(first) or not pitched(first.roof) or not first.roof.get("group",true):
		return false
	var union:PackedVector2Array = first.normalized_polygon()
	for wing in f.fused_sections.slice(1):
		if wing.roof!=first.roof or absf(wing.ground_elevation+wing.height()-first.ground_elevation-first.height())>.001:
			return false
		var merged := Geometry2D.merge_polygons(union,wing.normalized_polygon())
		if merged.size()!=1:
			return false
		union = merged[0]
	return Geometry2D.exclude_polygons(union,f.normalized_polygon()).is_empty()

static func space(r:Dictionary) -> String:
	return r.get("space","closed") if pitched(r) else "closed"

static func attic(f) -> bool:
	return space(f.roof)=="attic"

static func default_space(f) -> String:
	return "open" if f.interior_design.use in ["warehouse","workshop"] else "closed"

static func clearance_patches(f) -> Array:
	var r:Dictionary = f.roof
	var parts := zones(f.normalized_polygon(),r)
	var out := []
	for zone in parts:
		var outer:PackedVector2Array = zone
		if parts.size()==1 and r.get("overhang",0)>0:
			var expanded := Geometry2D.offset_polygon(zone,r.overhang,Geometry2D.JOIN_MITER)
			if expanded.size()==1: outer = expanded[0]
		out.append([zone,patches(outer,r)])
	return out

# The roof is affine on each patch. Its minimum above a rectangular tread
# occurs at a vertex of the clipped tread, including ridge intersections.
static func headroom(flight:Dictionary,steps:Array,parts:Array) -> float:
	var axis:Vector2 = (flight.b-flight.a).normalized()
	var width:float = flight.width
	var end:Vector2 = flight.b
	if flight.get("folded",false):
		width = (width-.08)*.5
		end = flight.a+Vector2(-axis.y,axis.x)*(width+.08)*.5
		axis = -axis
	var reach := 1.2
	steps.append({"basis":Basis(Vector3.UP,-axis.angle()),"size":Vector3(reach,0,width),
		"center":Vector3(end.x,0,end.y)+Vector3(axis.x,0,axis.y)*reach*.5})
	for zone in parts:
		if not Geometry2D.clip_polygons(flight.zone,zone[0]).is_empty(): continue
		var inner := Geometry2D.offset_polygon(zone[0],-.18,Geometry2D.JOIN_MITER)
		if inner.is_empty(): continue
		var minimum := INF
		for step in steps:
			var rect := PackedVector2Array()
			for corner in [Vector2(-1,-1),Vector2(1,-1),Vector2.ONE,Vector2(-1,1)]:
				var world:Vector3 = step.center+step.basis*Vector3(step.size.x*corner.x*.5,0,step.size.z*corner.y*.5)
				rect.append(Vector2(world.x,world.z))
			if not inner.any(func(room): return Geometry2D.clip_polygons(rect,room).is_empty()):
				return 0.
			var top:float = step.center.y+step.size.y*.5
			var hit := false
			for patch in zone[1]:
				for piece in Geometry2D.intersect_polygons(patch.poly,rect):
					hit = true
					for point in piece:
						minimum = minf(minimum,level(patch,point)-top)
			if not hit: return 0.
		return minimum
	return 0.
