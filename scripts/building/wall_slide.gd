extends RefCounted

# All intersections are evaluated against the mouse-down snapshot. Never
# repeatedly round the already edited wall or its door offsets.
const Routes = preload("res://scripts/building/interior_routes.gd")
const JOIN := .064

static func _touches(p:Vector2,a:Vector2,b:Vector2,tolerance:=JOIN) -> bool:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p,a,b))<=tolerance

static func _offset(a:Vector2,b:Vector2,delta:Vector2) -> Vector2:
	var normal := (b-a).normalized().orthogonal()
	return normal*snappedf(delta.dot(normal),.1)

static func _replace(f:PCGBuildingFootprint,items:Array,i:int,a:Vector2,b:Vector2,translation:=Vector2.ZERO) -> String:
	var item = items[i]
	var original := Routes.line(f,item.line if item is Dictionary else item,Routes.PARTITION)
	var axis:Vector2 = (original.b-original.a).normalized()
	if (b-a).dot(axis)<.4999: return "相邻墙不能翻转或短于 0.5 m"
	var coords := Routes.encode(f,a,b)
	if item is Dictionary:
		var shift := roundi((original.a+translation-a).dot(axis)*1000.)
		for door in item.doors: door.at += shift
		item.line = coords
	else:
		items[i] = coords
	return ""

static func interior(f:PCGBuildingFootprint,level:int,index:int,delta:Vector2,walls:Array) -> Dictionary:
	var spec := f.interior_design.duplicate(true)
	var items:Array = Routes.effective(spec,level).walls.duplicate(true)
	if index<0 or index>=items.size(): return {"error":"请重新选墙"}
	var wall:Dictionary = walls[index]
	var offset := _offset(wall.a,wall.b,delta)
	if offset.is_zero_approx(): return {"error":"","spec":spec,"walls":walls}
	var points := {}
	var shifted := []
	for i in items.size():
		var item = items[i]
		var guide := Routes.line(f,item.line if item is Dictionary else item,Routes.PARTITION)
		points[i] = [guide.a,guide.b]
		if _touches(walls[i].a,wall.a,wall.b,.003) and _touches(walls[i].b,wall.a,wall.b,.003) and absf(walls[i].axis.dot(wall.axis))>.99999:
			shifted.append(i)
			points[i] = [guide.a+offset,guide.b+offset]
	for i in shifted:
		var source:Dictionary = walls[i]
		var base:Vector2 = source.a+offset
		for j in walls.size():
			if j in shifted: continue
			var link:Dictionary = walls[j]
			var cross = Geometry2D.line_intersects_line(base,source.axis,link.a,link.axis)
			if cross==null: continue
			for side in 2:
				var end:Vector2 = link.a if side==0 else link.b
				if _touches(end,source.a,source.b):
					points[j][side] = cross
				var tip:Vector2 = source.a if side==0 else source.b
				if _touches(tip,link.a,link.b):
					points[i][side] = cross
					# Sliding the stem of a T beyond a rail extends that rail.
					if (cross-link.a).dot(link.axis)<0.: points[j][0] = cross
					if (cross-link.b).dot(link.axis)>0.: points[j][1] = cross
	for i in items.size():
		var error := _replace(f,items,i,points[i][0],points[i][1],offset if i in shifted else Vector2.ZERO)
		if error!="": return {"error":error}
	_assign(spec,level,items)
	var next := f.duplicate(true) as PCGBuildingFootprint
	next.attic_ports = f.attic_ports
	next.interior_design = spec
	var solved := Routes.solve(next)
	if solved.error!="": return {"error":solved.error}
	var lost := Routes.lost_stair(Routes.solve(f),solved)
	if lost!="": return {"error":lost}
	return {"error":"","spec":spec,"walls":solved.walls if level<0 else solved.levels[level].walls}

static func _assign(spec:Dictionary,level:int,items:Array):
	if level<0:
		spec.walls = items
	else:
		if not spec.has("levels"): spec.levels = {}
		if not spec.levels.has(str(level)): spec.levels[str(level)] = {}
		spec.levels[str(level)].walls = items

# Continue a partition whose tip was snapped to the moving facade. Its far
# end and door stay in world coordinates even when the first plan knot moves.
static func _extend(f:PCGBuildingFootprint,design:Dictionary,a:Vector2,b:Vector2,offset:Vector2) -> String:
	var scopes := [design]
	scopes.append_array(design.get("levels",{}).values())
	for scope in scopes:
		var items:Array = scope.get("walls",[])
		for i in items.size():
			var wall := Routes._wall(f,items[i])
			if wall.error!="": return wall.error
			var guides := Routes.line(f,items[i].line if items[i] is Dictionary else items[i],Routes.PARTITION)
			var pts := [guides.a,guides.b]
			for side in 2:
				if not (wall.left if side==0 else wall.right): continue
				var tip:Vector2 = wall.a if side==0 else wall.b
				if not _touches(tip,a,b,Routes.INSET+.005): continue
				var cross = Geometry2D.line_intersects_line(tip,wall.axis,a+offset,b-a)
				if cross!=null: pts[side] = cross
			var error := _replace(f,items,i,pts[0],pts[1])
			if error!="": return error
	return ""

static func exterior(f:PCGBuildingFootprint,index:int,delta:Vector2) -> Dictionary:
	var p := f.polygon
	var j := (index+1)%p.size()
	var k := (j+1)%p.size()
	var a := p[index]
	var b := p[j]
	var offset := _offset(a,b,delta)
	if offset.is_zero_approx(): return {"error":"","target":f}
	var previous := a-p[index-1]
	var following := p[k]-b
	var first = Geometry2D.line_intersects_line(a+offset,b-a,a,previous)
	var last = Geometry2D.line_intersects_line(b+offset,b-a,b,following)
	var next := f.duplicate(true) as PCGBuildingFootprint
	next.attic_ports = f.attic_ports
	next.polygon[index] = first if first!=null else a+offset
	next.polygon[j] = last if last!=null else b+offset
	if (next.polygon[index]-p[index-1]).dot(previous)<=0 or (p[k]-next.polygon[j]).dot(following)<=0 \
			or (next.polygon[j]-next.polygon[index]).dot(b-a)<=0:
		return {"error":"不能越过相邻墙"}
	var design := f.interior_design.duplicate(true)
	var error := _extend(f,design,a,b,offset)
	if error!="": return {"error":error}
	Routes.reframe(next,Routes.frame(f),design)
	var errors := next.validation_errors()
	if not errors.is_empty(): return {"error":errors[0]}
	var solved := Routes.solve(next)
	if solved.error!="": return {"error":solved.error}
	var lost := Routes.lost_stair(Routes.solve(f),solved)
	if lost!="": return {"error":lost}
	return {"error":"","target":next}

static func lines(items:Array) -> Array:
	return items.map(func(item): return item.line if item is Dictionary else item)

# Match the four original strokes, ignoring door edits. Replay any edge
# displacements against each floor's own neighbours before copying entrances.
static func replicate(f:PCGBuildingFootprint,level:int,index:int,original:Array) -> Dictionary:
	var room:Array = Routes.effective(f.interior_design,level).walls.slice(index,index+4)
	if room.size()!=4: return {"error":"请重新选择房间"}
	var design := f.interior_design.duplicate(true)
	var targets := [-1]
	for key in design.get("levels",{}):
		if int(key)!=level and design.levels[key].has("walls"): targets.append(int(key))
	for target in targets:
		var label := "标准层" if target<0 else "%dF" % (target+1)
		var walls:Array = Routes.effective(design,target).walls.duplicate(true)
		var match_at := -1
		for i in range(walls.size()-3):
			var coords := lines(walls.slice(i,i+4))
			if coords==lines(room) or coords==original:
				match_at = i
				break
		if match_at<0:
			if walls.size()>28: return {"error":label+" 超出隔墙上限"}
			walls.append_array(room.duplicate(true))
		else:
			var base := walls.slice(match_at,match_at+4)
			var doors := 0
			for item in base:
				if item is Dictionary: doors += item.doors.size()
			if doors>1: return {"error":label+" 有多门房间，请先单独处理"}
			if lines(base)!=lines(room):
				var temp := f.duplicate(true) as PCGBuildingFootprint
				temp.attic_ports = f.attic_ports
				# Work on the original layout for each floor. Intermediate
				# edits to other levels must not leak into this replay.
				for i in 4:
					var previous := Routes.line(f,lines(base)[i],Routes.PARTITION)
					var end := Routes.line(f,lines(room)[i],Routes.PARTITION)
					var delta:Vector2 = end.a-previous.a
					if _offset(previous.a,previous.b,delta).is_zero_approx(): continue
					var solved := Routes.solve(temp)
					var plan:Dictionary = solved if target<0 else solved.levels[target]
					var result := interior(temp,target,match_at+i,delta,plan.walls)
					if result.error!="": return {"error":label+" · "+result.error}
					temp.interior_design = result.spec
				walls = Routes.effective(temp.interior_design,target).walls.duplicate(true)
			for i in 4: walls[match_at+i] = room[i].duplicate(true)
		_assign(design,target,walls)
	return {"error":"","spec":design}
