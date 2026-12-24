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
	if not r.get("cuts",[]) is Array or r.get("cuts",[]).size()>12 or not r.get("styles",{}) is Dictionary: return false
	for cut in r.get("cuts",[]):
		if not cut is Array or cut.size()!=2: return false
		for value in cut:
			if not (value is int or value is float) or not is_finite(value): return false
		if absf(cut[0])>PI+.001 or cut[1]<.05 or cut[1]>.95: return false
	for key in r.get("styles",{}):
		var style = r.styles[key]
		if not style is Dictionary or style.size()!=1 or not style.get("type") in TYPES.slice(1): return false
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
	if not r.get("cuts",[]).is_empty():
		var parts := zones(f.normalized_polygon(),r)
		var area := 0.
		for zone in parts:
			var size := absf(PCGBuildingFootprint.signed_area(zone))
			if size<.05 or Geometry2D.offset_polygon(zone,-.05).is_empty(): return "分界过近，请移开或删除分界线"
			area += size
		if absf(area-absf(PCGBuildingFootprint.signed_area(f.normalized_polygon())))>.01: return "屋面裁切面积不符"
		for key in r.get("styles",{}):
			if not key is String or not key.is_valid_int() or int(key)>=parts.size() or int(key)<0: return "屋面分区已变化，请核对局部屋型"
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
	if r.get("split","auto")=="manual" and not r.get("cuts",[]).is_empty():
		return sliced(poly,r.cuts)
	if r.get("split","auto")=="whole":
		return [poly]
	var bounds := BOUNDS.polygon_bounds(poly)
	var axis := 0
	var position := bounds.position.x+bounds.size.x*float(r.get("cut",.5))
	if r.get("split","auto")=="auto":
		return automatic(poly,0)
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

# Resolve one reflex at a time in the dominant facade frame. Subsequent
# cuts apply only to that wing, preserving the span of an adjoining hangar.
static func automatic(poly:PackedVector2Array,depth:int) -> Array:
	if poly.size()<5 or poly.size()>48 or depth>=10: return [poly]
	var longest := Vector2.ZERO
	for i in poly.size():
		var edge := poly[i]-poly[i-1]
		if edge.length_squared()>longest.length_squared(): longest = edge
	var sign_dir := -1 if Geometry2D.is_polygon_clockwise(poly) else 1
	for i in poly.size():
		var a := poly[i]-poly[i-1]
		var b := poly[(i+1)%poly.size()]-poly[i]
		if a.cross(b)*sign_dir>=-.001: continue
		var dirs := [a,b]
		if absf(b.normalized().dot(longest))>absf(a.normalized().dot(longest)): dirs.reverse()
		for direction in dirs:
			var line := divider(poly,poly[i],poly[i]+direction)
			var pieces := sliced(poly,[line])
			if pieces.size()<2 or pieces.any(func(piece):return absf(PCGBuildingFootprint.signed_area(piece))<.15 or piece.size()>=poly.size()): continue
			var result := []
			for piece in pieces: result.append_array(automatic(piece,depth+1))
			return result
	return [poly]

# A divider stores its normal angle and its position within the projected
# footprint interval, so translating the footprint keeps the cut attached.
static func divider(poly:PackedVector2Array,a:Vector2,b:Vector2) -> Array:
	var axis := (b-a).normalized().orthogonal()
	if axis.x<-.0001 or (absf(axis.x)<.0001 and axis.y<0.): axis = -axis
	var span := projection(poly,axis)
	return [axis.angle(),clampf(inverse_lerp(span.x,span.y,a.dot(axis)),.05,.95)]

static func projection(poly:PackedVector2Array,axis:Vector2) -> Vector2:
	var span := Vector2(INF,-INF)
	for point in poly:
		var value := point.dot(axis)
		span = Vector2(minf(span.x,value),maxf(span.y,value))
	return span

static func sliced(poly:PackedVector2Array,lines:Array) -> Array:
	var pieces := [poly]
	for cut in lines:
		var n := Vector2.from_angle(cut[0])
		var side := n.orthogonal()
		var span := projection(poly,n)
		var length := projection(poly,side)
		var offset := lerpf(span.x,span.y,cut[1])
		var next := []
		var basis := Transform2D(n,side,Vector2.ZERO)
		for piece in pieces:
			var local:PackedVector2Array = basis.affine_inverse()*piece
			for i in local.size():
				if absf(local[i].x-offset)<.001: local[i].x = offset
			for bound in [span.x-1.,span.y+1.]:
				var rect := rectangle(Vector2(minf(offset,bound),length.x-1.),Vector2(maxf(offset,bound),length.y+1.))
				for part in Geometry2D.intersect_polygons(local,rect):
					if absf(PCGBuildingFootprint.signed_area(part))>.0001:
						var world:PackedVector2Array = basis*part
						if Geometry2D.is_polygon_clockwise(world): world.reverse()
						next.append(world)
		pieces = next
	return pieces

static func local_config(r:Dictionary,index:int) -> Dictionary:
	var style:Dictionary = r.get("styles",{}).get(str(index),{})
	if style.is_empty(): return r
	var active := r.duplicate()
	active.merge(style,true)
	return active

# Split the two sides of a seam at all overlapping endpoints. Only the
# higher side emits a fascia, stopping at the other plane, never at the slab.
static func wall_strip(st:SurfaceTool,a:Vector3,b:Vector3,lo:float,hi:float):
	var da := a.y-lo
	var db := b.y-hi
	if maxf(da,db)<.0001: return
	if minf(da,db)<0:
		var cross := a.lerp(b,da/(da-db))
		if da<0:
			a = cross
			lo = cross.y
		else:
			b = cross
			hi = cross.y
	var u := Vector3(a.x,lo,a.z)
	var v := Vector3(b.x,hi,b.z)
	triangle(st,a,u,v)
	triangle(st,a,v,b)

static func skirts(st:SurfaceTool,edges:Array,height:float):
	for edge in edges:
		var a:Vector3 = edge[0]
		var b:Vector3 = edge[1]
		var start := Vector2(a.x,a.z)
		var axis := Vector2(b.x,b.z)-start
		var length := axis.length()
		if length<.0001: continue
		axis /= length
		var covered := []
		for other in edges:
			if other[2]==edge[2]: continue
			var u := Vector2(other[0].x,other[0].z)-start
			var v := Vector2(other[1].x,other[1].z)-start
			if absf(u.cross(axis))>.001 or absf(v.cross(axis))>.001: continue
			var t := u.dot(axis)
			var s := v.dot(axis)
			var left := maxf(0.,minf(t,s))
			var right := minf(length,maxf(t,s))
			if right-left<.0001: continue
			covered.append(Vector2(left,right))
			wall_strip(st,a.lerp(b,left/length),a.lerp(b,right/length),
				lerpf(other[0].y,other[1].y,(left-t)/(s-t)),lerpf(other[0].y,other[1].y,(right-t)/(s-t)))
		covered.sort_custom(func(x,y):return x.x<y.x)
		var cursor := 0.
		covered.append(Vector2(length,length))
		for span in covered:
			if span.x>cursor+.0001: wall_strip(st,a.lerp(b,cursor/length),a.lerp(b,span.x/length),height,height)
			cursor = maxf(cursor,span.y)

static func soffit(st:SurfaceTool,outer:PackedVector2Array,zone:PackedVector2Array,height:float):
	var bounds := BOUNDS.polygon_bounds(outer).grow(.1)
	var mid := BOUNDS.polygon_bounds(zone).get_center().x
	for band in [rectangle(bounds.position,Vector2(mid,bounds.end.y)),rectangle(Vector2(mid,bounds.position.y),bounds.end)]:
		for piece in Geometry2D.intersect_polygons(outer,band):
			for strip in Geometry2D.clip_polygons(piece,zone):
				var ids := Geometry2D.triangulate_polygon(strip)
				for i in range(0,ids.size(),3):
					var a:Vector2 = strip[ids[i]]
					var b:Vector2 = strip[ids[i+1]]
					var c:Vector2 = strip[ids[i+2]]
					triangle(st,Vector3(a.x,height,a.y),Vector3(b.x,height,b.y),Vector3(c.x,height,c.y))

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
	var areas := {}
	var edges := []
	for z in parts.size():
		var zone:PackedVector2Array = parts[z]
		var active := local_config(r,z)
		var outer:PackedVector2Array = zone
		if parts.size()==1 and r.get("overhang",0)>0:
			var expanded := Geometry2D.offset_polygon(zone,r.overhang,Geometry2D.JOIN_MITER)
			if expanded.size()==1: outer = expanded[0]
		if outer!=zone: soffit(st,outer,zone,height)
		for patch in patches(outer,active):
			var points:PackedVector2Array = patch.poly
			var verts := PackedVector3Array()
			for p in points:
				verts.append(Vector3(p.x,height+level(patch,p),p.y))
			var indices := Geometry2D.triangulate_polygon(points)
			for i in range(0,indices.size(),3):
				var a := verts[indices[i]]
				var b := verts[indices[i+1]]
				var c := verts[indices[i+2]]
				var size := (b-a).cross(c-a).length()*.5
				area += size
				areas[active.type] = areas.get(active.type,0.)+size
				triangle(st,a,b,c)
			for i in verts.size():
				var a := verts[i-1]
				var b := verts[i]
				if boundary((points[i-1]+points[i])*.5,outer):
					if parts.size()>1: edges.append([a,b,z])
					else: wall_strip(st,a,b,height,height)
				elif active.type=="saw":
					wall_strip(st,a,b,height,height)
	skirts(st,edges,height)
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
	visual.set_meta("roof_areas",areas)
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
	for z in parts.size():
		var zone:PackedVector2Array = parts[z]
		var outer:PackedVector2Array = zone
		if parts.size()==1 and r.get("overhang",0)>0:
			var expanded := Geometry2D.offset_polygon(zone,r.overhang,Geometry2D.JOIN_MITER)
			if expanded.size()==1: outer = expanded[0]
		out.append([zone,patches(outer,local_config(r,z))])
	return out

# A landing followed by a full-width standing area, in the top slab frame.
static func exit_area(flight:Dictionary) -> Dictionary:
	var axis:Vector2 = (flight.b-flight.a).normalized()
	var width:float = flight.width
	var end:Vector2 = flight.b
	if flight.get("folded",false):
		width = (width-.08)*.5
		end = flight.a+Vector2(-axis.y,axis.x)*(width+.08)*.5
		axis = -axis
	var reach := 2.4
	return {"basis":Basis(Vector3.UP,-axis.angle()),"size":Vector3(reach,0,width),
		"center":Vector3(end.x,0,end.y)+Vector3(axis.x,0,axis.y)*reach*.5}

# Roof height is affine on each patch, so check every clipped corner.
static func headroom(flight:Dictionary,steps:Array,parts:Array) -> float:
	var path := steps+[exit_area(flight)]
	for zone in parts:
		if not Geometry2D.clip_polygons(flight.zone,zone[0]).is_empty(): continue
		var inner := Geometry2D.offset_polygon(zone[0],-.18,Geometry2D.JOIN_MITER)
		if inner.is_empty(): continue
		var minimum := INF
		for step in path:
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
