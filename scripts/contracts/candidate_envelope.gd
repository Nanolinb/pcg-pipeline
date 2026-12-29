@tool
class_name PCGCandidateEnvelope
extends Resource

const IO = preload("res://scripts/contracts/contract_io.gd")
const FIELDS = ["candidate_id","task_id","source_type","source_path","provenance"]
@export var candidate_id := ""
@export var task_id := ""
@export var source_type := "human"
@export var source_path := ""
@export var provenance: Dictionary = {}

func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if not IO.valid_id(candidate_id) or not IO.valid_id(task_id):
		errors.append("候选或任务 ID 无效")
	if source_type not in ["human","ai","external","procedural"]:
		errors.append("候选来源类型无效")
	if source_path.strip_edges().is_empty():
		errors.append("候选缺少来源文件或 URI")
	if source_type=="ai":
		for key in ["tool","prompt","seed"]:
			if str(provenance.get(key,"")).strip_edges().is_empty():
				errors.append("AI 候选缺少溯源字段 "+key)
	return errors

func to_dict() -> Dictionary:
	return {"candidate_id":candidate_id,"task_id":task_id,"source_type":source_type,
		"source_path":source_path,"provenance":provenance.duplicate(true)}

func from_dict(data: Dictionary) -> String:
	var error := IO.keys(data,FIELDS)
	if error!="": return error
	if not data.provenance is Dictionary: return "候选溯源必须是字典"
	candidate_id=str(data.candidate_id); task_id=str(data.task_id); source_type=str(data.source_type)
	source_path=str(data.source_path); provenance=data.provenance.duplicate(true)
	return " / ".join(validation_errors())
