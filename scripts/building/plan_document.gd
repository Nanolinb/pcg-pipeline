extends RefCounted

# Only exported data of known plan types crosses the file boundary.
# Node paths, scripts and Resource references never come from the document.
const PATH := "user://building-plan.json"
const BATCH := "user://building-demand.json"
static var CHILDREN := {"decoration_rules":PCGFacadeDecorationRule,
	"footprints":PCGBuildingFootprint,"fused_sections":PCGBuildingFootprint,
	"connectors":PCGSkybridgeConnector,"skybridges":PCGSkybridgeDefinition,"ground_roads":PCGGroundRoad}
const Design = preload("res://scripts/district/level_design.gd")

static func fields(obj: Resource) -> Array:
	var keys := []
	for field in obj.get_property_list():
		if field.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and field.usage & PROPERTY_USAGE_STORAGE:
			keys.append(String(field.name))
	return keys

static func encode(obj: Resource) -> Dictionary:
	var data := {}
	for key in fields(obj):
		var v: Variant = obj.get(key)
		if key in ["handles","map_data","roof","decoration_rules","custom_attachments","mounts","ground_roads","heights","source"] and v.is_empty():
			continue
		if CHILDREN.has(key):
			data[key] = []
			for child in v:
				data[key].append(encode(child))
		elif v is PackedVector2Array or v is PackedInt32Array or v is PackedFloat32Array:
			data[key] = PCGEditCommand.normalize_value(Array(v))
		else:
			data[key] = PCGEditCommand.normalize_value(v)
	return data

static func numbers(v: Variant,n: int) -> bool:
	if not v is Array or v.size()!=n:
		return false
	for item in v:
		if not (item is int or item is float) or not is_finite(item) or absf(item)>1000000:
			return false
	return true

static func decode(data: Variant, obj: Resource, depth := 0) -> bool:
	var keys := fields(obj)
	if obj is PCGBuildingPlan and data is Dictionary and not data.has("map_data"):
		keys.erase("map_data")
	if obj is PCGBuildingPlan and data is Dictionary and not data.has("ground_roads"):
		keys.erase("ground_roads")
	if obj is PCGBuildingFootprint and data is Dictionary and not data.has("decoration_rules"):
		keys.erase("decoration_rules")
	if obj is PCGBuildingFootprint and data is Dictionary and not data.has("handles"):
		keys.erase("handles")
	if obj is PCGBuildingFootprint and data is Dictionary and not data.has("roof"):
		keys.erase("roof")
	if obj is PCGBuildingFootprint and data is Dictionary and not data.has("custom_attachments"):
		keys.erase("custom_attachments")
	if obj is PCGGroundRoad and data is Dictionary:
		for optional in ["heights","source"]:
			if not data.has(optional): keys.erase(optional)
	if obj is PCGBuildingFootprint and data is Dictionary and not data.has("mounts"):
		keys.erase("mounts")
	if depth>2 or not data is Dictionary or not data.has_all(keys) or data.size()!=keys.size():
		return false
	for key in keys:
		var v: Variant = data[key]
		var dest: Variant = obj.get(key)
		if CHILDREN.has(key):
			if not v is Array:
				return false
			var rule_ids := {}
			for entry in v:
				var child: Resource = CHILDREN[key].new()
				if not decode(entry,child,depth+1):
					return false
				if child is PCGFacadeDecorationRule:
					if rule_ids.has(child.component_id) or not child.validation_errors().is_empty() or not PCGFacadeDecorationRule.FloorScope.values().has(child.floor_scope):
						return false
					rule_ids[child.component_id] = true
				dest.append(child)
		elif key=="nodes":
			if not v is Array:
				return false
			for entry in v:
				if not entry is Dictionary or not entry.has("position") or not numbers([entry.get("tension",1)],1):
					return false
				var node: Dictionary = entry.duplicate()
				for field in ["position","in","out"]:
					if node.has(field):
						var pt: Variant = node[field]
						if not numbers(pt,3):
							return false
						node[field] = Vector3(pt[0],pt[1],pt[2])
				dest.append(node)
		elif dest is PackedVector2Array:
			if not v is Array:
				return false
			for p in v:
				if not numbers(p,2):
					return false
				dest.append(Vector2(p[0],p[1]))
		elif dest is PackedInt32Array:
			if not v is Array or not numbers(v,v.size()):
				return false
			for x in v:
				if x!=floor(x):
					return false
			dest = PackedInt32Array(v)
		elif dest is PackedFloat32Array:
			if not v is Array or not numbers(v,v.size()):
				return false
			dest = PackedFloat32Array(v)
		elif dest is Vector2 or dest is Color:
			if not numbers(v,2 if dest is Vector2 else 4):
				return false
			dest = BuildingPlanSession._denormalized(v,dest)
		elif dest is StringName and v is String:
			dest = StringName(v)
		elif dest is float or dest is int:
			if not numbers([v],1) or (dest is int and v!=floor(v)):
				return false
			dest = type_convert(v,typeof(dest))
		elif typeof(v)==typeof(dest):
			dest = v
		else:
			return false
		obj.set(key,dest)
	return true

static func validate(plan: PCGBuildingPlan, catalog: PCGBuildingComponentCatalog) -> String:
	if not preload("res://scripts/map_import/map_source.gd").valid_state(plan.map_data):
		return "地图来源记录损坏"
	var errors := plan.validation_errors()
	var ids := {}
	for f in plan.footprints:
		for section in f.fused_sections if f.is_fused() else [f]:
			if ids.has(section.id) or section.floors<1 or section.floors>64 or section.floor_height<2 or section.floor_height>24:
				return "分区 ID 重复或楼层参数越界"
			ids[section.id] = true
			errors.append_array(catalog.binding_errors(section))
	for c in plan.connectors:
		if not plan.get_footprint(c.building_id):
			return "结合点缺少关联建筑"
	for b in plan.skybridges:
		if not catalog.get_definition(b.component_id):
			return "未知廊桥构件"
	if plan.site.has("source"):
		var site := plan.site
		if not site.get("road") is Dictionary or not site.get("layers") is Dictionary or site.get("style")!="waste":
			return "场地格式错误"
		var road: Dictionary = site.road
		if not road.get("kind") in ["line","arc","ring"] or not Design._int_in(road.get("length"),12,350) or not Design._int_in(road.get("width"),4,32) or not Design._int_in(road.get("bend"),5,125):
			return "道路参数错误"
		if not Design._int_in(site.get("spacing"),1,45) or not Design._int_in(site.get("setback"),2,50):
			return "间距或退距错误"
		for key in Design.Site.LAYERS:
			if key=="height":
				if not Design._int_in(site.layers.get(key),4,7):
					return "高架高度错误"
			elif not site.layers.get(key) is bool:
				return "缺少设施图层"
		for key in ["length","width","bend"]:
			road[key] = int(road[key])
		site.layers.height = int(site.layers.height)
	elif not plan.site.is_empty():
		var d := Design.new()
		var problem := d.validate(plan.site)
		d.history.dispose()
		if problem!="":
			return problem
	for brief in plan.briefs.values():
		if not brief is String or brief.strip_edges().is_empty():
			return "无效的美术要求"
	for pin in plan.bindings.values():
		if not pin is Dictionary or not pin.has_all(["asset","version","task","spec"]):
			return "绑定记录不完整"
		for key in pin:
			if not pin[key] is String and not pin[key] is StringName:
				return "绑定字段无效"
	return " / ".join(errors)

static func revision(plan: PCGBuildingPlan) -> String:
	# Canonicalize the same JSON number representation before and after a disk round trip.
	var doc := JSON.stringify(encode(plan),"",true,true)
	return JSON.stringify(JSON.parse_string(doc),"",true,true).sha256_text()

static func save(plan: PCGBuildingPlan,catalog: PCGBuildingComponentCatalog,path := PATH) -> String:
	var problem := validate(plan,catalog)
	if problem!="":
		return problem
	var doc := {"schema":1,"plan":encode(plan)}
	return PCGAtomicStore.new().save(path,JSON.stringify(doc,"\t",true,true)).error

static func read(catalog: PCGBuildingComponentCatalog,path := PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"error":"尚未保存建筑方案"}
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var plan := PCGBuildingPlan.new()
	if not doc is Dictionary or doc.get("schema")!=1 or not decode(doc.get("plan"),plan):
		return {"error":"建筑文档格式不兼容或字段损坏"}
	return {"error":validate(plan,catalog),"plan":plan}
