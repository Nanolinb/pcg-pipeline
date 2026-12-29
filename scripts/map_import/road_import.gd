extends RefCounted

static func read(data: Variant,src,tag: String) -> Dictionary:
	var result := {"roads":[],"issues":PackedStringArray()}
	if not data is Dictionary:
		result.issues.append("道路资料不是有效对象")
		return result
	_ensure_origin(data,src)
	var lines: Variant = data.get("roads",[])
	if lines is Array:
		for index in lines.size():
			var line: Variant = lines[index]
			var options: Dictionary = line if line is Dictionary else {}
			var points: Variant = line.get("points",[]) if line is Dictionary else line
			var key: String = str(line.get("id","root_%d" % index)) if line is Dictionary else "root_%d" % index
			_append(result,points,options,src,tag,key)
	var features: Variant = data.get("features",[])
	if features is Array:
		for index in features.size():
			var feature: Variant = features[index]
			if not feature is Dictionary or not feature.get("geometry") is Dictionary:
				continue
			var geometry: Dictionary = feature.geometry
			if geometry.get("type") not in ["LineString","MultiLineString"]:
				continue
			var properties: Dictionary = feature.get("properties",{}) if feature.get("properties",{}) is Dictionary else {}
			var key := str(feature.get("id",properties.get("id","road_%d" % index)))
			var parts: Array = [geometry.get("coordinates",[])] if geometry.type=="LineString" else geometry.get("coordinates",[])
			for part in parts.size():
				var options := properties.duplicate(true)
				options["geometry_coordinates"] = true
				_append(result,parts[part],options,src,tag,key if parts.size()==1 else key+"/%d" % part)
	return result

static func merge(plan: PCGBuildingPlan,roads: Array,replace: bool) -> PCGBuildingPlan:
	var next := plan.duplicate(true) as PCGBuildingPlan
	if replace:
		next.ground_roads = next.ground_roads.filter(func(road): return road.source.is_empty() or road.source.get("manual_edit",false))
	for imported in roads:
		var existing: PCGGroundRoad = null
		for road in next.ground_roads:
			if road.id==imported.id or not road.source.is_empty() and road.source.get("id")==imported.source.get("id") and road.source.get("tag")==imported.source.get("tag"):
				existing = road
				break
		if existing!=null:
			if existing.source.get("manual_edit",false):
				continue
			var stable_id := existing.id
			existing.points=imported.points.duplicate(); existing.heights=imported.heights.duplicate()
			existing.width=imported.width; existing.kind=imported.kind; existing.elevation=imported.elevation
			existing.source=imported.source.duplicate(true); existing.id=stable_id
		else:
			next.ground_roads.append(imported.duplicate(true))
	return next

static func _append(result: Dictionary,raw: Variant,options: Dictionary,src,tag: String,key: String) -> void:
	if not raw is Array or raw.size()<2:
		result.issues.append(key+"：道路至少需要两个节点")
		return
	if raw.size()>128:
		result.issues.append(key+"：道路超过 128 节点，请先简化")
		return
	var points := PackedVector2Array()
	var heights := PackedFloat32Array()
	var coordinates_have_height := true
	for item in raw:
		if not src.pair(item):
			points.clear()
			break
		points.append(src.project(item))
		var has_height: bool = item is Array and item.size()>=3 and _number(item[2])!=INF
		if has_height:
			heights.append(float(item[2]))
		else:
			coordinates_have_height = false
			heights.append(0.)
	if points.size()<2:
		result.issues.append(key+"：道路坐标损坏")
		return
	var road := PCGGroundRoad.new()
	road.id = StringName("map_"+(tag+":"+key).sha256_text().left(20))
	road.points = points
	var explicit_heights: Variant = options.get("heights",null)
	if explicit_heights is Array and explicit_heights.size()==points.size():
		heights = PackedFloat32Array(explicit_heights)
		coordinates_have_height = true
	var elevation: float = _number(options.get("elevation",options.get("height",0.)))
	if elevation==INF: elevation = 0.
	road.elevation = elevation
	var level: float = _number(options.get("level",0.))
	var bridge: Variant = options.get("bridge",false)
	var elevated: bool = options.get("kind","")=="elevated" or bridge not in [false,"no","none",null,"false",0] or level>0
	road.kind = str(options.get("kind","elevated" if elevated else "ground"))
	if road.kind not in ["ground","service","pedestrian","elevated"]: road.kind = "ground"
	road.width = _road_width(options)
	var height_known := coordinates_have_height or options.has("elevation") or options.has("height") or options.has("heights")
	if coordinates_have_height:
		road.heights = heights
	elif height_known:
		for index in heights.size(): heights[index] = elevation
		road.heights = heights
	else:
		road.heights = PackedFloat32Array()
	road.source = {"id":key,"tag":tag,"height_status":"known" if height_known else "unknown"}
	if options.get("highway","")!="": road.source["highway"] = str(options.highway)
	var problems := road.validation_errors()
	if not problems.is_empty():
		result.issues.append(key+"："+" / ".join(problems))
		return
	result.roads.append(road)
	if road.kind=="elevated" and not height_known:
		result.issues.append(key+"：高架标高未知，已导入为待调高的三维道路")

static func _road_width(options: Dictionary) -> float:
	var width := _number(options.get("width",0.))
	if width>0: return clampf(width,2.,32.)
	var lanes := _number(options.get("lanes",0.))
	if lanes>0: return clampf(lanes*3.25,2.,32.)
	var highway := str(options.get("highway",""))
	return {"motorway":12.,"trunk":10.,"primary":9.,"secondary":8.,"tertiary":7.,"residential":6.,"service":4.,"footway":2.}.get(highway,6.)

static func _ensure_origin(data: Dictionary,src) -> void:
	if src.local or not src.origin.is_empty():
		return
	var candidates := []
	for line in data.get("roads",[]):
		candidates.append(line.get("points",[]) if line is Dictionary else line)
	for feature in data.get("features",[]):
		if not feature is Dictionary or not feature.get("geometry") is Dictionary: continue
		var geometry: Dictionary = feature.geometry
		if geometry.get("type")=="LineString": candidates.append(geometry.get("coordinates",[]))
		elif geometry.get("type")=="MultiLineString":
			for line in geometry.get("coordinates",[]): candidates.append(line)
	for line in candidates:
		if line is Array and not line.is_empty() and src.pair(line[0]):
			src.origin = [line[0][0],line[0][1]]
			return

static func _number(value: Variant) -> float:
	if value is int or value is float:
		return float(value) if is_finite(value) else INF
	if value is String and value.is_valid_float():
		return float(value)
	return INF
