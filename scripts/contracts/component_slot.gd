@tool
class_name PCGComponentSlot
extends Resource

const IO = preload("res://scripts/contracts/contract_io.gd")
const FIELDS = ["slot_id","building_id","family","category","dims_mm","position","yaw","required","style_ref","placeholder_kind"]
@export var slot_id := ""
@export var building_id := ""
@export var family := ""
@export var category := "decoration"
@export var dims_mm := Vector3.ONE*1000.
@export var position := Vector3.ZERO
@export var yaw := 0.0
@export var required := true
@export var style_ref := "default"
@export var placeholder_kind := "whitebox"

func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	for value in [slot_id,building_id,family]:
		if str(value).strip_edges().is_empty() or str(value).length()>128:
			errors.append("槽位缺少有效稳定身份")
	if category not in PCGAssetTask.CATEGORIES.map(func(v): return String(v)):
		errors.append("槽位资产类别无效")
	if dims_mm.x<=0 or dims_mm.y<=0 or dims_mm.z<=0 or not dims_mm.is_finite() or not position.is_finite() or not is_finite(yaw):
		errors.append("槽位尺寸或变换无效")
	if placeholder_kind not in ["whitebox","procedural","deco"]:
		errors.append("占位显示类型无效")
	return errors

func spec_signature() -> Dictionary:
	return {"family":family,"category":category,"dims_mm":IO.vec_array(dims_mm),"style_ref":style_ref}

func to_dict() -> Dictionary:
	return {"slot_id":slot_id,"building_id":building_id,"family":family,"category":category,
		"dims_mm":IO.vec_array(dims_mm),"position":IO.vec_array(position),"yaw":yaw,"required":required,
		"style_ref":style_ref,"placeholder_kind":placeholder_kind}

func from_dict(data: Dictionary) -> String:
	var error := IO.keys(data,FIELDS)
	if error!="": return error
	slot_id = str(data.slot_id); building_id = str(data.building_id); family = str(data.family); category = str(data.category)
	dims_mm = IO.vec3(data.dims_mm); position = IO.vec3(data.position); yaw = float(data.yaw)
	required = bool(data.required); style_ref = str(data.style_ref); placeholder_kind = str(data.placeholder_kind)
	var problems := validation_errors()
	return " / ".join(problems)
