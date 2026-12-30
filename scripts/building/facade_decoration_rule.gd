@tool
class_name PCGFacadeDecorationRule
extends Resource

enum FloorScope { ALL, GROUND, UPPER }

@export var component_id: StringName = &""
@export var enabled: bool = true
@export_range(0.0, 1.0, 0.01) var probability: float = 0.2
@export var floor_scope: FloorScope = FloorScope.ALL
@export var force_first_upper: bool = false

func allows_floor(floor_index: int) -> bool:
	if floor_scope == FloorScope.GROUND:
		return floor_index == 0
	if floor_scope == FloorScope.UPPER:
		return floor_index > 0
	return true

func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if component_id.is_empty():
		errors.append("窗外装饰组件 ID 不能为空。")
	if probability < 0.0 or probability > 1.0:
		errors.append("%s：分布密度必须在 0 到 1 之间。" % component_id)
	return errors

func semantic_data() -> Dictionary:
	return {
		"component_id": String(component_id), "enabled": enabled,
		"probability": probability, "floor_scope": floor_scope,
		"force_first_upper": force_first_upper,
	}
