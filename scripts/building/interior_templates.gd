extends RefCounted

const Routes = preload("res://scripts/building/interior_routes.gd")
const RoomCheck = preload("res://scripts/building/interior_room_check.gd")
const Access = preload("res://scripts/building/room_access.gd")
const LIBRARY = "user://interior-templates"
const FORMAT = "pcg-interior/1"

# The entire authored rectangle is protected. Only translated copies may be
# trimmed. Explicit flights belong to the central module, never to its copies.
static func make(title: String,w: int,h: int,spec: Dictionary) -> Dictionary:
	return {"format":FORMAT,"name":title,"width_mm":w,"depth_mm":h,"layout":spec}

static func presets() -> Array:
	var items := []
	for row in [["宿舍 · 双间","housing",[560,3800,7040]],["办公区 · 三间","office",[560,2720,4880,7040]],["车间 · 大开间","workshop",[560,7040]]]:
		var walls := [[560,7840,7040,7840]]
		var doors := []
		var cuts: Array = row[2]
		for i in cuts.size():
			walls.append([cuts[i],4600,cuts[i],7840])
			if i>0:
				doors.append({"at":(cuts[i]+cuts[i-1])/2-560,"kind":"open" if i==1 else "leaf"})
		walls.append({"line":[560,4600,7040,4600],"doors":doors})
		items.append(make(row[0],7600,8400,{"use":row[1],"walls":walls,
			"stairs":[800,1120,6800,1120],"halls":[[210,3270,7390,3270]]}))
	items.append(make("标准单间 · 自动梯",4400,5500,{"use":"housing","stairs":[],"halls":[[210,900,4190,900]],
		"walls":[[560,1700,560,4940],[560,4940,3840,4940],[3840,4940,3840,1700],
		{"line":[560,1700,3840,1700],"doors":[{"at":1640,"kind":"leaf"}]}]}))
	return items

static func _rect(size: Vector2) -> PackedVector2Array:
	return PackedVector2Array([Vector2.ZERO,Vector2(size.x,0),size,Vector2(0,size.y)])

static func size_of(data: Dictionary) -> Vector2:
	return Vector2(data.width_mm,data.depth_mm)*.001

static func module(data: Dictionary) -> PCGBuildingFootprint:
	var f := PCGBuildingFootprint.new()
	f.id = &"模板原型"
	f.polygon = _rect(size_of(data))
	f.floors = 1
	f.floor_height = 2.
	f.interior_design = data.layout.duplicate(true)
	return f

static func validate(data: Variant) -> String:
	if not data is Dictionary or data.size()!=5 or data.get("format")!=FORMAT or not data.get("name") is String:
		return "请选择 PCG 室内模板 JSON 文件"
	if data.name.strip_edges().is_empty() or data.name.length()>48 or not data.name.is_valid_filename():
		return "名称限 1–48 字，不能包含路径或特殊文件名字符"
	for key in ["width_mm","depth_mm"]:
		var n: Variant = data.get(key)
		if not (n is int or n is float) or not is_finite(n) or n<1500 or n>100000 or floor(n)!=n:
			return "模板宽和深须在 1.5–100 m 之间"
		data[key] = int(n)
	if not data.get("layout") is Dictionary or data.layout.has("levels"):
		return "模板只包含一个标准层"
	var prototype := module(data)
	var solution := Routes.solve(prototype)
	if solution.error=="":
		# The solver normalizes JSON numbers to integer millimetres.
		data.layout = prototype.interior_design
	return solution.error

static func save(data: Dictionary,path: String) -> String:
	var error := validate(data)
	if error!="":
		return error
	return PCGAtomicStore.new().save(path,JSON.stringify(data,"\t",true,true)).error

static func read(path: String) -> Dictionary:
	var file := FileAccess.open(path,FileAccess.READ)
	if not file or file.get_length()>262144:
		return {"error":"无法读取，模板文件限 256 KB"}
	var parser := JSON.new()
	if parser.parse(file.get_as_text())!=OK:
		return {"error":"无法解析 JSON"}
	var error := validate(parser.data)
	return {"error":error,"data":parser.data if error=="" else {}}

# Capture in the building's own axes. Use the actual clipped wall tips,
# including their original door centres, instead of exterior pointer positions.
static func capture(f: PCGBuildingFootprint,level: int) -> Dictionary:
	var inv := Routes.frame(f).affine_inverse()
	var bounds := FootprintGeometryOps.polygon_bounds(inv*f.normalized_polygon())
	var spec := Routes.effective(f.interior_design,level).duplicate(true)
	var solved := Routes.solve(f)
	if solved.error!="":
		return solved
	var plan: Dictionary = solved if level<0 else solved.levels[level]
	var local := Transform2D(0.,-bounds.position)*inv
	spec.walls = []
	for wall in plan.walls:
		spec.walls.append(_piece(wall,wall.a,wall.b,local))
	spec.halls = []
	for hall in plan.halls:
		spec.halls.append(_mm(local*hall.a,local*hall.b))
	if not spec.stairs.is_empty() and not plan.stair.is_empty():
		spec.stairs = _mm(local*plan.stair.a,local*plan.stair.b)
	else:
		spec.stairs = []
	var data := make("楼层副本",ceili(bounds.size.x*1000),ceili(bounds.size.y*1000),spec)
	return {"data":data,"error":validate(data)}

static func _mm(a: Vector2,b: Vector2) -> Array:
	return [roundi(a.x*1000),roundi(a.y*1000),roundi(b.x*1000),roundi(b.y*1000)]

static func _piece(wall: Dictionary,a: Vector2,b: Vector2,local: Transform2D) -> Variant:
	var coords := _mm(local*a,local*b)
	var doors := []
	for d in wall.doors:
		var mid: Vector2 = (d.a+d.b)*.5 + (wall.get("offset",Vector2.ZERO))
		var at := roundi((mid-a).dot(wall.axis)*1000)
		if at>=620 and at<=roundi(a.distance_to(b)*1000)-620:
			doors.append({"at":at,"kind":d.kind})
	return coords if doors.is_empty() else {"line":coords,"doors":doors}

# Search in footprint coordinates, so the same plan also fits a rotated map.
static func _placements(poly: PackedVector2Array,size: Vector2,turn: int,pin: Variant) -> Array:
	var bounds := FootprintGeometryOps.polygon_bounds(poly)
	var angle := turn*PI*.5
	var box := _rect(size)
	var rotation := Transform2D(angle,Vector2.ZERO)
	var extent := FootprintGeometryOps.polygon_bounds(rotation*box).size
	if extent.x>bounds.size.x+.001 or extent.y>bounds.size.y+.001:
		return []
	var candidates := [bounds.get_center()]
	if pin!=null:
		candidates = [pin]
	else:
		var space := bounds.size-extent
		for p in poly:
			for sign_pair in [Vector2.ONE,-Vector2.ONE,Vector2(-1,1),Vector2(1,-1)]:
				candidates.append(p+extent*.5*sign_pair)
		for i in 13:
			for j in 13:
				candidates.append(bounds.position+extent*.5+space*Vector2(i,j)/12.)
		candidates.sort_custom(func(a,b): return a.distance_squared_to(bounds.get_center())<b.distance_squared_to(bounds.get_center()))
	var origins := {}
	for p in candidates:
		var origin:Vector2 = (p-rotation*size*.5).snapped(Vector2.ONE*.001)
		origins[origin] = true
	return origins.keys()

static func fit(data: Dictionary,f: PCGBuildingFootprint,level := -1,repeat := true,turn := -1,pin: Variant = null,omit_blind := true) -> Dictionary:
	var error := validate(data)
	if error!="":
		return {"error":error}
	if level < -1 or level>=f.floors or turn < -1 or turn>3:
		return {"error":"楼层或朝向无效"}
	var frame := Routes.frame(f)
	var poly := frame.affine_inverse()*f.normalized_polygon()
	var source := module(data)
	var size := size_of(data)
	var core := Routes.solve(source)
	var preview := f.duplicate(true) as PCGBuildingFootprint
	preview.attic_ports = f.attic_ports
	var reason := ""
	for angle in [0,1] if turn<0 else [turn]:
		for origin in _placements(poly,size,angle,pin):
			var tf := Transform2D(angle*PI*.5,origin)
			var box := tf*_rect(size)
			if not Geometry2D.clip_polygons(box,poly).is_empty():
				continue
			var result := _fit_at(f,preview,level,tf,core,source.interior_design.use)
			if result.error!="":
				if reason=="": reason = result.error
				continue
			var layout:Dictionary = result.layout
			var stats := {"copies":0,"cut":0,"omitted":0,"limit":false,"skipped":0,"kept":result.kept}
			var solved:Dictionary = result.solved
			var groups := []
			if repeat:
				var width:float = Routes.AISLE[preview.interior_design.use]
				_tile(tf.affine_inverse()*poly,size,tf,core,layout,width,stats,preview,solved,groups)
				_join_halls(preview,layout.halls,width,solved)
				solved = Routes.solve(preview)
			var audit := Access.report(preview,solved,level)
			stats.removed = 0
			if repeat and omit_blind and audit.missing>0:
				var cleaned := _omit_blind(preview,solved,layout,level,groups,audit,stats)
				solved = cleaned.solved
				audit = cleaned.audit
				stats.removed = cleaned.removed
			var room_check := RoomCheck.inspect_solution(preview,solved) if level<0 else RoomCheck.inspect_plan(preview,solved.levels[level])
			return {"error":"","room_check":room_check,"access":audit,"spec":preview.interior_design,"core":frame*box,"turn":angle,"stats":stats,
				"display":solved if audit.level<0 else solved.levels[audit.level],
				"plan":solved if level<0 else solved.levels[level],"warning":solved.warning}
	if reason!="":
		return {"error":reason+"，请移动核心或调整模板"}
	return {"error":"此处放不下完整核心 %.2f × %.2f m，请换位置、旋转或选小模板" % [size.x,size.y]}

# A clipped cell may have lost its only door. Try omitting a solid divider
# from the copies only. Never cut into a core wall, a door or a protected stair.
static func _omit_blind(f:PCGBuildingFootprint,solved:Dictionary,layout:Dictionary,level:int,groups:Array,audit:Dictionary,stats:Dictionary) -> Dictionary:
	var removed := 0
	groups.reverse()
	for group in groups:
		if audit.missing==0: break
		var solids := []
		for i in range(group.end-1,group.start-1,-1):
			if layout.walls[i] is Array: solids.append(i)
		if solids.is_empty(): continue
		# First drop a whole remnant if it has no openings. Otherwise test
		# individual solid dividers, retaining the usable adjacent rooms.
		var trials := []
		if solids.size()==group.end-group.start and solids.size()>1:
			trials.append(Vector2i(group.start,group.end))
		for i in solids: trials.append(Vector2i(i,i+1))
		var omitted := 0
		for span in trials:
			if audit.missing==0: break
			var saved:Array = layout.walls.slice(span.x,span.y)
			for j in saved.size(): layout.walls.remove_at(span.x)
			var trial := Routes.solve(f)
			if _retains_stairs(solved,trial):
				var check := Access.report(f,trial,level)
				if check.missing<audit.missing and check.ok>=audit.ok and check.issues<audit.issues \
						and check.blocked<=audit.blocked and check.away<=audit.away:
					omitted += saved.size()
					solved = trial
					audit = check
					if saved.size()>1: break
					continue
			for j in saved.size(): layout.walls.insert(span.x+j,saved[j])
		if omitted==group.end-group.start and not group.has_halls: stats.copies -= 1
		removed += omitted
	return {"solved":solved,"audit":audit,"removed":removed}

# A candidate has to fit the entire vertical stack, including the incoming
# opening on the level *above* the one being replaced.
static func _fit_at(f: PCGBuildingFootprint,preview: PCGBuildingFootprint,level: int,tf: Transform2D,core: Dictionary,use: String) -> Dictionary:
	var design := f.interior_design.duplicate(true)
	var layout := {"walls":[],"stairs":[],"halls":[]}
	if level<0:
		design.use = use
		design.merge(layout,true)
	else:
		if not design.has("levels"):
			design.levels = {}
		design.levels[str(level)] = layout
	var stairs:Array = Routes.effective(f.interior_design,level).stairs
	var up := level!=f.floors-1 or Routes.Roof.attic(f)
	var kept := up and not stairs.is_empty()
	if kept:
		layout.stairs.append_array(stairs)
	elif up and not core.stair.is_empty():
		layout.stairs.append_array(_mm(tf*core.stair.a,tf*core.stair.b))
	for hall in core.halls:
		layout.halls.append(_mm(tf*hall.a,tf*hall.b))
	for wall in core.walls:
		layout.walls.append(_piece(wall,wall.a,wall.b,tf))
	preview.interior_design = design
	var solved := Routes.solve(preview)
	if solved.error!="" or solved.warning!="":
		return {"error":solved.error+solved.warning}
	return {"error":"","layout":layout,"kept":kept,"solved":solved}

# Peripheral copies may not relocate even an automatic flight chosen for the core.
static func _retains_stairs(before: Dictionary,after: Dictionary) -> bool:
	if after.error!="" or after.warning!="": return false
	for i in before.levels.size():
		var a:Dictionary = before.levels[i].stair
		var b:Dictionary = after.levels[i].stair
		if not a.is_empty() and (b.is_empty() or a.a!=b.a or a.b!=b.b or a.width!=b.width):
			return false
	return true

# Connect aligned strips across a module seam only if the *whole* corridor
# still fits, including recesses and any floor-specific overrides.
static func _join_halls(f: PCGBuildingFootprint,halls: Array,width: float,baseline: Dictionary):
	var i := 0
	while i<halls.size():
		var joined := false
		for j in range(i+1,halls.size()):
			var a := Routes.line(f,halls[i],width)
			var b := Routes.line(f,halls[j],width)
			var axis: Vector2 = (a.b-a.a).normalized()
			if absf((b.a-a.a).cross(axis))>.0005 or absf((b.b-a.a).cross(axis))>.0005:
				continue
			var points := [a.a,a.b,b.a,b.b]
			points.sort_custom(func(x,y): return x.dot(axis)<y.dot(axis))
			if points[1].distance_to(points[2])>.501:
				continue
			var prior: Array = halls[i]
			var removed: Array = halls.pop_at(j)
			halls[i] = Routes.encode(f,points[0],points[3])
			if _retains_stairs(baseline,Routes.solve(f)):
				joined = true
				break
			halls[i] = prior
			halls.insert(j,removed)
		if not joined:
			i += 1

# Split a stroke into all its connected fragments, including concave notches.
# The final solver clips full wall thickness and rejects obstructed landings.
static func _tile(poly: PackedVector2Array,size: Vector2,tf: Transform2D,core: Dictionary,layout: Dictionary,width: float,stats: Dictionary,preview: PCGBuildingFootprint,baseline: Dictionary,groups:Array):
	var bounds := FootprintGeometryOps.polygon_bounds(poly)
	var rooms := FootprintGeometryOps.wall_rooms(poly,Routes.INSET)
	var aisles := Geometry2D.offset_polygon(poly,-Routes.INSET-Routes.ROUTE_CLEARANCE-width*.5-.002,Geometry2D.JOIN_MITER)
	var offsets := []
	for x in range(maxi(-32,floori(bounds.position.x/size.x)),mini(33,ceili(bounds.end.x/size.x))):
		for y in range(maxi(-32,floori(bounds.position.y/size.y)),mini(33,ceili(bounds.end.y/size.y))):
			if x or y:
				offsets.append(size*Vector2(x,y))
	offsets.sort_custom(func(a,b): return a.length_squared()<b.length_squared() or a.length_squared()==b.length_squared() and a<b)
	for delta in offsets:
		var overlap := bounds.intersection(Rect2(delta,size)).size
		if minf(overlap.x,overlap.y)<1.:
			continue
		var before_w := layout.walls.size() as int
		var before_h := layout.halls.size() as int
		var previous := stats.duplicate()
		var added := false
		for key in ["walls","halls"]:
			var wall: bool = key=="walls"
			for route in core[key]:
				var a: Vector2 = route.a+delta
				var b: Vector2 = route.b+delta
				var probe := PackedVector2Array([a,b])
				for region in rooms if wall else aisles:
					for segment in Geometry2D.intersect_polyline_with_polygon(probe,region):
						var p: Vector2 = segment[0]
						var q: Vector2 = segment[-1]
						if (q-p).dot(b-a)<0:
							var tmp := p
							p = q
							q = tmp
						if p.distance_to(q)<.502:
							continue
						if layout[key].size()>=(32 if wall else 12):
							# Stop at the previous module rather than leaving a half room.
							layout.walls.resize(before_w)
							layout.halls.resize(before_h)
							stats.merge(previous,true)
							stats.limit = true
							return
						if p.distance_to(a)>.002 or q.distance_to(b)>.002:
							stats.cut += 1
						if wall:
							var shifted: Dictionary = route.duplicate()
							shifted.offset = delta
							var part: Variant = _piece(shifted,p,q,tf)
							var kept: int = part.doors.size() if part is Dictionary else 0
							stats.omitted += route.doors.size()-kept
							layout.walls.append(part)
						else:
							layout.halls.append(_mm(tf*p,tf*q))
						added = true
		if added:
			if not _retains_stairs(baseline,Routes.solve(preview)):
				layout.walls.resize(before_w)
				layout.halls.resize(before_h)
				stats.merge(previous,true)
				stats.skipped += 1
				continue
			groups.append({"start":before_w,"end":layout.walls.size(),"has_halls":layout.halls.size()>before_h})
			stats.copies += 1
