extends RefCounted

# Stable facade for existing callers. Only the host writes plan candidates.
const Host = preload("res://scripts/building/road_host.gd")
const Solver = preload("res://scripts/modules/road/road_solver.gd")

static func apply(plan: PCGBuildingPlan,road: PCGGroundRoad,policy: String) -> Dictionary:
	return Host.preview_changes(plan,road,policy,Solver.solve,Solver.intersects_polygon)

static func protected_building(plan: PCGBuildingPlan,f: PCGBuildingFootprint) -> bool:
	return Host.protection(plan,f)!=""

static func intersects(f: PCGBuildingFootprint,road: PCGGroundRoad) -> bool:
	return intersects_polygon(f.normalized_polygon(),road,Host.building_top(f))

static func intersects_polygon(polygon: PackedVector2Array,road: PCGGroundRoad,building_top := INF) -> bool:
	return Solver.intersects_polygon(polygon,road,building_top)

static func placement_error(plan: PCGBuildingPlan,f: PCGBuildingFootprint,polygon: PackedVector2Array) -> String:
	var top := Host.building_top(f)
	for road in plan.ground_roads:
		if intersects_polygon(polygon,road,top):
			if road.kind=="elevated":
				return "%s 与高架 %s 净空冲突，请降低楼高、移开建筑或调高道路。" % [f.id,road.id]
			return "%s 占用道路 %s 或退距，请移开建筑或调整道路。" % [f.id,road.id]
	return ""
