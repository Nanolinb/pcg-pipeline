@tool
class_name PCGBuildingFootprint
extends Resource

const Contour = preload("res://scripts/building/footprint_curve.gd")
const DecorationRule = preload("res://scripts/building/facade_decoration_rule.gd")
@export var mounts:Array = []
@export var roof: Dictionary = {}
@export var handles := PackedVector2Array()
@export var id: StringName = &""
@export var polygon := PackedVector2Array()
@export_range(1, 64, 1) var floors: int = 3
@export_range(2.0, 24.0, 0.05) var floor_height: float = 2.6
@export var seed: int = 1
@export var interior_design: Dictionary = {"use":"housing","stairs":[],"halls":[]}
@export var decoration_rules: Array = []
@export var custom_attachments: Array = []
@export var wall_color := Color("bca78c")
@export var wall_material_id: StringName = &"building/wall/default"
@export var window_component_id: StringName = &"window_basic"
@export var door_component_id: StringName = &"door_basic"
@export var parapet_component_id: StringName = &"parapet_basic"
@export var corner_component_id: StringName = &"corner_post_basic"
@export var awning_component_id: StringName = &"awning_basic"
@export var roof_component_id: StringName = &"roof_hatch_basic"
@export var roof_drying_component_id: StringName = &"roof_drying_rack_basic"
@export var balcony_component_id: StringName = &"balcony_basic"
@export var double_door_component_id: StringName = &"double_door_canopy_basic"
@export var use_double_entrance: bool = false
@export_range(0.4, 4.0, 0.05) var wall_panel_width: float = 1.75
@export var wall_panels_fused: bool = true
@export var fused_sections: Array = []
@export var fused_floor_offsets := PackedInt32Array()
@export var fused_min_floors: int = 1
@export var fused_uniform_floors: bool = false
var ground_elevation: float = 0.0

func normalized_polygon() -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in Contour.outline(self):
		if result.is_empty() or result[-1].distance_squared_to(point) > 0.000001:
			result.append(point)
	if result.size() > 1 and result[0].distance_squared_to(result[-1]) <= 0.000001:
		result.remove_at(result.size() - 1)
	if signed_area(result) < 0.0:
		result.reverse()
	return result

func is_fused() -> bool:
	return not fused_sections.is_empty()

func minimum_floors() -> int:
	return fused_min_floors if is_fused() else 1

func set_fused_floors(value: int) -> void:
	floors = maxi(value, minimum_floors())
	for index in fused_sections.size():
		fused_sections[index].floors = floors if fused_uniform_floors else floors - fused_floor_offsets[index]

func height() -> float:
	if not is_fused():
		return float(floors) * floor_height
	var highest := ground_elevation
	for section in fused_sections:
		highest = maxf(highest, section.ground_elevation + section.height())
	return highest - ground_elevation

# Derived from the current plan. Never serialize bridge geometry in the building.
var attic_ports := []

func resolve_attic_ports(ports:Array,owner=null):
	attic_ports.clear()
	if owner==null and is_fused():
		for section in fused_sections:
			if section is PCGBuildingFootprint:
				section.resolve_attic_ports(ports,self)
		return
	if ports.is_empty() or polygon.size()<3 or not preload("res://scripts/building/roof.gd").attic(self):
		return
	for port in ports:
		if port==null or port.floor!=floors-1 or port.width<=0: continue
		var local = port.on_wing(owner,self) if owner!=null else port
		if local==null: continue
		var door:Dictionary = local.anchor(self)
		var a := Vector2(door.position.x,door.position.z)
		var b := a-Vector2(door.outward.x,door.outward.z)*1.4
		var routes = preload("res://scripts/building/interior_routes.gd")
		attic_ports.append(routes.line(self,routes.encode(self,a,b),door.width))

func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	for rule in resolved_decoration_rules():
		errors.append_array(rule.validation_errors())
	errors.append_array(preload("res://scripts/building/wall_attach.gd").validation_errors(self))
	var problem := preload("res://scripts/building/roof.gd").constraints(self)
	if problem!="":
		errors.append(problem)
		return errors
	if id.is_empty():
		errors.append("建筑 ID 不能为空。")
	if not handles.is_empty():
		if handles.size()!=polygon.size()*2 or is_fused():
			errors.append("轮廓手柄与原始顶点不匹配。")
			return errors
		for offset in handles:
			if not offset.is_finite():
				errors.append("轮廓手柄无效。")
				return errors
		for i in polygon.size():
			if polygon[i].distance_to(polygon[i-1])<Contour.MIN_EDGE:
				errors.append("轮廓节点间距至少 0.05 m。")
				return errors
	var normalized := normalized_polygon()
	if normalized.size() < 3:
		errors.append("平面轮廓至少需要三个不同顶点。")
		return errors
	if absf(signed_area(normalized)) < 0.05:
		errors.append("平面轮廓面积必须大于 0.05 平方米。")
	if not mounts.is_empty():
		var issue := preload("res://scripts/building/facade_mount.gd").validate(self,normalized)
		if issue!="":
			errors.append(issue)
			return errors
	if wall_panel_width < 0.4 or wall_panel_width > 4.0:
		errors.append("墙板宽度必须在 0.4 到 4.0 米之间。")
	for index in normalized.size():
		var next := (index + 1) % normalized.size()
		if normalized[index].distance_to(normalized[next]) < 0.05:
			errors.append("平面轮廓包含过短的边：%d。" % index)
		for other in range(index + 1, normalized.size()):
			if other == index or other == next or (index == 0 and other == normalized.size() - 1):
				continue
			var other_next := (other + 1) % normalized.size()
			var hit: Variant = Geometry2D.segment_intersects_segment(
				normalized[index], normalized[next], normalized[other], normalized[other_next]
			)
			if hit != null:
				errors.append("平面轮廓存在自交：边 %d 与 %d。" % [index, other])
				return errors
	if is_fused():
		if fused_floor_offsets.size() != fused_sections.size():
			errors.append("融合分区的楼层偏移数量不一致。")
		for index in fused_sections.size():
			var section: PCGBuildingFootprint = fused_sections[index]
			if section == null or section.is_fused():
				errors.append("融合分区必须是非空的独立建筑。")
				continue
			for issue in section.validation_errors():
				errors.append("分区 %s：%s" % [section.id, issue])
			if index < fused_floor_offsets.size():
				if fused_floor_offsets[index] < 0:
					errors.append("分区 %s 的楼层偏移不能为负数。" % section.id)
				elif section.floors + fused_floor_offsets[index] != floors:
					errors.append("分区 %s 未保持融合顶部差。" % section.id)
	elif floors<1 or floors>64 or not is_finite(floor_height) or floor_height<2. or floor_height>24.:
		errors.append("楼层须为 1–64 层，层高须为 2–24 m。")
	elif errors.is_empty() and (not mounts.is_empty() or interior_design != preload("res://scripts/building/interior_routes.gd").DEFAULT or preload("res://scripts/building/roof.gd").attic(self)):
		var routes := preload("res://scripts/building/interior_routes.gd").solve(self)
		if routes.error!="":
			errors.append(routes.error)
	return errors

func default_decoration_rules() -> Array:
	return [
		_make_decoration_rule(&"awning_basic", 0.24, DecorationRule.FloorScope.GROUND),
		_make_decoration_rule(&"balcony_basic", 0.12, DecorationRule.FloorScope.UPPER, true),
		_make_decoration_rule(&"window_drying_rod_basic", 0.18, DecorationRule.FloorScope.UPPER, true),
		_make_decoration_rule(&"window_drying_clothes_basic", 0.14, DecorationRule.FloorScope.UPPER, true),
		_make_decoration_rule(&"air_conditioner_basic", 0.2, DecorationRule.FloorScope.UPPER, true),
	]

func _make_decoration_rule(component_id: StringName, probability: float,
			scope: int, force_first_upper: bool = false) -> DecorationRule:
	var rule := DecorationRule.new()
	rule.component_id = component_id
	rule.probability = probability
	rule.floor_scope = scope
	rule.force_first_upper = force_first_upper
	return rule

func resolved_decoration_rules() -> Array:
	return default_decoration_rules() if decoration_rules.is_empty() else decoration_rules

func semantic_data() -> Dictionary:
	var points: Array = []
	for point in normalized_polygon():
		points.append([point.x, point.y])
	var decoration_data: Array = []
	for rule in resolved_decoration_rules():
		decoration_data.append(rule.semantic_data())
	var data := {
		"id": String(id),
		"polygon": points,
		"floors": floors,
		"floor_height": floor_height,
		"seed": seed,
		"wall_material_id": String(wall_material_id),
		"interior_design": interior_design.duplicate(true),
		"decoration_rules": decoration_data,
		"custom_attachments": custom_attachments.duplicate(true),
		"use_double_entrance": use_double_entrance,
		"wall_panel_width": wall_panel_width,
		"wall_panels_fused": wall_panels_fused,
		"components": [
			String(window_component_id), String(door_component_id),
			String(parapet_component_id), String(corner_component_id),
			String(awning_component_id), String(roof_component_id),
			String(roof_drying_component_id), String(balcony_component_id),
			String(double_door_component_id),
		],
	}
	if not mounts.is_empty(): data["mounts"] = mounts.duplicate(true)
	if not roof.is_empty():
		data["roof"] = roof.duplicate(true)
	if is_fused():
		var sections: Array = []
		for section in fused_sections:
			sections.append(section.semantic_data())
		data["fused_sections"] = sections
		data["fused_floor_offsets"] = Array(fused_floor_offsets)
		data["fused_min_floors"] = fused_min_floors
		data["fused_uniform_floors"] = fused_uniform_floors
	return data

static func signed_area(points: PackedVector2Array) -> float:
	var area := 0.0
	for index in points.size():
		var next := (index + 1) % points.size()
		area += points[index].cross(points[next])
	return area * 0.5
