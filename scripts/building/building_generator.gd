@tool
class_name PCGBuildingGenerator
extends RefCounted

const Roof = preload("res://scripts/building/roof.gd")
const Definition = preload("res://scripts/building/building_component_definition.gd")
const MeshFactory = preload("res://scripts/building/building_mesh_factory.gd")
const MeshBuildUtil = preload("res://addons/pcg_shared/mesh_build_util.gd")
const InteriorGenerator = preload("res://scripts/building/building_interior_generator.gd")

# Keep the exact facade queries, including rejected placements. A neighbor
# moving within the broad phase need not invalidate a single slot.
var _queries := []

func obstacles_changed(root:Node3D,id:StringName,nearby:Array) -> bool:
	if not root.has_meta("facade_queries"):
		return true
	for pair in root.get_meta("facade_queries"):
		if _hits_obstacles(pair[0],id,nearby)!=pair[1]:
			return true
	return false

func _test_obstacle(bounds:AABB,id:StringName,obstacles:Array) -> bool:
	var blocked := _hits_obstacles(bounds,id,obstacles)
	_queries.append([bounds,blocked])
	return blocked

func build_plan(plan: PCGBuildingPlan, catalog: PCGBuildingComponentCatalog) -> Dictionary:
	var errors := plan.validation_errors()
	for footprint in plan.footprints:
		if footprint != null:
			errors.append_array(catalog.binding_errors(footprint))
	if not errors.is_empty():
		return {"root": null, "errors": errors, "buildings": [], "stats": {}}
	var root := Node3D.new()
	root.name = "GeneratedBuildingPlan"
	var buildings: Array[Node3D] = []
	var component_count := 0
	var triangle_count := 0
	for footprint in plan.footprints:
		var result := build_building(footprint, plan.seed_for(footprint), catalog, plan.footprints,
			plan.facade_exclusions_for(footprint.id), plan, plan.connectors_for_building(footprint.id))
		if not result["errors"].is_empty():
			root.free()
			return {"root": null, "errors": result["errors"], "buildings": [], "stats": {}}
		var building: Node3D = result["root"]
		root.add_child(building)
		buildings.append(building)
		component_count += int(building.get_meta("component_count"))
		triangle_count += int(building.get_meta("triangle_count"))
	return {
		"root": root,
		"errors": PackedStringArray(),
		"buildings": buildings,
		"stats": {
			"buildings": buildings.size(),
			"components": component_count,
			"triangles": triangle_count,
			"digest": PCGCanonicalSerializer.hash_document(plan.semantic_data()),
		},
	}

func build_building(footprint: PCGBuildingFootprint, master_seed: String,
			catalog: PCGBuildingComponentCatalog, obstacles: Array = [],
			facade_exclusions: Array = [], terrain: PCGBuildingPlan = null,
			connectors: Array = []) -> Dictionary:
	footprint.resolve_attic_ports(connectors)
	if footprint.is_fused():
		return _build_fused(footprint, master_seed, catalog, obstacles, terrain, connectors)
	return _build_single(footprint, master_seed, catalog, obstacles, facade_exclusions, terrain, connectors)

func _build_fused(footprint: PCGBuildingFootprint, master_seed: String,
			catalog: PCGBuildingComponentCatalog, obstacles: Array,
			terrain: PCGBuildingPlan, connectors: Array = []) -> Dictionary:
	var errors := footprint.validation_errors()
	for section in footprint.fused_sections:
		errors.append_array(catalog.binding_errors(section))
	if not errors.is_empty():
		return {"root": null, "errors": errors}
	var root := Node3D.new()
	root.name = "Building_%s" % footprint.id
	root.set_meta("footprint_id", footprint.id)
	footprint.ground_elevation = _base_elevation(footprint.normalized_polygon(), terrain)
	root.set_meta("base_elevation", footprint.ground_elevation)
	root.set_meta("fused_section_count", footprint.fused_sections.size())
	var sections_root := Node3D.new()
	sections_root.name = "Sections"
	root.add_child(sections_root)
	var source_obstacles: Array = []
	for obstacle in obstacles:
		if obstacle != null and obstacle.id != footprint.id:
			source_obstacles.append(obstacle)
	source_obstacles.append_array(footprint.fused_sections)
	var component_count := 0
	var triangle_count := 0
	var wall_panel_count := 0
	var rejected := 0
	var open_windows := 0
	var all_panels_fused := true
	for section in footprint.fused_sections:
		section.ground_elevation = _base_elevation(section.normalized_polygon(),terrain)
	var grouped := Roof.combined(footprint)
	for section in footprint.fused_sections:
		var ports := InteriorGenerator.new().shared_passages(section,footprint.fused_sections)
		var local_ports := []
		var exclusions := []
		for connector in connectors:
			var local = connector.on_wing(footprint,section)
			if local:
				local_ports.append(local)
				exclusions.append(local.exclusion(section))
		exclusions.append_array(preload("res://scripts/building/wall_attach.gd").exclusions(section))
		var result := _build_single(section, master_seed, catalog, source_obstacles, exclusions, terrain, local_ports, false,ports,grouped)
		if not result["errors"].is_empty():
			root.free()
			return {"root": null, "errors": result["errors"]}
		var section_root: Node3D = result["root"]
		sections_root.add_child(section_root)
		component_count += int(section_root.get_meta("component_count"))
		triangle_count += int(section_root.get_meta("triangle_count"))
		wall_panel_count += int(section_root.get_meta("wall_panel_count"))
		rejected += int(section_root.get_meta("rejected_decorations"))
		open_windows += int(section_root.get_meta("open_window_count", 0))
		all_panels_fused = all_panels_fused and bool(section_root.get_meta("wall_panel_fused"))
	if grouped:
		var first = footprint.fused_sections[0]
		triangle_count += Roof.build(root,footprint.normalized_polygon(),first.roof,first.ground_elevation+first.height())
	var interior := InteriorGenerator.new().build(footprint.fused_sections)
	root.add_child(interior["root"])
	triangle_count += int(interior["triangle_count"])
	root.set_meta("component_count", component_count)
	root.set_meta("triangle_count", triangle_count)
	root.set_meta("wall_panel_count", wall_panel_count)
	root.set_meta("wall_panel_fused", all_panels_fused)
	root.set_meta("rejected_decorations", rejected)
	root.set_meta("open_window_count", open_windows)
	root.set_meta("floor_connection_count", interior["connections"])
	root.set_meta("semantic_digest", PCGCanonicalSerializer.hash_document({
		"building": footprint.semantic_data(),
		"terrain": [terrain.terrain_slope.x, terrain.terrain_slope.y] if terrain != null else [0.0, 0.0],
		"exclusions": [],
		"connectors": [],
	}))
	if terrain!=null and terrain.get_footprint(footprint.id)==footprint:
		root.set_meta("semantic_digest", PCGCanonicalSerializer.hash_document(terrain.facade_signature_for(footprint.id)))
	return {"root": root, "errors": PackedStringArray()}

func _build_single(footprint: PCGBuildingFootprint, master_seed: String,
			catalog: PCGBuildingComponentCatalog, obstacles: Array = [],
			facade_exclusions: Array = [], terrain: PCGBuildingPlan = null,
			connectors: Array = [], include_interior: bool = true, shared_ports: Array = [], grouped := false) -> Dictionary:
	var errors := footprint.validation_errors()
	errors.append_array(catalog.binding_errors(footprint))
	if not errors.is_empty():
		return {"root": null, "errors": errors}
	var polygon := footprint.normalized_polygon()
	var height := footprint.height()
	var pitched := Roof.pitched(footprint.roof)
	_queries = []
	var base_elevation := _base_elevation(polygon, terrain)
	footprint.ground_elevation = base_elevation
	var root := Node3D.new()
	root.name = "Building_%s" % footprint.id
	root.position.y = base_elevation
	root.set_meta("footprint_id", footprint.id)
	root.set_meta("base_elevation", base_elevation)
	if terrain != null and not terrain.terrain_slope.is_zero_approx():
		var foundation := MeshInstance3D.new()
		foundation.name = "SlopeFoundation"
		foundation.mesh = MeshFactory.foundation(polygon, terrain, base_elevation)
		foundation.material_override = preload("res://addons/pcg_shared/pcg_material_access.gd").library().solid(&"building/foundation", Color("675f52"), 0.94)
		root.add_child(foundation)
	var wall_material: Material = preload("res://addons/pcg_shared/pcg_material_access.gd").library().solid(
		footprint.wall_material_id, footprint.wall_color, 0.88, 0.0, &"preserve", 1.0
	)
	const Mount = preload("res://scripts/building/facade_mount.gd")
	var passage_openings := _facade_openings(footprint, polygon, height, connectors, terrain)
	passage_openings.append_array(shared_ports)
	var manual := []
	for item in footprint.mounts:
		var opening := Mount.hole(item,footprint.floor_height)
		for port in passage_openings:
			if Mount.conflict(opening,port):
				root.free()
				return {"root":null,"errors":PackedStringArray(["手动门窗与廊桥或分区通道冲突"])}
		manual.append(opening)
	for port in shared_ports:
		if port.get("overlap",false):
			continue
		var e: int = port.edge_index
		var span := polygon[e].distance_to(polygon[(e+1)%polygon.size()])
		for level in footprint.floors:
			facade_exclusions.append({"edge_index":e,"floor":level,"t0":port.s0/span,"t1":port.s1/span})
	var body: MeshInstance3D = null
	if footprint.wall_panels_fused:
		body = MeshInstance3D.new()
		body.name = "DerivedSolid"
		body.material_override = wall_material
		body.set_meta("footprint_id", footprint.id)
		root.add_child(body)
	var components := Node3D.new()
	components.name = "StandardComponents"
	root.add_child(components)
	var custom := Node3D.new()
	custom.name = "CustomAttachments"
	root.add_child(custom)
	for item in footprint.custom_attachments:
		var definition := catalog.get_definition(StringName(item.component_id))
		if definition==null:
			continue
		var transform := preload("res://scripts/building/wall_attach.gd").facade_transform(footprint,item)
		# Rails and canopies can extend beyond, or stop short of, the nominal frame.
		var bounds := definition.get_mesh().get_aabb()
		var component_scale := Vector3(float(item.width)/definition.size.x,float(item.height)/bounds.size.y,1.)
		transform.origin.y -= bounds.get_center().y*component_scale.y
		_add_component(custom,definition,transform,component_scale,footprint.id)
		var visual := custom.get_child(custom.get_child_count()-1)
		visual.set_meta("attachment_id",item.id)
		visual.set_meta("mounted_size",Vector3(item.width,item.height,definition.size.z))
	root.set_meta("custom_attachment_count",custom.get_child_count())
	var window := catalog.get_definition(footprint.window_component_id)
	var door := catalog.get_definition(footprint.double_door_component_id) if footprint.use_double_entrance else catalog.get_definition(footprint.door_component_id)
	var parapet := catalog.get_definition(footprint.parapet_component_id)
	var corner := catalog.get_definition(footprint.corner_component_id)
	var roof := catalog.get_definition(footprint.roof_component_id)
	var roof_drying := catalog.get_definition(footprint.roof_drying_component_id)
	var hangar := Mount.Hangar.active(footprint)
	var industrial := industrial_hangar(footprint)
	var window_rules := footprint.resolved_decoration_rules()
	if industrial:
		window_rules = window_rules.filter(func(rule): return allowed_on_hangar(catalog.get_definition(rule.component_id)))
	var entrance := _choose_entrance(polygon, door, window, footprint.id, obstacles, base_elevation)
	var occupied: Array[Dictionary] = []
	var placed_openings: Array[Dictionary] = []
	if entrance.has("bounds"):
		occupied.append({"bounds": entrance["bounds"], "host_id": &"entrance"})
	var diagnostics := {"rejected": 0}
	var count := 0
	for point in polygon:
		if not PCGBuildingFootprint.Contour.is_corner(footprint,point):
			continue
		count += _add_component(components, corner,
			Transform3D(Basis.IDENTITY, Vector3(point.x, height * 0.5, point.y)),
			Vector3(1.0, height / corner.size.y, 1.0), footprint.id)
	for edge_index in polygon.size():
		var a := polygon[edge_index]
		var b := polygon[(edge_index + 1) % polygon.size()]
		var edge := b - a
		var length := edge.length()
		if not pitched:
			count += _add_component(components, parapet,
				_facade_transform(a, b, 0.5, height + parapet.size.y * 0.42),
				Vector3(length / parapet.size.x, 1.0, 1.0), footprint.id)
		var spacing := maxf(window.size.x * 1.75, 1.25)
		var blocked := _blocked_intervals(facade_exclusions, edge_index, length)
		for floor_index in footprint.floors:
			var intervals: Array = [[0.0, 1.0]]
			if not blocked.is_empty():
				intervals = _free_intervals(blocked, floor_index, spacing / length)
			var door_slot := {}
			if floor_index == 0 and edge_index == entrance.get("edge", -1):
				door_slot = {"interval": 0, "bay": entrance.get("bay", -1)} if blocked.is_empty() \
					else _door_slot(intervals, length, spacing)
			for slot in _facade_bays(intervals, length, spacing):
				var interval_index: int = slot["interval"]
				var bay: int = slot["bay"]
				var t: float = slot["t"]
				var slot_id := StringName("window_%d_%d_%d_%d" % [edge_index, floor_index, interval_index, bay])
				var is_door: bool = floor_index == 0 and edge_index == entrance.get("edge", -1) \
					and door_slot.get("interval", -1) == interval_index \
					and door_slot.get("bay", -1) == bay
				var definition := door if is_door else window
				var scale_factor := minf(1.0, footprint.floor_height * (0.9 if is_door else 0.62) / definition.size.y)
				var center_y := definition.size.y * scale_factor * 0.5 + 0.06 if is_door else (
					float(floor_index) * footprint.floor_height + footprint.floor_height * 0.56
				)
				var transform := _facade_transform(a, b, t, center_y)
				if is_door:
					count += _add_component(components, definition, transform,
						Vector3.ONE * scale_factor, footprint.id)
					var door_s := _edge_s(a, b, transform.origin)
					placed_openings.append({
						"edge_index": edge_index, "kind": &"door",
						"s0": door_s - definition.size.x * scale_factor * 0.5,
						"s1": door_s + definition.size.x * scale_factor * 0.5,
						"y0": center_y - definition.size.y * scale_factor * 0.5,
						"y1": center_y + definition.size.y * scale_factor * 0.5,
					})
					continue
				var placed := _add_facade_component(components, definition, transform,
					Vector3.ONE * scale_factor, footprint.id, base_elevation, polygon, edge_index, t,
					obstacles, occupied, slot_id, &"", diagnostics)
				if placed == 0:
					continue
				count += placed
				var is_open := (edge_index * 7 + floor_index * 3 + bay + footprint.seed) % 4 == 0
				if is_open:
					var visual := components.get_child(components.get_child_count() - 1) as MeshInstance3D
					visual.mesh = MeshFactory.open_window(definition.size, definition.frame_width)
					visual.set_meta("window_open", true)
					diagnostics["open_windows"] = int(diagnostics.get("open_windows", 0)) + 1
				var window_s := _edge_s(a, b, transform.origin)
				placed_openings.append({
					"edge_index": edge_index, "kind": &"window",
					"s0": window_s - definition.size.x * scale_factor * 0.5,
					"s1": window_s + definition.size.x * scale_factor * 0.5,
					"y0": center_y - definition.size.y * scale_factor * 0.5,
					"y1": center_y + definition.size.y * scale_factor * 0.5,
					"open": is_open, "depth": InteriorGenerator.WALL_THICKNESS,
				})
				count += _place_window_decorations(footprint, window_rules, industrial, master_seed, catalog, a, b,
					edge_index, floor_index, bay, t, center_y, window, scale_factor, components,
					obstacles, occupied, slot_id, entrance, base_elevation, diagnostics)
	# 连廊门套由廊桥组件在桥端生成（见 skybridge_generator._append_portal），建筑侧只裁切门洞。
	if not pitched:
		var roof_point := _roof_anchor(polygon)
		var roof_transform := Transform3D(Basis.IDENTITY, Vector3(roof_point.x, height + roof.size.y * 0.5, roof_point.y))
		count += _add_component(components, roof, roof_transform, Vector3.ONE, footprint.id)
		occupied.append({"bounds": _component_bounds(roof, roof_transform, Vector3.ONE, base_elevation), "host_id": &"roof_hatch"})
		if not industrial:
			var drying_transform := _roof_drying_transform(polygon, roof_drying, parapet, roof_point, height, occupied, base_elevation)
			if not drying_transform.is_empty():
				count += _add_component(components, roof_drying, drying_transform["transform"], Vector3.ONE, footprint.id)
			else:
				diagnostics["rejected"] += 1
	# Keep original slot identities across fusion/separation. Suppress only
	# decorations crossing a newly opened interior passage, without rerolling.
	for port in shared_ports+manual:
		if not port.get("overlap",false):
			continue
		var edge: int = port.edge_index
		var inverse := _facade_transform(polygon[edge],polygon[(edge+1)%polygon.size()],0,0).affine_inverse()
		var clearance := AABB(Vector3(-port.s1,port.y0,-.25),Vector3(port.s1-port.s0,port.y1-port.y0,.75))
		for component in components.get_children():
			if component.visible and clearance.intersects((inverse*component.transform)*component.mesh.get_aabb()):
				component.hide()
				component.set_meta("occluded_by_passage",true)
				count -= 1
				if component.has_meta("window_open"):
					diagnostics.open_windows -= 1
		for i in range(placed_openings.size()-1,-1,-1):
			var hole := placed_openings[i]
			if hole.edge_index==edge and hole.s1>port.s0 and hole.s0<port.s1 and hole.y1>port.y0 and hole.y0<port.y1:
				placed_openings.remove_at(i)
	for i in footprint.mounts.size():
		var m:Dictionary = footprint.mounts[i]
		var definition := catalog.get_definition(m.kind)
		if not definition:
			root.free()
			return {"root":null,"errors":PackedStringArray(["找不到门窗组件"])}
		var size := Vector3(m.width*.001,m.height*.001,definition.size.z)
		var tf := Mount.transform_for(polygon,m,0.,footprint.floor_height)
		count += _add_component(components,definition,tf,size/definition.size,footprint.id)
		var node := components.get_child(-1) as MeshInstance3D
		if m.kind=="hangar_door_basic":
			node.transform = tf
			node.mesh = MeshFactory.hangar(size,m.opened)
			if not m.opened:
				node.set_surface_override_material(2,preload("res://addons/pcg_shared/pcg_material_access.gd").library().solid(&"building/hangar/mark",Color("ffad44"),.62))
		node.set_meta("mount_index",i)
		node.set_meta("mounted_size",size)
		node.create_trimesh_collision()
		placed_openings.append(manual[i])
	var body_openings := passage_openings.duplicate()
	for opening in placed_openings:
		if bool(opening.get("open", false)):
			body_openings.append(opening)
	var shell := MeshFactory.thick_shell(polygon, height, InteriorGenerator.WALL_THICKNESS, body_openings)
	if not shell["errors"].is_empty():
		root.free()
		return {"root": null, "errors": shell["errors"]}
	var wall_body := StaticBody3D.new()
	wall_body.name = "WallCollision"
	var shape := CollisionShape3D.new()
	shape.shape = shell.combined.create_trimesh_shape()
	wall_body.add_child(shape)
	root.add_child(wall_body)
	if body != null:
		body.mesh = shell["combined"]
		body.visible = false
		body.set_meta("wall_shell", true)
		body.set_meta("wall_thickness", InteriorGenerator.WALL_THICKNESS)
	var inner_material: Material = preload("res://addons/pcg_shared/pcg_material_access.gd").library().solid(
		StringName("%s/interior" % footprint.wall_material_id), footprint.wall_color.darkened(0.16), 0.92)
	for part in [
		{"name": "OuterWalls", "role": &"exterior", "mesh": shell["outer"], "material": wall_material},
		{"name": "InnerWalls", "role": &"interior", "mesh": shell["inner"], "material": inner_material},
		{"name": "WallRevealsAndCaps", "role": &"reveal", "mesh": shell["details"], "material": wall_material},
	]:
		if part.role == &"exterior" and body == null:
			continue
		var visual := MeshInstance3D.new()
		visual.name = part["name"]
		visual.mesh = part["mesh"]
		visual.material_override = part["material"]
		visual.set_meta("wall_role", part["role"])
		visual.set_meta("wall_thickness", InteriorGenerator.WALL_THICKNESS)
		root.add_child(visual)
	var shell_caps := MeshInstance3D.new()
	shell_caps.name = "BuildingCaps" if body != null else "WallCaps"
	var ceiling := Roof.space(footprint.roof)=="closed" and not (pitched and hangar)
	shell_caps.mesh = MeshFactory.caps(polygon,height,passage_openings,ceiling)
	var cap_material := wall_material.duplicate() as StandardMaterial3D
	cap_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	shell_caps.material_override = cap_material
	shell_caps.set_meta("wall_role", &"building_caps")
	root.add_child(shell_caps)
	var cap_shape := CollisionShape3D.new()
	var horizontal := shell_caps.mesh.create_trimesh_shape()
	horizontal.backface_collision = true
	cap_shape.shape = horizontal
	wall_body.add_child(cap_shape)
	root.set_meta("shell_cap_triangles", MeshBuildUtil.triangle_count(shell_caps.mesh))
	root.set_meta("open_window_count", int(diagnostics.get("open_windows", 0)))
	# 派生墙板布局：门窗开口来自上面实际放置成功的组件，passage 来自 connector 门洞；
	# 两种显示模式共用同一份布局数据，只影响墙面显示，不改变组件与廊桥。
	var layout_inputs: Array = []
	for opening in passage_openings:
		var entry: Dictionary = opening.duplicate()
		entry["kind"] = &"passage"
		layout_inputs.append(entry)
	layout_inputs.append_array(placed_openings)
	var layout := PCGWallPanelLayout.build(String(footprint.id), polygon, footprint.floors,
		footprint.floor_height, footprint.wall_panel_width, layout_inputs)
	if not layout["errors"].is_empty():
		root.free()
		return {"root": null, "errors": layout["errors"]}
	if not footprint.handles.is_empty():
		layout.panels = layout.panels.filter(func(panel):
			return panel.panel_kind!=&"corner" or PCGBuildingFootprint.Contour.is_corner(footprint,panel.center))
	root.set_meta("derived_panels", layout["panels"])
	root.set_meta("wall_panel_count", layout["panels"].size())
	root.set_meta("wall_panel_fused", footprint.wall_panels_fused)
	root.set_meta("wall_panel_summary", PCGWallPanelLayout.kind_summary(layout["panels"]))
	var wall_panels_node: Node3D = null
	root.set_meta("facade_queries",_queries)
	root.set_meta("component_count", count)
	var wall_triangles := int(root.get_meta("shell_cap_triangles"))
	if body == null:
		wall_panels_node = _build_wall_panels(footprint, polygon, layout["panels"], wall_material, body_openings)
		root.add_child(wall_panels_node)
		wall_triangles += _mesh_instance_triangles(wall_panels_node)
		wall_triangles += MeshBuildUtil.triangle_count(shell.inner) + MeshBuildUtil.triangle_count(shell.details)
	else:
		wall_triangles += MeshBuildUtil.triangle_count(body.mesh)
	if pitched and not grouped:
		var added := Roof.build(root,polygon,footprint.roof,height)
		if added==0:
			root.free()
			return {"root":null,"errors":PackedStringArray(["屋面裁切失败"])}
		wall_triangles += added
	var interior_triangles := 0
	if include_interior:
		var interior := InteriorGenerator.new().build([footprint])
		interior.root.position.y = -base_elevation
		root.add_child(interior["root"])
		interior_triangles = int(interior["triangle_count"])
		root.set_meta("floor_connection_count", 0)
	root.set_meta("triangle_count", wall_triangles + _component_triangles(components) + _component_triangles(custom) + interior_triangles)
	# 与 PCGBuildingPlan.facade_signature_for 保持一致：增量重建的脏检查才能识别避让区变化。
	var connector_data: Array = []
	for connector in connectors:
		if connector != null:
			connector_data.append(connector.semantic_data())
	root.set_meta("semantic_digest", PCGCanonicalSerializer.hash_document({
		"building": footprint.semantic_data(),
		"terrain": [terrain.terrain_slope.x, terrain.terrain_slope.y] if terrain != null else [0.0, 0.0],
		"exclusions": facade_exclusions,
		"connectors": connector_data,
	}))
	root.set_meta("rejected_decorations", diagnostics["rejected"])
	return {"root": root, "errors": PackedStringArray(), "panels": layout["panels"]}

static func industrial_hangar(footprint: PCGBuildingFootprint) -> bool:
	return footprint.interior_design.get("use")=="warehouse" and preload("res://scripts/building/hangar_space.gd").active(footprint)

static func allowed_on_hangar(definition: Definition) -> bool:
	return definition != null and definition.role == Definition.Role.AIR_CONDITIONER

func _place_window_decorations(footprint: PCGBuildingFootprint, window_rules: Array, industrial: bool, master_seed: String,
			catalog: PCGBuildingComponentCatalog, a: Vector2, b: Vector2, edge_index: int,
			floor_index: int, bay: int, t: float, center_y: float,
			window: PCGBuildingComponentDefinition, window_scale: float, components: Node3D,
			obstacles: Array, occupied: Array[Dictionary], slot_id: StringName,
			entrance: Dictionary, base_elevation: float, diagnostics: Dictionary) -> int:
	var count := 0
	for rule in window_rules:
		if not rule.enabled or rule.probability <= 0.0 or not rule.allows_floor(floor_index):
			continue
		var definition := catalog.get_definition(rule.component_id)
		if definition == null or not definition.is_window_decoration():
			continue
		var forced: bool = rule.force_first_upper and rule.probability > 0.0 and floor_index == 1 \
			and edge_index == entrance.get("edge", -2) and bay == 0
		# Keep existing non-hangar layouts. Only recognized scope keys affect the seed.
		var scope := {"building":footprint.id, "purpose":&"facade_deco"}
		if industrial:
			scope.purpose = &"appearance"
			scope.assembly = "%s/%s" % [definition.id,slot_id]
		var random := PCGDeterministicRng.create_stream(master_seed,scope)
		if not forced and random.randf() > rule.probability:
			continue
		var anchor_y := center_y
		match definition.mount_anchor:
			Definition.MountAnchor.WINDOW_TOP:
				anchor_y = center_y + window.size.y * window_scale * 0.5 + definition.size.y * 0.5 + 0.22
			Definition.MountAnchor.WINDOW_SILL:
				anchor_y = center_y - window.size.y * window_scale * 0.5 + definition.size.y * 0.35
			Definition.MountAnchor.WINDOW_LOWER_QUARTER:
				anchor_y = center_y - window.size.y * window_scale * 0.25
			Definition.MountAnchor.WINDOW_BOTTOM_FRAME:
				anchor_y = center_y - window.size.y * window_scale * 0.5
		var transform := _facade_transform(a, b, t, anchor_y)
		transform.origin += transform.basis * definition.mount_offset
		count += _add_decoration(components, definition, transform, Vector3.ONE, footprint.id,
			base_elevation, footprint.normalized_polygon(), edge_index, t, obstacles, occupied, slot_id,
			diagnostics)
	return count

# 结合点在立面上占用的边内区间；exclusions 元素为 connector.exclusion() 的结果。
const DOORWAY_DEPTH := 0.45
const DOORWAY_MARGIN := 0.15
# 角部墙板对应的角柱语义占位尺寸（与标准角柱同为贴柱显示，不是可发布的封闭资产）。
const CORNER_PANEL_SIZE := 0.16

# 结合点 → 主体挤出的门洞参数（内凹洞道，裁切楼面主体）。
func _facade_openings(footprint: PCGBuildingFootprint, polygon: PackedVector2Array,
			height: float, connectors: Array, plan: PCGBuildingPlan = null) -> Array:
	var result: Array = []
	for connector in connectors:
		var opening := _connector_opening(connector, footprint, polygon, height, plan)
		if not opening.is_empty():
			result.append(opening)
	return result

func _connector_opening(connector, footprint: PCGBuildingFootprint,
			polygon: PackedVector2Array, height: float, plan: PCGBuildingPlan = null) -> Dictionary:
	if connector == null or polygon.size() < 3:
		return {}
	var index := clampi(connector.edge_index, 0, polygon.size() - 1)
	var a: Vector2 = polygon[index]
	var b: Vector2 = polygon[(index + 1) % polygon.size()]
	var length := maxf(a.distance_to(b), 0.001)
	var y0 := clampf(float(connector.floor) * footprint.floor_height, 0.0, height)
	# 门洞跟随廊桥截面：宽高取结合点与已连接桥截面的较大值。
	var opening_width := float(connector.width)
	var opening_height := float(connector.height)
	if plan != null:
		for bridge in plan.skybridges:
			if bridge != null and (bridge.connector_a == connector.id or bridge.connector_b == connector.id):
				opening_width = maxf(opening_width, bridge.width)
				opening_height = maxf(opening_height, bridge.height)
	var y1 := clampf(y0 + opening_height, 0.0, height)
	var half := minf(opening_width * 0.5 + DOORWAY_MARGIN, length * 0.5 - 0.05)
	if y1 - y0 < 0.3 or half <= 0.05:
		return {}
	var center := clampf(float(connector.edge_t), 0.0, 1.0) * length
	return {
		"edge_index": index,
		"s0": maxf(center - half, 0.0),
		"s1": minf(center + half, length),
		"y0": y0,
		"y1": y1,
		"depth": DOORWAY_DEPTH,
	}

func _blocked_intervals(exclusions: Array, edge_index: int, edge_length: float) -> Array:
	var cuts: Array = []
	for exclusion in exclusions:
		if exclusion.get("edge_index", -1) != edge_index:
			continue
		var t0 := clampf(float(exclusion.get("t0", 0.0)), 0.0, 1.0)
		var t1 := clampf(float(exclusion.get("t1", 0.0)), 0.0, 1.0)
		if t1 > t0:
			cuts.append({"t0": t0, "t1": t1, "floor": int(exclusion.get("floor", -1))})
	cuts.sort_custom(func(a, b): return a["t0"] < b["t0"])
	var merged: Array = []
	for cut in cuts:
		if not merged.is_empty() and cut["floor"] == merged[-1]["floor"] \
				and cut["t0"] <= merged[-1]["t1"] + 0.001:
			merged[-1]["t1"] = maxf(merged[-1]["t1"], cut["t1"])
		else:
			merged.append(cut.duplicate())
	return merged

# 某楼层上避开结合点后的自由区间；过窄的残段直接丢弃，避免碎窗。
func _free_intervals(blocked: Array, floor_index: int, min_width: float) -> Array:
	var intervals: Array = [[0.0, 1.0]]
	for cut in blocked:
		if int(cut["floor"]) != floor_index:
			continue
		var next: Array = []
		for interval in intervals:
			if cut["t1"] <= interval[0] or cut["t0"] >= interval[1]:
				next.append(interval)
				continue
			if cut["t0"] > interval[0] + min_width:
				next.append([interval[0], cut["t0"]])
			if cut["t1"] < interval[1] - min_width:
				next.append([cut["t1"], interval[1]])
		intervals = next
	return intervals

# 立面开间推导：入口选择与窗口/门排布共用同一套 bay 索引与 t 计算，
# 保证门一定落在真实开间中心，而不是另一套间距公式算出的位置。
func _facade_bays(intervals: Array, edge_length: float, spacing: float) -> Array:
	var result: Array = []
	for interval_index in intervals.size():
		var span: float = intervals[interval_index][1] - intervals[interval_index][0]
		var bays := int(floor(span * edge_length / spacing))
		for bay in bays:
			result.append({
				"interval": interval_index,
				"bay": bay,
				"t": intervals[interval_index][0] + (float(bay) + 0.5) / float(bays) * span,
			})
	return result

# 入口被结合点遮挡时，改放到含原中点的区间；否则放最大区间的中间开间。
func _door_slot(intervals: Array, edge_length: float, spacing: float) -> Dictionary:
	if intervals.is_empty():
		return {}
	var chosen := 0
	for index in intervals.size():
		if intervals[index][0] <= 0.5 and intervals[index][1] >= 0.5:
			chosen = index
			break
		if intervals[index][1] - intervals[index][0] > intervals[chosen][1] - intervals[chosen][0]:
			chosen = index
	var span: float = intervals[chosen][1] - intervals[chosen][0]
	var bays := maxi(1, int(floor(span * edge_length / spacing)))
	return {"interval": chosen, "bay": bays / 2}

func _choose_entrance(polygon: PackedVector2Array, door: PCGBuildingComponentDefinition,
			window: PCGBuildingComponentDefinition, building_id: StringName,
			obstacles: Array, base_elevation: float) -> Dictionary:
	var best: Dictionary = {}
	var best_length := 0.0
	var spacing := maxf(window.size.x * 1.75, 1.25)
	for edge_index in polygon.size():
		var a := polygon[edge_index]
		var b := polygon[(edge_index + 1) % polygon.size()]
		var length := a.distance_to(b)
		for slot in _facade_bays([[0.0, 1.0]], length, spacing):
			var t: float = slot["t"]
			var transform := _facade_transform(a, b, t, door.size.y * 0.5 + 0.06)
			var bounds := _component_bounds(door, transform, Vector3.ONE, base_elevation)
			if not _corner_clearance(polygon, edge_index, t, door):
				continue
			if _test_obstacle(bounds, building_id, obstacles):
				continue
			if length > best_length + 0.0001:
				best_length = length
				best = {"edge": edge_index, "bay": slot["bay"], "bounds": bounds}
	return best

func _add_decoration(parent: Node3D, definition: PCGBuildingComponentDefinition,
			transform: Transform3D, component_scale: Vector3, building_id: StringName,
			base_elevation: float, polygon: PackedVector2Array, edge_index: int, t: float,
			obstacles: Array, occupied: Array[Dictionary], slot_id: StringName,
			diagnostics: Dictionary) -> int:
	return _add_facade_component(parent, definition, transform, component_scale, building_id,
		base_elevation, polygon, edge_index, t, obstacles, occupied, slot_id, slot_id, diagnostics)

func _add_facade_component(parent: Node3D, definition: PCGBuildingComponentDefinition,
			transform: Transform3D, component_scale: Vector3, building_id: StringName,
			base_elevation: float, polygon: PackedVector2Array, edge_index: int, t: float,
			obstacles: Array, occupied: Array[Dictionary], slot_id: StringName, host_id: StringName,
			diagnostics: Dictionary) -> int:
	if not _corner_clearance(polygon, edge_index, t, definition):
		diagnostics["rejected"] += 1
		return 0
	var bounds := _component_bounds(definition, transform, component_scale, base_elevation)
	var padded := bounds.grow(0.035)
	for record in occupied:
		if not host_id.is_empty() and record["host_id"] == host_id:
			continue
		if padded.intersects(record["bounds"]):
			diagnostics["rejected"] += 1
			return 0
	if _test_obstacle(bounds, building_id, obstacles):
		diagnostics["rejected"] += 1
		return 0
	var placed := _add_component(parent, definition, transform, component_scale, building_id)
	if placed > 0:
		occupied.append({"bounds": bounds, "host_id": slot_id})
		parent.get_child(parent.get_child_count() - 1).set_meta("host_window_id", host_id)
		parent.get_child(parent.get_child_count() - 1).set_meta("slot_id", slot_id)
	return placed

func _corner_clearance(polygon: PackedVector2Array, edge_index: int, t: float,
			definition: PCGBuildingComponentDefinition) -> bool:
	var length := polygon[edge_index].distance_to(polygon[(edge_index + 1) % polygon.size()])
	var margin := definition.size.x * 0.5 + 0.12
	var start_margin := margin + (definition.size.z if _is_concave(polygon, edge_index) else 0.0)
	var end_margin := margin + (definition.size.z if _is_concave(polygon, (edge_index + 1) % polygon.size()) else 0.0)
	return t * length >= start_margin and (1.0 - t) * length >= end_margin

func _is_concave(polygon: PackedVector2Array, vertex: int) -> bool:
	var count := polygon.size()
	var previous := polygon[(vertex - 1 + count) % count]
	var current := polygon[vertex]
	var next := polygon[(vertex + 1) % count]
	return (current - previous).cross(next - current) < -0.0001

func _component_bounds(definition: PCGBuildingComponentDefinition,
			transform: Transform3D, component_scale: Vector3,
			base_elevation: float = 0.0) -> AABB:
	var local := definition.get_mesh().get_aabb()
	var world := Transform3D(transform.basis * Basis.from_scale(component_scale), transform.origin)
	var first := true
	var result := AABB()
	for x in [local.position.x, local.end.x]:
		for y in [local.position.y, local.end.y]:
			for z in [local.position.z, local.end.z]:
				var point := world * Vector3(x, y, z)
				if first:
					result = AABB(point, Vector3.ZERO)
					first = false
				else:
					result = result.expand(point)
	result.position.y += base_elevation
	return result

func _hits_obstacles(bounds: AABB, building_id: StringName, obstacles: Array) -> bool:
	for obstacle in obstacles:
		if obstacle == null or obstacle.id == building_id:
			continue
		if bounds.position.y > obstacle.ground_elevation + obstacle.height() or bounds.end.y < obstacle.ground_elevation:
			continue
		var rect := PackedVector2Array([
			Vector2(bounds.position.x, bounds.position.z), Vector2(bounds.end.x, bounds.position.z),
			Vector2(bounds.end.x, bounds.end.z), Vector2(bounds.position.x, bounds.end.z),
		])
		for part in Geometry2D.intersect_polygons(rect, obstacle.normalized_polygon()):
			if absf(PCGBuildingFootprint.signed_area(part)) > 0.001:
				return true
	return false

func _add_component(parent: Node3D, definition: PCGBuildingComponentDefinition,
			transform: Transform3D, component_scale: Vector3, building_id: StringName) -> int:
	var visual := MeshInstance3D.new()
	visual.name = "%s_%d" % [definition.id, parent.get_child_count()]
	visual.mesh = definition.get_mesh()
	visual.transform = Transform3D(transform.basis * Basis.from_scale(component_scale), transform.origin)
	visual.set_meta("component_id", definition.id)
	visual.set_meta("component_role", definition.role)
	visual.set_meta("building_id", building_id)
	for surface in visual.mesh.get_surface_count():
		var accent := surface == 1
		var material_id := definition.accent_material_id if accent else definition.material_id
		var color := definition.accent_color if accent else definition.color
		visual.set_surface_override_material(surface, preload("res://addons/pcg_shared/pcg_material_access.gd").library().solid(
			material_id, color, 0.24 if accent else 0.82
		))
	parent.add_child(visual)
	return 1

func _facade_transform(a: Vector2, b: Vector2, t: float, y: float) -> Transform3D:
	var edge := b - a
	var outward := Vector3(edge.y, 0.0, -edge.x).normalized()
	var right := Vector3.UP.cross(outward).normalized()
	var point := a.lerp(b, t)
	return Transform3D(Basis(right, Vector3.UP, outward), Vector3(point.x, y, point.y) + outward * 0.025)

func _base_elevation(polygon: PackedVector2Array, terrain: PCGBuildingPlan) -> float:
	if terrain == null or terrain.terrain_slope.is_zero_approx():
		return 0.0
	var highest := -INF
	for point in polygon:
		highest = maxf(highest, terrain.terrain_height_at(point))
	return highest + 0.04

func _roof_drying_transform(polygon: PackedVector2Array, definition: PCGBuildingComponentDefinition,
			parapet: PCGBuildingComponentDefinition, roof_point: Vector2, height: float,
			occupied: Array[Dictionary], base_elevation: float) -> Dictionary:
	var usable_parts := Geometry2D.offset_polygon(polygon, -(parapet.size.z * 0.5 + 0.12), Geometry2D.JOIN_MITER)
	if usable_parts.is_empty():
		return {}
	var best := Transform3D()
	var best_score := -INF
	for rotation in [0.0, PI * 0.5]:
		var basis := Basis(Vector3.UP, rotation)
		var local_bounds := _component_bounds(definition, Transform3D(basis, Vector3.ZERO), Vector3.ONE, base_elevation)
		# All candidates in this orientation have the same vertical range.
		# Keep every potential contact (including tall facade decorations).
		var y := height + definition.size.y * .5 + .06
		var band := _component_bounds(definition,Transform3D(basis,Vector3(0,y,0)),Vector3.ONE,base_elevation).grow(.04)
		var blockers: Array[AABB] = []
		for record in occupied:
			var box: AABB = record.bounds
			if box.position.y <= band.end.y and box.end.y >= band.position.y:
				blockers.append(box)
		for usable in usable_parts:
			var bounds := FootprintGeometryOps.polygon_bounds(usable)
			var anchors := [_roof_anchor(usable),roof_point]
			const GRID := Vector2(.45,.45)
			var nx := ceili(bounds.size.x / GRID.x)+1
			var ny := ceili(bounds.size.y / GRID.y)+1
			# Stream the original x-major grid, preserving equal-score tie order.
			for i in range(-2,nx*ny):
				var point:Vector2
				if i<0:
					point = anchors[i+2]
				else:
					@warning_ignore("integer_division")
					var ix := i / ny
					point = bounds.position + Vector2(minf(ix*GRID.x,bounds.size.x),minf((i%ny)*GRID.y,bounds.size.y))
				var score := point.distance_squared_to(roof_point)
				if score<=best_score: continue
				var rect := PackedVector2Array([
					point + Vector2(local_bounds.position.x, local_bounds.position.z),
					point + Vector2(local_bounds.end.x, local_bounds.position.z),
					point + Vector2(local_bounds.end.x, local_bounds.end.z),
					point + Vector2(local_bounds.position.x, local_bounds.end.z),
				])
				if not _rect_inside_polygon(rect, usable):
					continue
				var transform := Transform3D(basis, Vector3(point.x,y,point.y))
				var placement := _component_bounds(definition,transform,Vector3.ONE,base_elevation).grow(.04)
				var conflict := false
				for box in blockers:
					if placement.intersects(box):
						conflict = true
						break
				if not conflict:
					best_score = score
					best = transform
	if best_score == -INF:
		return {}
	return {"transform": best}

func _rect_inside_polygon(rect: PackedVector2Array, polygon: PackedVector2Array) -> bool:
	var rect_area := absf(PCGBuildingFootprint.signed_area(rect))
	if rect_area <= 0.001:
		return false
	var covered := 0.0
	for part in Geometry2D.intersect_polygons(rect, polygon):
		covered += absf(PCGBuildingFootprint.signed_area(part))
	return covered >= rect_area - 0.002

func _roof_anchor(polygon: PackedVector2Array) -> Vector2:
	var center := Vector2.ZERO
	for point in polygon:
		center += point
	center /= float(polygon.size())
	if Geometry2D.is_point_in_polygon(center, polygon):
		return center
	var triangles := Geometry2D.triangulate_polygon(polygon)
	if triangles.is_empty():
		return polygon[0]
	return (polygon[triangles[0]] + polygon[triangles[1]] + polygon[triangles[2]]) / 3.0

func _component_triangles(parent: Node3D) -> int:
	var count := 0
	for child in parent.get_children():
		if child is MeshInstance3D and child.mesh != null:
			count += MeshBuildUtil.triangle_count(child.mesh)
	return count

func _mesh_instance_triangles(node: Node) -> int:
	var count := 0
	for child in node.get_children():
		if child is MeshInstance3D and child.mesh != null:
			count += MeshBuildUtil.triangle_count(child.mesh)
		elif child is Node:
			count += _mesh_instance_triangles(child)
	return count

# 分片显示：按布局 slot 逐块生成墙面 MeshInstance（passage 板保留真实内凹洞道），
# 厘米级细缝只用于辨认预览边界；角部生成贴柱盒体，顶底盖板由调用方单独生成。
# 每块带 slot_id/panel_kind 等 metadata。
func _build_wall_panels(footprint: PCGBuildingFootprint, polygon: PackedVector2Array,
			panels: Array, material: Material, apertures: Array) -> Node3D:
	var node := Node3D.new()
	node.name = "WallPanels"
	var corner_mesh := MeshBuildUtil.boxes([{
		"size": Vector3(CORNER_PANEL_SIZE, footprint.floor_height, CORNER_PANEL_SIZE),
		"center": Vector3(0.0, footprint.floor_height * 0.5, 0.0),
	}])
	for panel in panels:
		var visual := MeshInstance3D.new()
		visual.material_override = material
		visual.set_meta("slot_id", panel["slot_id"])
		visual.set_meta("panel_kind", panel["panel_kind"])
		visual.set_meta("floor", panel["floor"])
		if String(panel["panel_kind"]) == "corner":
			visual.name = "Corner_v%d_f%d" % [panel["vertex_index"], panel["floor"]]
			visual.mesh = corner_mesh
			visual.set_meta("edge_index", -1)
			var center: Vector2 = panel["center"]
			visual.transform = Transform3D(Basis.IDENTITY, Vector3(center.x, panel["y0"], center.y)
				+ _vertex_outward(polygon, panel["vertex_index"]) * (CORNER_PANEL_SIZE * 0.5 - 0.02))
		else:
			var edge_index: int = panel["edge_index"]
			var a: Vector2 = polygon[edge_index]
			var b: Vector2 = polygon[(edge_index + 1) % polygon.size()]
			var edge := b - a
			var dir3 := Vector3(edge.x, 0.0, edge.y) / edge.length()
			var outward := Vector3(edge.y, 0.0, -edge.x).normalized()
			var panel_width := float(panel["s1"]) - float(panel["s0"])
			var panel_height := float(panel["y1"]) - float(panel["y0"])
			var gap := minf(0.01, minf(panel_width, panel_height) * 0.05)
			var origin := Vector3(a.x, panel["y0"], a.y) + dir3 * (float(panel["s0"]) + gap) \
				+ Vector3.UP * gap
			visual.name = "Panel_e%d_f%d_p%d" % [edge_index, panel["floor"], panel["panel_index"]]
			var local_openings: Array = []
			# A through opening can span several panel slots. Only the shared
			# shell owns the jambs, so a panel must never emit a back plate.
			var bounds := Rect2(panel.s0+gap,panel.y0+gap,panel_width-gap*2,panel_height-gap*2)
			for opening in apertures:
				if opening.edge_index != edge_index:
					continue
				var cut := bounds.intersection(Rect2(opening.s0,opening.y0,opening.s1-opening.s0,opening.y1-opening.y0))
				if cut.has_area():
					var offset := cut.position-bounds.position
					local_openings.append({"s0":offset.x,"s1":offset.x+cut.size.x,"y0":offset.y,"y1":offset.y+cut.size.y})
			visual.mesh = MeshFactory.wall_panel(bounds.size.x,bounds.size.y,local_openings,
				bounds.position,Vector2(edge.length(),footprint.height()),true)
			if visual.mesh == null:
				visual.free()
				continue
			visual.transform = Transform3D(Basis(Vector3.UP.cross(outward), Vector3.UP, outward), origin)
			visual.set_meta("edge_index", edge_index)
		node.add_child(visual)
	return node

func _vertex_outward(polygon: PackedVector2Array, vertex: int) -> Vector3:
	var count := polygon.size()
	var previous_edge := polygon[vertex] - polygon[(vertex - 1 + count) % count]
	var next_edge := polygon[(vertex + 1) % count] - polygon[vertex]
	var outward := Vector3(previous_edge.y, 0.0, -previous_edge.x).normalized() \
		+ Vector3(next_edge.y, 0.0, -next_edge.x).normalized()
	return outward.normalized() if outward.length() > 0.0001 else Vector3.FORWARD

func _edge_s(a: Vector2, b: Vector2, origin: Vector3) -> float:
	var edge := b - a
	var length := edge.length()
	if length <= 0.0001:
		return 0.0
	return clampf((Vector2(origin.x, origin.z) - a).dot(edge / length), 0.0, length)
