@tool
class_name PCGBuildingRecipe
extends Resource

const IO = preload("res://scripts/contracts/contract_io.gd")
const FIELDS = ["recipe_id","seed","slots","bindings","locks","instances"]
@export var recipe_id := ""
@export var seed := "building-recipe-v1"
@export var slots: Array[PCGComponentSlot] = []
@export var bindings: Array[PCGSlotBinding] = []
@export var locks := PackedStringArray()
@export var instances: Dictionary = {}

func get_slot(id: String) -> PCGComponentSlot:
	for slot in slots:
		if slot.slot_id==id: return slot
	return null

func binding_for(id: String) -> PCGSlotBinding:
	for binding in bindings:
		if binding.slot_id==id: return binding
	return null

func display_state(id: String) -> String:
	var binding := binding_for(id)
	if binding==null or binding.status!="bound": return "placeholder"
	return "published"

func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if recipe_id.is_empty(): errors.append("Recipe ID 不能为空")
	var ids := {}
	for slot in slots:
		if slot==null or ids.has(slot.slot_id): errors.append("槽位为空或 ID 重复"); continue
		ids[slot.slot_id] = true
		errors.append_array(slot.validation_errors())
	var bound := {}
	for binding in bindings:
		if binding==null or not ids.has(binding.slot_id) or bound.has(binding.slot_id):
			errors.append("绑定目标不存在或重复"); continue
		bound[binding.slot_id] = true
		errors.append_array(binding.validation_errors())
	for id in locks:
		if not ids.has(id): errors.append("锁定槽位不存在")
	return errors

func initialize_instances() -> void:
	for slot in slots:
		instances[slot.slot_id] = instance_hash(slot.slot_id)

func instance_hash(id: String) -> String:
	var slot := get_slot(id)
	var binding := binding_for(id)
	return PCGCanonicalSerializer.hash_document({"slot":slot.to_dict() if slot else {},"binding":binding.to_dict() if binding else {},"seed":seed})

func rebuild(changed_ids: Array) -> Dictionary:
	var next := duplicate(true) as PCGBuildingRecipe
	var rebuilt := []
	var reused := []
	for slot in next.slots:
		if slot.slot_id in changed_ids:
			next.instances[slot.slot_id] = next.instance_hash(slot.slot_id)
			rebuilt.append(slot.slot_id)
		else:
			reused.append(slot.slot_id)
	return {"recipe":next,"rebuilt":rebuilt,"reused":reused}

func with_bindings(replacements: Array) -> PCGBuildingRecipe:
	var next := duplicate(true) as PCGBuildingRecipe
	for replacement in replacements:
		var existing := next.binding_for(replacement.slot_id)
		if existing!=null: next.bindings.erase(existing)
		next.bindings.append(replacement.duplicate(true))
	return next

func to_dict() -> Dictionary:
	var slot_data := []
	for slot in slots: slot_data.append(slot.to_dict())
	var binding_data := []
	for binding in bindings: binding_data.append(binding.to_dict())
	return {"recipe_id":recipe_id,"seed":seed,"slots":slot_data,"bindings":binding_data,
		"locks":Array(locks),"instances":instances.duplicate(true)}

func from_dict(data: Dictionary) -> String:
	var error := IO.keys(data,FIELDS)
	if error!="": return error
	if not data.slots is Array or not data.bindings is Array or not data.instances is Dictionary:
		return "Recipe 数组或实例缓存无效"
	recipe_id=str(data.recipe_id); seed=str(data.seed); locks=IO.text_array(data.locks); instances=data.instances.duplicate(true)
	slots.clear(); bindings.clear()
	for item in data.slots:
		var slot := PCGComponentSlot.new()
		error = slot.from_dict(item)
		if error!="": return error
		slots.append(slot)
	for item in data.bindings:
		var binding := PCGSlotBinding.new()
		error = binding.from_dict(item)
		if error!="": return error
		bindings.append(binding)
	return " / ".join(validation_errors())

func save(path: String) -> String:
	var problems := validation_errors()
	if not problems.is_empty(): return " / ".join(problems)
	return IO.save(path,"pcg-building-recipe",to_dict())

static func read(path: String) -> Dictionary:
	var document := IO.read(path,"pcg-building-recipe")
	if document.error!="": return document
	var recipe := PCGBuildingRecipe.new()
	var error := recipe.from_dict(document.payload)
	return {"error":error,"recipe":recipe if error=="" else null}
