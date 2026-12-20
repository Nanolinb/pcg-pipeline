@tool
extends RefCounted

# polygon holds only authored knots. Two relative offsets per knot, incoming
# then outgoing. An empty array is the legacy all-linear representation.
const TOLERANCE := .025
const MIN_EDGE := .05

static func active(f,i: int) -> bool:
	return f.handles.size()==2*f.polygon.size() and (f.handles[i*2]!=Vector2.ZERO or f.handles[i*2+1]!=Vector2.ZERO)

static func is_corner(f,point: Vector2) -> bool:
	if f.handles.is_empty():
		return true
	var i: int = f.polygon.find(point)
	if i<0:
		return false
	var incoming: Vector2 = f.handles[2*i]
	var outgoing: Vector2 = f.handles[2*i+1]
	return incoming.normalized().dot(outgoing.normalized())>-.9999

static func _ensure(f):
	if f.handles.is_empty():
		f.handles.resize(f.polygon.size()*2)

static func toggle(f,i: int):
	_ensure(f)
	if active(f,i):
		f.handles[i*2] = Vector2.ZERO
		f.handles[i*2+1] = Vector2.ZERO
	else:
		var p: PackedVector2Array = f.polygon
		f.handles[i*2] = (p[i-1]-p[i])/3.
		f.handles[i*2+1] = (p[(i+1)%p.size()]-p[i])/3.

static func remove(f,i: int):
	if not f.handles.is_empty():
		f.handles.remove_at(2*i+1)
		f.handles.remove_at(2*i)
	f.polygon.remove_at(i)

static func transformed(f,tf: Transform2D):
	f.polygon = tf*f.polygon
	for i in f.handles.size():
		f.handles[i] = tf.basis_xform(f.handles[i])

# Bound the deviation of each chord by the cubic's control hull. Avoid
# generating a dense strip of sub-5cm fragments near a short handle.
static func _flatten(a: Vector2,b: Vector2,c: Vector2,d: Vector2,points: PackedVector2Array,depth := 0):
	if depth>=7 or (b.distance_to(Geometry2D.get_closest_point_to_segment(b,a,d))<=TOLERANCE and
			c.distance_to(Geometry2D.get_closest_point_to_segment(c,a,d))<=TOLERANCE):
		points.append(a)
		return
	var ab := (a+b)*.5
	var bc := (b+c)*.5
	var cd := (c+d)*.5
	var left := (ab+bc)*.5
	var right := (bc+cd)*.5
	var mid := (left+right)*.5
	if minf(a.distance_to(mid),mid.distance_to(d))<MIN_EDGE and a.distance_to(d)<MIN_EDGE*2.:
		points.append(a)
		return
	_flatten(a,ab,left,mid,points,depth+1)
	_flatten(mid,right,cd,d,points,depth+1)

static func sample(f,edges := []) -> PackedVector2Array:
	var p: PackedVector2Array = f.polygon
	var points := PackedVector2Array()
	var has_controls: bool = f.handles.size()==2*p.size()
	for i in p.size():
		var j := (i+1)%p.size()
		if has_controls and (f.handles[2*i+1]!=Vector2.ZERO or f.handles[2*j]!=Vector2.ZERO):
			_flatten(p[i],p[i]+f.handles[2*i+1],p[j]+f.handles[2*j],p[j],points)
		else:
			points.append(p[i])
		while edges.size()<points.size():
			edges.append(i)
	return points

# Ignore redundant linear knots when deriving walls. Inserting an untouched
# point must not change facade bays, bridge edge indices or interior axes.
static func outline(f) -> PackedVector2Array:
	if f.handles.is_empty():
		return f.polygon
	var points := sample(f)
	for i in range(points.size()-1,0,-1):
		if points.size()<=3:
			break
		var q := Geometry2D.get_closest_point_to_segment(points[i],points[i-1],points[(i+1)%points.size()])
		if q.distance_to(points[i])<.00001:
			points.remove_at(i)
	return points

# Locate the closest parameter on the original cubic, not the render chord.
# Narrow a coarse bracket before doing an exact de Casteljau subdivision.
static func _closest(a: Vector2,b: Vector2,c: Vector2,d: Vector2,q: Vector2) -> float:
	var best := INF
	var t := 0.
	for i in 65:
		var dist := q.distance_squared_to(a.bezier_interpolate(b,c,d,i/64.))
		if dist<best:
			t = i/64.
			best = dist
	var lo := maxf(0,t-1./64)
	var hi := minf(1,t+1./64)
	for k in 25:
		var x := lerpf(lo,hi,1./3)
		var y := lerpf(lo,hi,2./3)
		if q.distance_squared_to(a.bezier_interpolate(b,c,d,x))<q.distance_squared_to(a.bezier_interpolate(b,c,d,y)):
			hi = y
		else:
			lo = x
	return (lo+hi)*.5

static func insert(f,i: int,q: Vector2) -> int:
	var j: int = (i+1)%f.polygon.size()
	var a: Vector2 = f.polygon[i]
	var d: Vector2 = f.polygon[j]
	var position := Geometry2D.get_closest_point_to_segment(q,a,d)
	var incoming := Vector2.ZERO
	var outgoing := Vector2.ZERO
	if not f.handles.is_empty() and (f.handles[2*i+1]!=Vector2.ZERO or f.handles[2*j]!=Vector2.ZERO):
		var b: Vector2 = a+f.handles[2*i+1]
		var c: Vector2 = d+f.handles[2*j]
		var t := _closest(a,b,c,d,q)
		var ab := a.lerp(b,t)
		var bc := b.lerp(c,t)
		var cd := c.lerp(d,t)
		var l := ab.lerp(bc,t)
		var r := bc.lerp(cd,t)
		position = l.lerp(r,t)
		if minf(a.distance_to(position),position.distance_to(d))<MIN_EDGE:
			return -1
		f.handles[2*i+1] = ab-a
		f.handles[2*j] = cd-d
		incoming = l-position
		outgoing = r-position
	elif minf(a.distance_to(position),position.distance_to(d))<MIN_EDGE:
		return -1
	_ensure(f)
	f.polygon.insert(i+1,position)
	f.handles.insert(2*i+2,incoming)
	f.handles.insert(2*i+3,outgoing)
	return i+1
