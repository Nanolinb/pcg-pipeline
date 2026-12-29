extends RefCounted

# Meter-based analytical alignment shared by lot placement, traffic and dressing.
const INITIAL = {"kind":"line","length":68,"width":8,"bend":40,"islands":[]}
const LAYERS = {"bridge":false,"height":5,"lights":true,"trees":false,"stops":false,"bins":false,"yard":true}
const NAMES = {"line":"直路","arc":"弯路","ring":"环路","plan":"图纸"}
const STEPS = 96

static func station(road: Dictionary, t: float) -> Vector2:
	var length := float(road.length)
	match road.kind:
		"ring":
			return Vector2.from_angle(TAU*t-PI*.5)*length/TAU
		"arc":
			var theta := deg_to_rad(float(road.bend))
			var radius := length/theta
			var a := (t-.5)*theta
			return radius*Vector2(sin(a),cos(theta*.5)-cos(a))
	return Vector2(length*(t-.5),0)

static func axis(road: Dictionary, t: float) -> Vector2:
	match road.kind:
		"ring": return Vector2.from_angle(TAU*t)
		"arc": return Vector2.from_angle((t-.5)*deg_to_rad(float(road.bend)))
	return Vector2.RIGHT

static func point(road: Dictionary,t: float,offset: float) -> Vector2:
	return station(road,t) + axis(road,t).rotated(PI*.5)*offset

static func lot(road: Dictionary,index: int,b: Dictionary,width: float,depth: float) -> PackedVector2Array:
	if road.kind=="plan" and index<road.islands.size():
		var r: Array = road.islands[index]
		var p := Vector2(r[0],r[1])*.001
		var dx := Vector2(r[2],0)*.001
		var dz := Vector2(0,r[3])*.001
		# Long side first for the generator's deterministic entrance selection.
		var points := PackedVector2Array([p,p+dx,p+dx+dz,p+dz])
		if dz.y>dx.x:
			points.append(points[0])
			points.remove_at(0)
		return points
	var loop: bool = road.kind=="ring"
	var side := -1 if loop or index<4 else 1
	var t: float = ((index+.5)/8.0 if loop else (index%4+.5)/4.0)+float(b.offset)/road.length
	var tangent := axis(road,t)*side
	var normal := Vector2(-tangent.y,tangent.x)
	var front: Vector2 = station(road,t)+normal*(road.width*.5+2.0+b.setback)
	var left := front-tangent*width*.5
	var right := front+tangent*width*.5
	return PackedVector2Array([left,right,right+normal*depth,left+normal*depth])

static func closest(road: Dictionary,p: Vector2) -> Vector2:
	var result := Vector2.ZERO
	var best := INF
	for i in STEPS:
		var q := Geometry2D.get_closest_point_to_segment(p,station(road,float(i)/STEPS),station(road,float(i+1)/STEPS))
		if q.distance_squared_to(p)<best:
			best = q.distance_squared_to(p)
			result = q
	return result

static func deck(layers: Dictionary,t: float) -> float:
	return layers.height * minf(1.0,minf(t,1.0-t)/.36)

static func extent(road: Dictionary) -> Vector2:
	if road.kind=="plan":
		var sz := Vector2(20,20)
		for r in road.islands:
			sz = sz.max(Vector2(r[0],r[1]).abs()*.002).max(Vector2(r[0]+r[2],r[1]+r[3]).abs()*.002)
		return sz+Vector2(8,8)
	if road.kind=="ring":
		return Vector2.ONE*(road.length/PI+road.width+36)
	var extra := absf(station(road,.5).y)*2
	return Vector2(road.length+4,44+extra+maxf(0,road.width-8))

static func validate_geometry(polys: Dictionary, road: Dictionary) -> String:
	var taken := {}
	for id in polys:
		var poly: PackedVector2Array = polys[id]
		for prev in taken:
			if not Geometry2D.intersect_polygons(taken[prev],poly).is_empty():
				return "%s 和 %s 间距不足，请延长道路或缩小建筑" % [id,prev]
		taken[id] = Geometry2D.offset_polygon(poly,1.1,Geometry2D.JOIN_MITER)[0]
		if road.kind=="arc":
			for i in 4:
				var a := poly[i]
				for k in 3:
					var p := a.lerp(poly[(i+1)%4],k*.5)
					if closest(road,p).distance_to(p)<road.width*.5+1.1:
						return "%s 侵入道路净空，请减小转角" % id
	return ""
