extends RefCounted

# Keep the geographic origin in double precision. Vector2 is only for local metres.
const METRES := 111319.49079327358
const USES := ["housing","office","workshop","warehouse"]
const DEFAULTS := [[3,2.8],[4,3.2],[1,4.5],[1,4.8]]
var origin := []
var rows := []
var pending := []
var errors := PackedStringArray()
var source := ""
var local := false

static func pair(v) -> bool:
	return v is Array and v.size()>=2 and (v[0] is float or v[0] is int) and (v[1] is float or v[1] is int) and is_finite(v[0]) and is_finite(v[1])

static func valid_state(d: Dictionary) -> bool:
	if d.is_empty():
		return true
	if d.get("version")!=1 or not d.get("sources") is Dictionary or not d.get("pending") is Array:
		return false
	if not d.get("origin") is Array or (not d.origin.is_empty() and not pair(d.origin)):
		return false
	for key in d.sources:
		var record = d.sources[key]
		if not record is Dictionary or not record.get("key") is String or not record.get("baseline") is Dictionary:
			return false
	return true

func project(p: Array) -> Vector2:
	if local:
		return Vector2(p[0],p[1])
	return Vector2((float(p[0])-origin[0])*METRES*cos(deg_to_rad(origin[1])),(origin[1]-float(p[1]))*METRES)

func parse(data, prior := [], tag := "") -> String:
	rows.clear()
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
	if rows.is_empty() and pending.is_empty():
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
	if polys.size()>2:
		origin = prior
		return "多内院，保留原始环待处理"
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
	if body==0 and total>0:
		body = total-number(p.get("roof:height",p.get("roof_height",0)))
	if n==0:
		n = maxf(1,round(body/(h if h>0 else DEFAULTS[kind][1]))) if body>0 else DEFAULTS[kind][0]
	f.floors = int(n)
	f.floor_height = h if h>0 else (body/n if body>0 and n>0 else DEFAULTS[kind][1])
	if n!=floor(n) or body<0 or (body>0 and absf(f.height()-body)>.05):
		return null
	if not row.holes.is_empty() and not preload("res://scripts/map_import/courtyard.gd").divide(f,row.holes[0]):
		return null
	return f

func prepare(plan:PCGBuildingPlan, append:bool, sample:int) -> Dictionary:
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
	for row in rows:
		if not row.selected:
			continue
		var f = footprint(row,sample)
		if f==null or not f.validation_errors().is_empty():
			issues.append(row.key+" · 轮廓或高度待核对")
			var draft := {"key":row.key,"geometry":row.rings,"properties":row.props,"source":source}
			if not draft in d.pending:
				d.pending.append(draft)
			continue
		if next.get_footprint(f.id) or d.sources.has(String(f.id)):
			issues.append(row.key+" · 已有来源，跳过")
			continue
		d.sources[String(f.id)] = {"key":row.key,"source":source,"properties":row.props,"geometry":row.rings,
			"baseline":{"floors":f.floors,"floor_height":f.floor_height,"use":f.interior_design.use,"polygon":PCGEditCommand.normalize_value(Array(f.polygon))}}
		next.footprints.append(f)
		added += 1
	return {"plan":next,"issues":issues,"added":added}
