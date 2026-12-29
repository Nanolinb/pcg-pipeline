@tool
class_name PCGGroundRoad
extends Resource

@export var id: StringName = &""
@export var points := PackedVector2Array()
@export var heights := PackedFloat32Array()
@export_range(2.0,32.0,0.5) var width: float = 6.0
@export var kind: String = "ground"
@export var elevation: float = 0.0
@export var source: Dictionary = {}

func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if id.is_empty():
		errors.append("道路 ID 不能为空。")
	if points.size()<2 or points.size()>128:
		errors.append("道路须包含 2–128 个节点。")
	if kind not in ["ground","service","pedestrian","elevated"]:
		errors.append("道路类型无效。")
	if not is_finite(width) or width<2. or width>32. or not is_finite(elevation) or absf(elevation)>10000.:
		errors.append("道路宽度或标高无效。")
	if not heights.is_empty() and heights.size()!=points.size():
		errors.append("道路逐节点高度数量必须与平面节点一致。")
	for height in heights:
		if not is_finite(height) or absf(height)>10000.:
			errors.append("道路节点标高无效。")
	for index in points.size():
		if not points[index].is_finite():
			errors.append("道路节点坐标无效。")
		if index>0 and points[index].distance_to(points[index-1])<.5:
			errors.append("相邻道路节点至少相距 0.5 m。")
	if not source.is_empty():
		if not source.get("id","") is String or not source.get("tag","") is String:
			errors.append("道路来源记录无效。")
	return errors

func ensure_heights() -> void:
	if heights.size()==points.size():
		return
	heights.clear()
	for index in points.size():
		heights.append(elevation)

func point_height(index: int) -> float:
	return heights[index] if heights.size()==points.size() else elevation

func point_3d(index: int) -> Vector3:
	var point := points[index]
	return Vector3(point.x,point_height(index),point.y)

func set_point_height(index: int,value: float) -> void:
	ensure_heights()
	if index>=0 and index<heights.size():
		heights[index] = value

func set_point_position(index: int,value: Vector2) -> void:
	if index>=0 and index<points.size():
		points[index] = value

func nodes_3d() -> Array[Vector3]:
	var result: Array[Vector3] = []
	for index in points.size():
		result.append(point_3d(index))
	return result

func semantic_data() -> Dictionary:
	var coords := []
	var levels := []
	for index in points.size():
		coords.append([points[index].x,points[index].y])
		levels.append(point_height(index))
	var data := {"id":String(id),"points":coords,"width":width,"kind":kind,"elevation":elevation,"heights":levels}
	if not source.is_empty():
		data["source"] = source.duplicate(true)
	return data
