extends RefCounted

# I1 / M1 v1. Only the host may create a plan candidate and publish it.
const Doc = preload("res://scripts/building/plan_document.gd")
const Source = preload("res://scripts/map_import/map_source.gd")
const Routes = preload("res://scripts/building/interior_routes.gd")

signal changes_committed(road_id: StringName, building_ids: Array, revision: String)

static func protection(plan: PCGBuildingPlan, f: PCGBuildingFootprint) -> String:
	if not plan.map_data.get("sources",{}).get(String(f.id),{}).get("locks",[]).is_empty():
		return "地图来源已锁定"
	if not plan.connectors_for_building(f.id).is_empty():
		return "已连接廊桥"
	if not f.mounts.is_empty() or not f.custom_attachments.is_empty():
		return "含手动门窗或附着"
	if f.interior_design != Routes.DEFAULT:
		return "含人工室内布局"
	for section in f.fused_sections:
		var reason := protection(plan,section)
		if reason!="": return reason
	return ""

# Highest occupied roof in a fused group. Match the roof editor's absolute rise.
static func building_top(f: PCGBuildingFootprint) -> float:
	var top := f.ground_elevation+f.height()
	if not f.is_fused():
		return top+preload("res://scripts/building/roof.gd").rise(f.roof)
	for section in f.fused_sections:
		top = maxf(top,building_top(section))
	return top

static func get_building_snapshot(plan: PCGBuildingPlan) -> Array:
	var result := []
	for f in plan.footprints:
		var record: Dictionary = plan.map_data.get("sources",{}).get(String(f.id),{})
		result.append({"id":f.id,"polygon":f.normalized_polygon().duplicate(),
			"top":building_top(f),"base":f.ground_elevation,
			"protected_reason":protection(plan,f),"inferred":record.get("inferred",false)})
	return result

static func get_road_snapshot(plan: PCGBuildingPlan) -> Array:
	var result := []
	for road in plan.ground_roads:
		result.append(road.duplicate(true))
	return result

static func get_site_constraints(plan: PCGBuildingPlan) -> Dictionary:
	return {"barriers":Source.new().constraints(plan).duplicate(true),"growth":Source.rings(plan.map_data,"growth")}

static func snapshot(plan: PCGBuildingPlan) -> Dictionary:
	return {"version":1,"revision":Doc.revision(plan),"buildings":get_building_snapshot(plan),
		"roads":get_road_snapshot(plan),"site":get_site_constraints(plan)}

static func failure(reason: String, id: StringName = &"") -> Dictionary:
	return {"ok":false,"conflicts":[{"building":id,"reason":reason}],"moved":[]}

static func _store_road(next: PCGBuildingPlan, candidate: PCGGroundRoad) -> void:
	var road := candidate.duplicate(true) as PCGGroundRoad
	for i in next.ground_roads.size():
		var old := next.ground_roads[i]
		if old.id!=road.id: continue
		road.source = old.source.duplicate(true)
		if not old.source.is_empty() and road.semantic_data()!=old.semantic_data():
			road.source["manual_edit"] = true
		next.ground_roads[i] = road
		return
	next.ground_roads.append(road)

static func _translate(f: PCGBuildingFootprint, delta: Vector2) -> void:
	f.polygon = Transform2D(0.,delta)*f.polygon
	for section in f.fused_sections:
		_translate(section,delta)

# The solver receives no live plan, nodes or edit session. Revalidate its output
# against the unmodified host, including unaffected roads and adjacent buildings.
static func preview_changes(plan: PCGBuildingPlan, road: PCGGroundRoad, policy: String,
		solve: Callable, intersects: Callable) -> Dictionary:
	if road==null or policy not in ["protect","retreat","replan"]:
		return failure("缺少道路或影响策略无效")
	var problems := road.validation_errors()
	if not problems.is_empty(): return failure(problems[0])
	var state := snapshot(plan)
	var revision: String = state.revision
	var proposal = solve.call(state,road.duplicate(true),policy)
	if not proposal is Dictionary or not proposal.get("moves") is Dictionary or not proposal.get("conflicts") is Array:
		return failure("道路模块返回的建议格式无效")
	var next := plan.duplicate(true) as PCGBuildingPlan
	_store_road(next,road)
	var moved := []
	for id in proposal.moves:
		var delta = proposal.moves[id]
		if not id is StringName or not delta is Vector2 or not delta.is_finite() or delta.is_zero_approx():
			return failure("无效建筑标识或位移")
		var f := next.get_footprint(id)
		if f==null or policy=="protect" or protection(plan,f)!="":
			return failure("禁止移动该建筑",id)
		if not intersects.call(f.normalized_polygon(),road.duplicate(true),building_top(f)):
			return failure("拒绝移动未受影响的建筑",id)
		_translate(f,delta)
		moved.append(id)
	var conflicts := []
	for conflict in proposal.conflicts:
		if not conflict is Dictionary or not conflict.get("reason") is String or not conflict.get("building") is StringName:
			return failure("无效的冲突记录")
		conflicts.append(conflict.duplicate(true))
	var issue := validate_changes(next,road.id,moved,intersects,conflicts)
	if not issue.is_empty(): return issue
	return {"ok":conflicts.is_empty(),"revision":revision,"plan":next,"moved":moved,
		"conflicts":conflicts,"road_id":road.id,"policy":policy,"request":road.semantic_data().duplicate(true)}

static func validate_changes(next: PCGBuildingPlan, road_id: StringName, moved: Array,
		intersects: Callable, conflicts: Array) -> Dictionary:
	var site := get_site_constraints(next)
	var roads := get_road_snapshot(next)
	for f in next.footprints:
		var poly := f.normalized_polygon()
		var changed := moved.has(f.id)
		for r in roads:
			if not changed and r.id!=road_id: continue
			if intersects.call(poly,r,building_top(f)):
				if changed: return failure("退让目标仍与道路相交",f.id)
				if not conflicts.any(func(c): return c.building==f.id):
					conflicts.append({"building":f.id,"reason":"道路与建筑相交"})
		if not changed: continue
		for other in next.footprints:
			if other!=f and not Geometry2D.intersect_polygons(poly,other.normalized_polygon()).is_empty():
				return failure("退让目标与邻楼重叠",f.id)
		for area in site.barriers:
			if not Geometry2D.intersect_polygons(poly,area).is_empty():
				return failure("退让目标触及禁建区或道路退距",f.id)
		var issue := Source.new().placement_error(next,f,poly)
		if issue!="": return failure(issue,f.id)
	return {}

static func is_current(plan: PCGBuildingPlan, preview: Dictionary, road: PCGGroundRoad, policy: String) -> bool:
	return road!=null and preview.get("policy")==policy and preview.get("request")==road.semantic_data() \
		and preview.get("revision","")==Doc.revision(plan)

# Only the host holds submit. The callback must validate, build and record one
# undo action. Never trust the mutable display copy as the submitted result.
func commit_changes(plan: PCGBuildingPlan, preview: Dictionary, road: PCGGroundRoad,
		policy: String, solve: Callable, intersects: Callable, submit: Callable) -> String:
	if not is_current(plan,preview,road,policy): return "方案或道路已变化，请重新预览"
	if not preview.get("ok",false): return "道路仍有冲突，请重新预览"
	var verified := preview_changes(plan,road,policy,solve,intersects)
	if not verified.ok or Doc.revision(verified.plan)!=Doc.revision(preview.plan):
		return "建议与预览不一致，请重新预览"
	if not submit.call(verified.plan): return "道路未提交，已保留原方案"
	changes_committed.emit(road.id,verified.moved,Doc.revision(verified.plan))
	return ""

static func cancel_preview(preview: Dictionary) -> void:
	preview.clear()
