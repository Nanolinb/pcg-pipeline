@tool
class_name PCGRequirementSpec
extends Resource

const IO = preload("res://scripts/contracts/contract_io.gd")
const FIELDS = ["spec_id","family","category","dims_mm","style_ref","fixed_features","variable_features","forbidden_features","lod_budgets","material_budget","texture_size"]
@export var spec_id := ""
@export var family := ""
@export var category := "decoration"
@export var dims_mm := Vector3.ONE*1000.
@export var style_ref := "default"
@export var fixed_features := "功能、尺寸、接口、连接与占用保持不变"
@export var variable_features := "表面细节、材质与装饰变化"
@export var forbidden_features := "不得侵入净空或改变功能端口"
@export var lod_budgets := PackedInt32Array([2400,1200,300])
@export var material_budget := 2
@export var texture_size := 1024

static func from_slot(slot: PCGComponentSlot) -> PCGRequirementSpec:
	var spec := PCGRequirementSpec.new()
	spec.family = slot.family; spec.category = slot.category; spec.dims_mm = slot.dims_mm; spec.style_ref = slot.style_ref
	spec.spec_id = spec.derived_id()
	return spec

func compatibility_data() -> Dictionary:
	return {"family":family,"category":category,"dims_mm":IO.vec_array(dims_mm),"style_ref":style_ref,
		"fixed_features":fixed_features,"variable_features":variable_features,"forbidden_features":forbidden_features,
		"lod_budgets":Array(lod_budgets),"material_budget":material_budget,"texture_size":texture_size}

func derived_id() -> String:
	return "spec_"+PCGCanonicalSerializer.hash_document(compatibility_data()).left(24)

func matches(task: PCGAssetTask) -> bool:
	var size := dims_mm*.001
	return task!=null and task.category==StringName(category) \
		and task.target_size.is_equal_approx(size) and task.size_min.is_equal_approx(size) and task.size_max.is_equal_approx(size) \
		and task.style_tags==PackedStringArray([style_ref,family]) and task.fixed_features==fixed_features \
		and task.variable_appearance==variable_features and task.prohibited_features==forbidden_features \
		and [task.tri_budget,task.lod1_budget,task.lod2_budget]==Array(lod_budgets) \
		and task.material_budget==material_budget and task.texture_size==texture_size and task.validation_errors(true).is_empty()

func make_task() -> PCGAssetTask:
	var task := PCGAssetTask.new()
	task.task_id = StringName("task_"+spec_id.trim_prefix("spec_"))
	task.display_name = family+" · "+style_ref
	task.category = StringName(category)
	task.purpose = "建筑功能槽位 / "+family
	task.style_tags = PackedStringArray([style_ref,family])
	task.target_size = dims_mm*.001; task.size_min = task.target_size; task.size_max = task.target_size
	task.tri_budget = lod_budgets[0]; task.lod1_budget = lod_budgets[1]; task.lod2_budget = lod_budgets[2]
	task.material_budget = material_budget; task.texture_size = texture_size
	task.interface_requirements = "slot/v1/%s · 米 · +Y 上 +Z 外 · 保留占位接口和占用" % family
	task.fixed_features = fixed_features; task.variable_appearance = variable_features; task.prohibited_features = forbidden_features
	task.status = &"assigned"
	return task

func to_dict() -> Dictionary:
	var data := compatibility_data()
	data["spec_id"] = spec_id
	return data

func from_dict(data: Dictionary) -> String:
	var error := IO.keys(data,FIELDS)
	if error!="": return error
	spec_id=str(data.spec_id); family=str(data.family); category=str(data.category); dims_mm=IO.vec3(data.dims_mm)
	style_ref=str(data.style_ref); fixed_features=str(data.fixed_features); variable_features=str(data.variable_features)
	forbidden_features=str(data.forbidden_features); lod_budgets=PackedInt32Array(data.lod_budgets)
	material_budget=int(data.material_budget); texture_size=int(data.texture_size)
	if spec_id!=derived_id() or lod_budgets.size()!=3 or dims_mm.x<=0 or dims_mm.y<=0 or dims_mm.z<=0:
		return "需求规格 ID、尺寸或 LOD 预算无效"
	return ""
