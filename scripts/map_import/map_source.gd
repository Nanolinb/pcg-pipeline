extends RefCounted

# Keep the geographic origin in double precision. Vector2 is only for local metres.
const METRES := 111319.49079327358
const USES := ["housing","office","workshop","warehouse"]
const DEFAULTS := [[3,2.8],[4,3.2],[1,4.5],[1,4.8]]
var origin := []
var rows := []
var zones := []
var excluded := []
var road_bands := []
var manual_zones := []
var pending := []
var errors := PackedStringArray()
var source := ""
var local := false
var prefer_single_storey := true

static func pair(v) -> bool:
	return v is Array and v.size()>=2 and (v[0] is float or v[0] is int) and (v[1] is float or v[1] is int) and is_finite(v[0]) and is_finite(v[1])

static func valid_state(d: Dictionary) -> bool:
	if d.is_empty():
		return true
	if d.get("version")!=1 or not d.get("sources") is Dictionary or not d.get("pending") is Array:
		return false
	if not d.get("origin") is Array or (not d.origin.is_empty() and not pair(d.origin)):
		return false
	if not (d.get("policy",0) == 0 or d.policy == 1 or d.policy == 2):
		return false
	for name in ["reserved","growth","road_bands"]:
		if not d.get(name,[]) is Array: return false
		for ring in d.get(name,[]):
			if not ring is Array or ring.size()<3: return false
			for point in ring:
				if not pair(point): return false
	for key in d.sources:
		var record = d.sources[key]
		if not record is Dictionary or not record.get("geometry",[]) is Array or not record.get("detached",[]) is Array or not record.get("properties",{}) is Dictionary or not record.get("key") is String or not record.get("baseline") is Dictionary or not record.get("locks",[]) is Array:
			return false
	return true

func project(p: Array) -> Vector2:
	if local:
		return Vector2(p[0],p[1])
	return Vector2((float(p[0])-origin[0])*METRES*cos(deg_to_rad(origin[1])),(origin[1]-float(p[1]))*METRES)

func parse(data, prior := [], tag := "") -> String:
	rows.clear()
	zones.clear()
	excluded.clear()
	manual_zones.clear()
	road_bands.clear()
	errors.clear()
	pending.clear()
	source = tag
	if not data is Dictionary or data.get("type")!="FeatureCollection" or not data.get("features") is Array:
		return "需要 GeoJSON FeatureCollection"
	local = data.get("pcg_units")=="m"
	if data.has("crs") and not local and not ("4326" in str(data.crs) or "CRS84" in str(data.crs)):
		return "请先转换为 WGS84 经纬度"
	origin = [] if local else prior.duplicate()
	var seen := {}
	for i in data.features.size():
		var item = data.features[i]
		if not item is Dictionary or not item.get("geometry") is Dictionary:
			errors.append("第 %d 项缺少几何" % (i+1))
			continue
		var g: Dictionary = item.geometry
		var props: Dictionary = item.properties if item.get("properties") is Dictionary else {}
		if not g.get("type") in ["Polygon","MultiPolygon"]:
			continue
		if not g.get("coordinates") is Array:
			errors.append("第 %d 项坐标损坏" % (i+1))
			continue
		var parts: Array = [g.coordinates] if g.type=="Polygon" else g.coordinates
		for j in parts.size():
			var rings = parts[j]
			var key := str(item.get("id",props.get("id",JSON.stringify(rings,"",true,true).sha256_text().left(20))))
			if g.type=="MultiPolygon":
				key += "/%d" % j
			var anchor := origin.duplicate()
			var issue := _polygon(rings,key,props,seen)
			if issue!="":
				origin = anchor
				errors.append("%s · %s" % [key,issue])
				pending.append({"key":key,"geometry":rings,"properties":props,"reason":issue,"source":tag})
	if rows.is_empty() and pending.is_empty() and zones.is_empty():
		return "未找到建筑多边形"
	return ""

func _polygon(rings,key:String,props:Dictionary,seen:Dictionary) -> String:
	if not rings is Array or rings.is_empty():
		return "空轮廓"
	if seen.has(key):
		return "重复来源编号"
	var polys := []
	var prior := origin.duplicate()
	for ring in rings:
		if not ring is Array or ring.size()<4 or ring.size()>4097 or ring[0]!=ring[-1]:
			return "轮廓未闭合或节点数异常"
		var poly := PackedVector2Array()
		for p in ring:
			if not pair(p) or (not local and (absf(p[0])>180 or absf(p[1])>=90)):
				origin = prior
				return "坐标越界"
			if origin.is_empty() and not local:
				origin = [p[0],p[1]]
			var point := project(p)
			if not point.is_finite() or point.length()>50000:
				origin = prior
				return "超出本地街区范围"
			if poly.is_empty() or point.distance_to(poly[-1])>.001:
				poly.append(point)
		var f := PCGBuildingFootprint.new()
		f.id = &"validate"
		f.polygon = poly
		var issues := f.validation_errors()
		if not issues.is_empty():
			origin = prior
			return issues[0]
		polys.append(f.normalized_polygon())
	if props.has("pcg_zone"):
		if props.pcg_zone=="unknown":
			zones.append(polys[0])
			excluded.append_array(polys.slice(1))
		else:
			excluded.append(polys[0])
		return ""
	seen[key] = true
	rows.append({"key":key,"rings":rings,"props":props,"poly":polys[0],"holes":polys.slice(1),"selected":true})
	return ""

static func number(value) -> float:
	var s := str(value).strip_edges().to_lower().trim_suffix("m").trim_suffix("f").strip_edges()
	return s.to_float() if s.is_valid_float() else 0.0

func footprint(row:Dictionary, sample:int):
	var p: Dictionary = row.props
	var use := str(p.get("building",p.get("use","")))
	var kind := USES.find(use)
	if kind<0:
		kind = sample
	var f := PCGBuildingFootprint.new()
	f.id = StringName("map_"+row.key.sha256_text().left(16))
	f.polygon = row.poly
	f.interior_design.use = USES[kind]
	var n := number(p.get("building:levels",p.get("num_floors",p.get("levels",0))))
	var h := number(p.get("floor_height",0))
	var body := number(p.get("eave_height",0))
	var total := number(p.get("height",0))
	var form = p.get("roof:shape",p.get("roof_shape",""))
	var kind_roof = {"gabled":"gable","hipped":"hip","skillion":"shed","round":"arch","sawtooth":"saw"}.get(form,form)
	const Roof = preload("res://scripts/building/roof.gd")
	if kind_roof=="flat":
		f.roof = {"type":"flat"}
	elif kind_roof in Roof.TYPES:
		f.roof = {"type":kind_roof,"space":p.get("pcg_space",Roof.default_space(f)),"rise":number(p.get("roof:height",p.get("roof_height",3.)))}
	if body==0 and total>0:
		body = total-preload("res://scripts/building/roof.gd").rise(f.roof) if not f.roof.is_empty() else total-number(p.get("roof:height",p.get("roof_height",0)))
	if n==0:
		n = maxf(1,round(body/(h if h>0 else DEFAULTS[kind][1]))) if body>0 else DEFAULTS[kind][0]
	f.floors = int(n)
	f.floor_height = h if h>0 else (body/n if body>0 and n>0 else DEFAULTS[kind][1])
	if n!=floor(n) or body<0 or (total>0 and body<=0) or (body>0 and absf(f.height()-body)>.05):
		return null
	if not row.holes.is_empty() and not preload("res://scripts/map_import/courtyard.gd").divide_all(f,row.holes):
		return null
	return f

static func shell_fits(f) -> bool:
	return not FootprintGeometryOps.wall_rooms(f.normalized_polygon(),PCGBuildingInteriorGenerator.WALL_THICKNESS).is_empty()

func prepare(plan:PCGBuildingPlan, append:bool, sample:int, update:=false) -> Dictionary:
	var next := plan.duplicate(true) as PCGBuildingPlan if append else PCGBuildingPlan.new()
	if next.map_data.is_empty():
		next.map_data = {"version":1,"origin":origin,"pending":[],"sources":{}}
	var d := next.map_data
	if d.origin.is_empty() and not origin.is_empty():
		d.origin = origin
	var issues := errors.duplicate()
	for item in pending:
		if not item in d.pending:
			d.pending.append(item)
	var added := 0
	var updated := 0
	var compact := {}
	store_ranges(d)
	var barriers := constraints(next)
	for row in rows:
		if not row.selected:
			continue
		var f = footprint(row,sample)
		var reason := ""
		if f==null:
			reason = "核对层数、层高与总高" if row.holes.is_empty() else "核对内院边界与楼层标高"
		else:
			reason = " / ".join(f.validation_errors())
			if reason=="":
				for wing in f.fused_sections if f.is_fused() else [f]:
					if not shell_fits(wing):
						reason = "内墙退入 0.18 m 后不连续或转角相交，请检查窄边和凹角"
						break
		if reason!="":
			issues.append(row.key+" · "+reason)
			var draft := {"key":row.key,"geometry":row.rings,"properties":row.props,"source":source,"reason":reason}
			if not draft in d.pending:
				d.pending.append(draft)
			continue
		if row.get("estimate",false) and not placement_error(next,f,row.poly,true).is_empty():
			issues.append(row.key+" · 不符合生长区与退距")
			continue
		var current = next.get_footprint(f.id)
		if update and current and d.sources.has(String(f.id)):
			if Geometry2D.intersect_polygons(current.normalized_polygon(),f.normalized_polygon()).is_empty():
				issues.append(row.key+" · 同名但位置不同，请核对")
				continue
			if not same(values(current).polygon,values(f).polygon) and rows.any(func(candidate):
				return candidate.key!=row.key and not candidate.get("estimate",false) and not Geometry2D.intersect_polygons(current.normalized_polygon(),candidate.poly).is_empty()):
				issues.append(row.key+" · 疑似拆分，保留原栋")
				continue
			if merge_row(next,current,f,row,d.sources[String(f.id)],issues,barriers):
				updated += 1
				resolve_pending(d.pending,row)
			continue
		if update and not current:
			var matches := []
			for existing in next.footprints:
				var parts := Geometry2D.intersect_polygons(existing.normalized_polygon(),f.normalized_polygon())
				if not parts.is_empty():
					matches.append(existing)
			if not matches.is_empty():
				issues.append(row.key+" · 编号变化或占地重叠，请核对")
				continue
		if current or d.sources.has(String(f.id)):
			issues.append(row.key+" · 已有来源，跳过")
			continue
		# Only new buildings without measured floor count or overall height
		# can use a one-storey estimate. Existing manual layouts stay intact.
		var props:Dictionary = row.props
		var measured := false
		for key in ["building:levels","levels","num_floors","height","eave_height"]:
			if props.has(key) and number(props[key])>0:
				measured = true
				break
		if f.floors>1 and not f.is_fused() and not measured and not preload("res://scripts/building/roof.gd").attic(f):
			var routes := preload("res://scripts/building/interior_routes.gd").solve(f)
			if routes.error=="" and routes.warning!="":
				if prefer_single_storey: f.floors = 1
				compact[row.key] = f.floors
				issues.append(row.key+(" · 无高度资料且放不下楼梯，暂按单层" if prefer_single_storey else " · 保留样本层数，楼梯需手动处理"))
		d.sources[String(f.id)] = {"key":row.key,"source":source,"properties":row.props,"geometry":row.rings,
			"baseline":values(f),"sample":f.interior_design.use,"version":1,"seed":f.seed,
			"sample_values":DEFAULTS[USES.find(f.interior_design.use)].duplicate(),"inferred":row.get("estimate",false)}
		if compact.has(row.key):
			d.sources[String(f.id)].initial_floor_estimate = "single_no_stair" if prefer_single_storey else "sample_no_stair"
		next.footprints.append(f)
		resolve_pending(d.pending,row)
		added += 1
	return {"plan":next,"issues":issues,"added":added,"updated":updated,"compact":compact}

# An old failed import may now pass with the exact same source data. Never
# dismiss another provider's issue or a different shape sharing this ID.
func resolve_pending(items:Array,row:Dictionary):
	for i in range(items.size()-1,-1,-1):
		var item = items[i]
		if item is Dictionary and item.get("key")==row.key and item.get("source")==source \
				and item.get("geometry")==row.rings and item.get("properties")==row.props \
				and item.get("reason")!="重复来源编号":
			items.remove_at(i)

static func values(f) -> Dictionary:
	return {"roof":f.roof.duplicate(true),"floors":f.floors,"floor_height":f.floor_height,"use":f.interior_design.use,
		"polygon":PCGEditCommand.normalize_value(Array(f.polygon))}

static func same(a,b) -> bool:
	if (a is int or a is float) and (b is int or b is float):
		return is_equal_approx(float(a),float(b))
	if a is Array and b is Array:
		if a.size()!=b.size(): return false
		for i in a.size():
			if not same(a[i],b[i]): return false
		return true
	if a is Dictionary and b is Dictionary:
		if a.size()!=b.size(): return false
		for key in a:
			if not b.has(key) or not same(a[key],b[key]): return false
		return true
	return typeof(a)==typeof(b) and a==b

static func merge_row(plan,current,incoming,row,record,issues,barriers) -> bool:
	var before := values(current)
	var new := values(incoming)
	var changed := []
	var locks = record.get("locks",[])
	var p:Dictionary = row.props
	var has_height := p.has("height") or p.has("eave_height")
	var provided := {"roof":not incoming.roof.is_empty(),"floors":p.has("num_floors") or p.has("levels") or p.has("building:levels"),
		"floor_height":p.has("floor_height") or has_height,"use":USES.has(p.get("use",p.get("building",""))),"polygon":true}
	var linked:bool = not plan.connectors_for_building(current.id).is_empty()
	for slot in plan.bindings:
		if String(current.id) in String(slot):
			linked = true
	var candidate = current.duplicate(true)
	for key in new:
		if key=="roof" and not same(before.roof,record.baseline.get("roof",{})) and not same(before.roof,new.roof) and provided.roof:
			issues.append(row.key+" · 保留手动屋顶")
			continue
		if not provided[key] or same(before[key],new[key]):
			continue
		var protect:bool = current.is_fused() or incoming.is_fused() or key in locks or not same(before[key],record.baseline.get(key))
		var interior:Dictionary = current.interior_design
		var drawn:bool = not interior.stairs.is_empty() or not interior.halls.is_empty() or not interior.get("walls",[]).is_empty() or not interior.get("levels",{}).is_empty()
		if key=="polygon" and (not current.handles.is_empty() or drawn or current.roof.has("cuts")):
			protect = true
		if key=="polygon":
			for block in barriers:
				if not Geometry2D.intersect_polygons(block,incoming.normalized_polygon()).is_empty():
					protect = true
			for other in plan.footprints:
				if other!=current and not Geometry2D.intersect_polygons(other.normalized_polygon(),incoming.normalized_polygon()).is_empty():
					protect = true
		if protect or (linked and key!="use"):
			issues.append(row.key+" · 保留手改、锁定或关联属性 "+key)
			continue
		match key:
			"use": candidate.interior_design.use = new.use
			"polygon": candidate.polygon = incoming.polygon
			_: candidate.set(key,new[key])
		changed.append(key)
	if changed.is_empty():
		return false
	var total_conflict:bool = p.has("height") and absf(candidate.height()+preload("res://scripts/building/roof.gd").rise(candidate.roof)-number(p.height))>.05
	if total_conflict or (has_height and absf(candidate.height()-incoming.height())>.05) or not candidate.validation_errors().is_empty():
		for key in ["floors","floor_height","roof"]:
			if key in changed:
				changed.erase(key)
				candidate.set(key,current.get(key))
		issues.append(row.key+" · 高度组冲突，保留原高度和屋顶")
	if changed.is_empty() or not candidate.validation_errors().is_empty() or not shell_fits(candidate):
		return false
	plan.footprints[plan.footprints.find(current)] = candidate
	for key in changed:
		record.baseline[key] = new[key]
	record.properties = row.props
	record.geometry = row.rings
	issues.append(row.key+" · 更新 "+", ".join(changed))
	return true

static func rings(data:Dictionary,name:String) -> Array:
	var polys := []
	for saved in data.get(name,[]):
		var poly := PackedVector2Array()
		for p in saved: poly.append(Vector2(p[0],p[1]))
		polys.append(poly)
	return polys

func store_ranges(d:Dictionary):
	for name in ["reserved","growth","road_bands"]:
		var shapes:Array = {"reserved":excluded,"growth":manual_zones,"road_bands":road_bands}[name]
		if shapes.is_empty(): continue
		if not d.has(name): d[name] = []
		for shape in shapes:
			var encoded:Array = PCGEditCommand.normalize_value(Array(shape))
			if not encoded in d[name]: d[name].append(encoded)

func constraints(plan) -> Array:
	var barriers := rings(plan.map_data,"reserved")+rings(plan.map_data,"road_bands")
	for poly in excluded+road_bands:
		if not poly in barriers: barriers.append(poly)
	var road:Dictionary = plan.site.get("road",{})
	if not road.is_empty() and road.kind!="plan":
		const site = preload("res://scripts/district/site.gd")
		for i in site.STEPS:
			var t := float(i)/site.STEPS
			var end := float(i+1)/site.STEPS
			var w:float = road.width*.5+float(plan.site.get("setback",2))
			barriers.append(PackedVector2Array([site.point(road,t,w),site.point(road,t,-w),site.point(road,end,-w),site.point(road,end,w)]))
	return barriers

func placement_error(plan,f,poly:PackedVector2Array,estimated:=false) -> String:
	var entry:Dictionary = plan.map_data.get("sources",{}).get(String(f.id),{})
	if entry.is_empty() and not estimated: return ""
	for area in constraints(plan):
		if not Geometry2D.intersect_polygons(poly,area).is_empty():
			return "范围触及禁建区或道路退距，已保留原位"
	var generated:bool = estimated or entry.get("inferred",false)
	var allowed := rings(plan.map_data,"growth")+zones
	if generated and not allowed.is_empty() and not allowed.any(func(region):return Geometry2D.clip_polygons(poly,region).is_empty()):
		return "推测建筑需完整位于生长区内"
	for building in plan.footprints:
		if building.id==f.id: continue
		if not generated and not building.is_fused(): continue
		if not Geometry2D.intersect_polygons(poly,building.normalized_polygon()).is_empty():
			return "范围触及楼栋或院界"
	return ""

func populate(plan,kind:int,policy:int,manual:bool):
	rows = rows.filter(func(r):return not r.get("estimate",false))
	var permitted := rings(plan.map_data,"growth")
	var chosen := manual_zones if policy==1 else zones
	if policy==1 and manual and manual_zones.is_empty(): chosen = zones
	for region in chosen:
		if not region in permitted: permitted.append(region)
	if permitted.is_empty(): return
	var occupied := constraints(plan)
	for f in plan.footprints:
		occupied.append(f.normalized_polygon())
	for row in rows:
		occupied.append(row.poly)
	var spacing := 3.
	for region in permitted:
		var envelope := preload("res://scripts/building/footprint_geometry_ops.gd").polygon_bounds(region)
		var dim:Vector2 = [Vector2(10,9),Vector2(14,12),Vector2(20,12),Vector2(18,14)][kind]
		var count := 0
		var y := envelope.position.y+spacing
		while y+dim.y<=envelope.end.y and count<400:
			var x := envelope.position.x+spacing
			while x+dim.x<=envelope.end.x and count<400:
				var rect := Rect2(Vector2(x,y),dim)
				count += 1
				x += dim.x+spacing
				var poly := PackedVector2Array([rect.position,Vector2(rect.end.x,y),rect.end,Vector2(rect.position.x,rect.end.y)])
				if not Geometry2D.clip_polygons(poly,region).is_empty():
					continue
				var safe := true
				var keep := Geometry2D.offset_polygon(poly,spacing-.01,Geometry2D.JOIN_MITER)[0]
				for other in occupied:
					if not Geometry2D.intersect_polygons(keep,other).is_empty():
						safe = false
						break
				if safe:
					occupied.append(poly)
					var key := "fill_"+str(rect).sha256_text().left(14)
					rows.append({"key":key,"poly":poly,"holes":[],"props":{"use":USES[kind],"estimated":true},"rings":[],"estimate":true,"selected":policy!=0,"label":"推测"})
			y += dim.y+spacing

static func locks_dialog(ui):
	var id := String(ui.selected_id)
	if not ui.plan.map_data.get("sources",{}).has(id):
		ui.status_label.text = "请选择地图导入的建筑"
		return
	var next = ui.plan.duplicate(true)
	var entry = next.map_data.sources[id]
	var dlg := ConfirmationDialog.new()
	dlg.title = "增量更新 · 保留选中属性"
	var stack := VBoxContainer.new()
	dlg.add_child(stack)
	for pair in [["floors","楼层数"],["floor_height","层高"],["polygon","外轮廓"],["use","用途"],["roof","屋顶结构"]]:
		var b := CheckBox.new()
		b.name = pair[0]
		b.text = pair[1]
		b.button_pressed = pair[0] in entry.get("locks",[])
		stack.add_child(b)
	dlg.confirmed.connect(func():
		entry.locks = []
		for b in stack.get_children():
			if b.button_pressed:
				entry.locks.append(String(b.name))
		ui._replace_plan(next,"保护地图属性"))
	ui.add_child(dlg)
	dlg.visibility_changed.connect(func():
		if not dlg.visible: dlg.queue_free())
	dlg.popup_centered(Vector2i(345,240))
