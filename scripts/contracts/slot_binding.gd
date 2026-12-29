@tool
class_name PCGSlotBinding
extends Resource

const IO = preload("res://scripts/contracts/contract_io.gd")
const FIELDS = ["slot_id","spec_id","task_id","asset_id","asset_version","dependency_hash","status"]
@export var slot_id := ""
@export var spec_id := ""
@export var task_id := ""
@export var asset_id := ""
@export var asset_version := ""
@export var dependency_hash := ""
@export var status := "bound"

func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	for value in [slot_id,spec_id,task_id,asset_id,asset_version,dependency_hash]:
		if str(value).is_empty(): errors.append("绑定字段不能为空")
	if status not in ["bound","placeholder","stale"]: errors.append("绑定状态无效")
	return errors

func to_dict() -> Dictionary:
	return {"slot_id":slot_id,"spec_id":spec_id,"task_id":task_id,"asset_id":asset_id,
		"asset_version":asset_version,"dependency_hash":dependency_hash,"status":status}

func from_dict(data: Dictionary) -> String:
	var error := IO.keys(data,FIELDS)
	if error!="": return error
	for key in FIELDS:
		set(key,str(data[key]))
	return " / ".join(validation_errors())
