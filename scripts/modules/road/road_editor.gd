extends RefCounted

signal preview_changed(road: PCGGroundRoad)
signal preview_canceled

var _draft: PCGGroundRoad
var _original: PCGGroundRoad
var _new := true
var error := ""

func start_new(road: PCGGroundRoad) -> String:
	if road==null or road.id.is_empty():
		error = "新道路需要稳定 ID"
		return error
	_original = null
	_draft = road.duplicate(true)
	_new = true
	error = ""
	preview_changed.emit(current())
	return error

func edit_existing(road: PCGGroundRoad) -> String:
	if road==null or road.id.is_empty():
		error = "已有道路缺少稳定 ID"
		return error
	_original = road.duplicate(true)
	_draft = road.duplicate(true)
	_new = false
	error = ""
	preview_changed.emit(current())
	return error

func set_width(value: float) -> String:
	if _draft==null: return _missing()
	_draft.width = value
	return _changed()

func set_kind(value: String) -> String:
	if _draft==null: return _missing()
	if value not in ["ground","service","pedestrian","elevated"]:
		error = "道路类型无效"
		return error
	_draft.kind = value
	return _changed()

func set_node_height(index: int,value: float) -> String:
	if _draft==null: return _missing()
	if index<0 or index>=_draft.points.size() or not is_finite(value):
		error = "节点索引或标高无效"
		return error
	_draft.set_point_height(index,value)
	return _changed()

func move_node(index: int,value: Vector2) -> String:
	if _draft==null: return _missing()
	if index<0 or index>=_draft.points.size() or not value.is_finite():
		error = "节点索引或平面坐标无效"
		return error
	_draft.set_point_position(index,value)
	return _changed()

func add_node(position: Vector2,height: float) -> String:
	if _draft==null: return _missing()
	if not position.is_finite() or not is_finite(height):
		error = "节点坐标或标高无效"
		return error
	if _draft.points.size()>=128:
		error = "每条道路最多 128 个节点"
		return error
	if not _draft.points.is_empty() and position.distance_to(_draft.points[-1])<.5:
		error = "相邻道路节点至少相距 0.5 m"
		return error
	_draft.ensure_heights()
	_draft.points.append(position)
	_draft.heights.append(height)
	return _changed()

func delete_node(index: int) -> String:
	if _draft==null: return _missing()
	if index<0 or index>=_draft.points.size():
		error = "节点索引无效"
		return error
	if _draft.points.size()<=2:
		error = "道路至少保留两个节点"
		return error
	_draft.ensure_heights()
	_draft.points.remove_at(index)
	_draft.heights.remove_at(index)
	return _changed()

func finish() -> Dictionary:
	if _draft==null:
		return {"ok":false,"error":"尚未开始道路编辑","road":null}
	var problems := _draft.validation_errors()
	return {"ok":problems.is_empty(),"error":" / ".join(problems),"road":current()}

func cancel() -> PCGGroundRoad:
	var restored := original()
	_draft = null
	_original = null
	_new = true
	preview_canceled.emit()
	return restored

func current() -> PCGGroundRoad:
	return _draft.duplicate(true) if _draft!=null else null

func original() -> PCGGroundRoad:
	return _original.duplicate(true) if _original!=null else null

func is_new() -> bool:
	return _new

func _missing() -> String:
	error = "尚未开始道路编辑"
	return error

func _changed() -> String:
	error = finish().error
	if error.is_empty(): preview_changed.emit(current())
	return error
