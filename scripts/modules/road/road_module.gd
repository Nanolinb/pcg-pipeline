extends RefCounted

# ROAD-PILOT-01 integration bridge: connects road_solver / road_editor / road_panel
# to the frozen RoadHost contract without loading building_workbench or scene paths.

const Solver = preload("res://scripts/modules/road/road_solver.gd")
const Host = preload("res://scripts/building/road_host.gd")

# Connect bridge.host.changes_committed(road_id, building_ids, revision) for commit events.
var host := Host.new()

static func solve(state: Dictionary, road: PCGGroundRoad, policy: String) -> Dictionary:
	return Solver.solve(state, road, policy)

static func intersects(polygon: PackedVector2Array, road: PCGGroundRoad, top: float = INF) -> bool:
	return Solver.intersects_polygon(polygon, road, top)

static func solve_callable() -> Callable:
	return Callable(Solver, "solve")

static func intersects_callable() -> Callable:
	return Callable(Solver, "intersects_polygon")

static func apply_v0181_focus(root: Node) -> void:
	if root is BaseButton:
		root.focus_mode = Control.FOCUS_NONE
	for child in root.get_children():
		apply_v0181_focus(child)

static func next_road_id(roads: Array) -> StringName:
	var used := {}
	for item in roads:
		if item is PCGGroundRoad:
			used[item.id] = true
		elif item is StringName or item is String:
			used[StringName(item)] = true
	var index := maxi(1, roads.size() + 1)
	while used.has(StringName("road_%d" % index)):
		index += 1
	return StringName("road_%d" % index)

static func plan_state(plan: PCGBuildingPlan) -> Dictionary:
	return Host.snapshot(plan)

# Returns RoadHost.preview_changes enriched with a "moves" dictionary so
# road_panel.show_preview reports the real retreat count.
static func preview_plan(plan: PCGBuildingPlan, road: PCGGroundRoad, policy: String) -> Dictionary:
	if plan == null:
		return {"ok": false, "moves": {}, "moved": [], "conflicts": [{"building": &"", "reason": "缺少正式方案"}], "plan": plan}
	var result: Dictionary = Host.preview_changes(plan, road, policy, solve_callable(), intersects_callable())
	if not result.has("moves"):
		var moves := {}
		for id in result.get("moved", []):
			var before := plan.get_footprint(id)
			var after: PCGBuildingFootprint = result.plan.get_footprint(id) if result.get("plan") is PCGBuildingPlan else null
			if before != null and after != null and not before.polygon.is_empty() and not after.polygon.is_empty():
				moves[id] = after.polygon[0] - before.polygon[0]
		result["moves"] = moves
	return result

func commit_plan(plan: PCGBuildingPlan, preview: Dictionary, road: PCGGroundRoad,
		policy: String, submit: Callable) -> String:
	return host.commit_changes(plan, preview, road, policy, solve_callable(), intersects_callable(), submit)

# Snapshot-only preview for environments without PCGBuildingPlan (pure state Dictionary).
static func preview_state(state: Dictionary, road: PCGGroundRoad, policy: String) -> Dictionary:
	var candidate := road.duplicate(true) as PCGGroundRoad if road != null else null
	var result := {"ok": false, "moves": {}, "moved": [], "conflicts": [],
		"policy": policy, "revision": String(state.get("revision", "")), "road_id": &"", "request": {}}
	if candidate == null:
		result.conflicts = [{"building": &"", "reason": "缺少道路"}]
		return result
	result.road_id = candidate.id
	result.request = candidate.semantic_data()
	var problems := candidate.validation_errors()
	if not problems.is_empty():
		result.conflicts = [{"building": &"道路", "reason": problems[0]}]
		return result
	var raw: Dictionary = Solver.solve(state, candidate, policy)
	var moves: Dictionary = raw.get("moves", {})
	var conflicts: Array = raw.get("conflicts", [])
	var preview_polygons := {}
	for item in state.get("buildings", []):
		var id: StringName = item.get("id", &"")
		if moves.has(id):
			preview_polygons[id] = Transform2D(0., moves[id]) * (item.polygon as PackedVector2Array)
	result.moves = moves
	result.moved = moves.keys()
	result.conflicts = conflicts
	result.ok = conflicts.is_empty()
	result["preview_polygons"] = preview_polygons
	return result
