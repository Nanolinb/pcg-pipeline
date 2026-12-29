@tool
class_name PCGProductionBatch
extends Resource

const IO = preload("res://scripts/contracts/contract_io.gd")
const FIELDS = ["batch_id","spec_slots","spec_tasks","created_tasks","reused_tasks"]
@export var batch_id := ""
@export var spec_slots: Dictionary = {}
@export var spec_tasks: Dictionary = {}
@export var created_tasks := PackedStringArray()
@export var reused_tasks := PackedStringArray()

func task_for_spec(spec_id: String) -> String:
	return str(spec_tasks.get(spec_id,""))

func slots_for_task(task_id: String) -> Array:
	var result := []
	for spec_id in spec_tasks:
		if str(spec_tasks[spec_id])==task_id:
			result.append_array(spec_slots.get(spec_id,[]))
	result.sort()
	return result

func to_dict() -> Dictionary:
	return {"batch_id":batch_id,"spec_slots":spec_slots.duplicate(true),"spec_tasks":spec_tasks.duplicate(true),
		"created_tasks":Array(created_tasks),"reused_tasks":Array(reused_tasks)}

func from_dict(data: Dictionary) -> String:
	var error := IO.keys(data,FIELDS)
	if error!="": return error
	if not data.spec_slots is Dictionary or not data.spec_tasks is Dictionary:
		return "批次归并表无效"
	batch_id=str(data.batch_id); spec_slots=data.spec_slots.duplicate(true); spec_tasks=data.spec_tasks.duplicate(true)
	created_tasks=IO.text_array(data.created_tasks); reused_tasks=IO.text_array(data.reused_tasks)
	if batch_id.is_empty() or spec_slots.is_empty() or spec_tasks.size()!=spec_slots.size():
		return "批次身份或需求映射无效"
	for spec_id in spec_slots:
		if not spec_tasks.has(spec_id) or str(spec_tasks[spec_id]).is_empty():
			return "需求缺少任务映射"
	return ""
