@tool
class_name PCGGroundRoad
extends Resource

@export var id: StringName = &""
@export var points := PackedVector2Array()
@export_range(2.0,32.0,0.5) var width: float = 6.0
@export var kind: String = "ground"
@export var elevation: float = 0.0

func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if id.is_empty():
		errors.append("道路 ID 不能为空。")
	if points.size()<2 or points.size()>128:
		errors.append("道路须包含 2–128 个节点。")
	if kind not in ["ground","service","pedestrian"]:
		errors.append("道路类型无效。")
	if not is_finite(width) or width<2. or width>32. or not is_finite(elevation) or absf(elevation)>10000.:
		errors.append("道路宽度或标高无效。")
	for index in points.size():
		if not points[index].is_finite():
			errors.append("道路节点坐标无效。")
		if index>0 and points[index].distance_to(points[index-1])<.5:
			errors.append("相邻道路节点至少相距 0.5 m。")
	return errors

func semantic_data() -> Dictionary:
	var coords := []
	for point in points:
		coords.append([point.x,point.y])
	return {"id":String(id),"points":coords,"width":width,"kind":kind,"elevation":elevation}
