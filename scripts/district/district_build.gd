extends RefCounted

const Demand = preload("res://scripts/district/demand.gd")
var catalog := PCGBuildingComponentCatalog.new()
var generator := PCGBuildingGenerator.new()
var demand := Demand.new()
var entries := {}
var batch := {}
var rebuilt := []

func _init() -> void:
	catalog.load_from("res://assets/building_components")
	demand.scan()

# Stage new nodes off-tree. Never evict the last valid preview on failure.
func sync(design, parent: Node3D) -> String:
	if not catalog.errors.is_empty():
		return " / ".join(catalog.errors)
	var plan: PCGBuildingPlan = design.plan()
	var issues := plan.validation_errors()
	if not issues.is_empty():
		return " / ".join(issues)
	var next := {}
	rebuilt.clear()
	for f in plan.footprints:
		var id := String(f.id)
		var b: Dictionary = design.state.lots[id]
		var inputs := f.semantic_data()
		# Closely traced neighbours can affect facade occupancy.
		if design.state.road.kind=="plan":
			inputs["obstacles"] = plan.footprints.map(func(other): return [other.id,other.height(),other.semantic_data().polygon])
		var signature: String = design.digest(inputs)
		if entries.get(id,{}).get("signature","") == signature:
			next[id] = entries[id]
			continue
		var result := generator.build_building(f, str(b.seed),catalog,plan.footprints,[],plan)
		if not result.errors.is_empty():
			for key in rebuilt:
				next[key].root.free()
			return " / ".join(result.errors)
		var door := Vector3.ZERO
		for part in result.root.get_node("StandardComponents").get_children():
			if part.get_meta("component_role") in [PCGBuildingComponentDefinition.Role.DOOR, PCGBuildingComponentDefinition.Role.DOUBLE_DOOR]:
				door = part.position
		var door_at := Vector2(door.x,door.z)
		var on_front := Geometry2D.get_closest_point_to_segment(door_at,f.polygon[0],f.polygon[1])
		if door == Vector3.ZERO or (design.state.road.kind!="plan" and door_at.distance_to(on_front)>.1):
			result.root.free()
			for key in rebuilt:
				next[key].root.free()
			return id + " 主入口未能临街"
		next[id] = {"root":result.root, "signature":signature, "footprint":f,
			"door":door,"slots":Demand.collect(result,catalog)}
		rebuilt.append(id)
	for id in entries:
		if not next.has(id) or id in rebuilt:
			entries[id].root.free()
	entries = next
	for id in rebuilt:
		parent.add_child(entries[id].root)
	batch = demand.forecast(entries,design)
	batch.network = design.network(entries)
	return ""
