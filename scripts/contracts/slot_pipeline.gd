extends RefCounted

const Slot = preload("res://scripts/contracts/component_slot.gd")
const Spec = preload("res://scripts/contracts/requirement_spec.gd")
const Batch = preload("res://scripts/contracts/production_batch.gd")
const Binding = preload("res://scripts/contracts/slot_binding.gd")
const MeshUtil = preload("res://addons/pcg_shared/mesh_build_util.gd")

static func create_batch(slots: Array,task_directory: String) -> Dictionary:
	var specs := {}
	var spec_slots := {}
	var ordered := slots.duplicate()
	ordered.sort_custom(func(a,b): return a.slot_id<b.slot_id)
	for slot in ordered:
		if slot==null or not slot.validation_errors().is_empty():
			return {"error":"槽位校验失败","batch":null}
		var signature := PCGCanonicalSerializer.hash_document(slot.spec_signature())
		if not specs.has(signature):
			var spec := Spec.from_slot(slot)
			specs[signature] = spec
			spec_slots[spec.spec_id] = []
		spec_slots[specs[signature].spec_id].append(slot.slot_id)
	var store := PCGAssetTaskStore.new()
	var existing := store.list_tasks(task_directory)
	var spec_tasks := {}
	var pending := []
	var created := []
	var reused := []
	var keys := specs.keys()
	keys.sort_custom(func(a,b): return specs[a].spec_id<specs[b].spec_id)
	for key in keys:
		var spec: PCGRequirementSpec = specs[key]
		var selected: PCGAssetTask = null
		for task in existing:
			if spec.matches(task):
				selected = task
				break
		if selected==null:
			selected = spec.make_task()
			var path := store.task_path(selected.task_id,task_directory)
			if FileAccess.file_exists(path):
				return {"error":"任务 ID 与既有规格冲突："+String(selected.task_id),"batch":null}
			pending.append(selected)
			created.append(String(selected.task_id))
		else:
			reused.append(String(selected.task_id))
		spec_tasks[spec.spec_id] = String(selected.task_id)
	var written := []
	for task in pending:
		var saved := store.save_task(task,task_directory)
		if not saved.ok:
			for path in written:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
			return {"error":"批量任务保存失败："+str(saved.errors),"batch":null}
		written.append(saved.path)
	var batch := Batch.new()
	batch.spec_slots = spec_slots; batch.spec_tasks = spec_tasks
	batch.created_tasks = PackedStringArray(created); batch.reused_tasks = PackedStringArray(reused)
	batch.batch_id = "batch_"+PCGCanonicalSerializer.hash_document({"slots":spec_slots,"tasks":spec_tasks}).left(24)
	return {"error":"","batch":batch,"specs":specs.values()}

static func submit_candidate(envelope: PCGCandidateEnvelope,mesh: ArrayMesh,batch: PCGProductionBatch,task_directory: String,publish_directory: String) -> Dictionary:
	var problems := envelope.validation_errors()
	if not problems.is_empty():
		return {"error":" / ".join(problems)}
	if not batch.spec_tasks.values().has(envelope.task_id):
		return {"error":"候选任务不属于当前生产批次"}
	if mesh==null or mesh.get_surface_count()==0:
		return {"error":"候选缺少三角网格"}
	var task_store := PCGAssetTaskStore.new()
	var loaded_task := task_store.load_task(task_store.task_path(StringName(envelope.task_id),task_directory))
	if not loaded_task.ok:
		return {"error":"候选任务无法重载："+str(loaded_task.errors)}
	var task: PCGAssetTask = loaded_task.task
	if not mesh.get_aabb().size.is_equal_approx(task.target_size):
		return {"error":"候选尺寸与需求规格不一致，请先完成 L1 校准"}
	if mesh.get_surface_count()>task.material_budget or MeshUtil.triangle_count(mesh)>task.tri_budget:
		return {"error":"候选超出材质或 LOD0 三角预算"}
	var inspection := PCGAssetMeshInspector.new().inspect_mesh(mesh)
	if not inspection.ok:
		return {"error":"L1 几何验收失败："+str(inspection.errors)}
	var asset := PCGStandardAsset.new()
	asset.stable_id = PCGStableId.new()
	asset.stable_id.id = StringName("asset_"+(envelope.task_id+":"+envelope.candidate_id).sha256_text().left(24))
	asset.display_name = envelope.candidate_id
	asset.category = task.category; asset.task_id = task.task_id; asset.source_path = envelope.source_path
	asset.normalized_mesh = mesh; asset.dimensions = task.target_size; asset.root_embed = task.root_embed
	asset.outward_axis = task.outward_axis; asset.up_axis = task.up_axis
	asset.uv_policy = task.uv_policy; asset.collision_policy = task.collision_policy
	asset.producer = StringName(envelope.source_type)
	asset.source_tool = str(envelope.provenance.get("tool",""))
	asset.source_prompt = str(envelope.provenance.get("prompt",""))
	asset.source_seed = str(envelope.provenance.get("seed",""))
	asset.acceptance_report = {"verdict":"accepted","checked_by":"slot-inbox-l1",
		"checked_at":Time.get_date_string_from_system(),"notes":"统一收件箱：来源、尺寸、几何、预算与发布检查通过"}
	asset.occupancy = asset.derive_occupancy()
	var store := PCGStandardAssetStore.new()
	var published := store.publish(asset,publish_directory)
	if not published.ok:
		return {"error":"L1 发布失败："+str(published.errors)}
	var reloaded := store.load_asset(published.path)
	if not reloaded.ok:
		_remove_publication(asset,publish_directory)
		return {"error":"发布重载失败："+str(reloaded.errors)}
	var budgets := [task.tri_budget,task.lod1_budget,task.lod2_budget]
	var meshes: Array = [reloaded.asset.normalized_mesh,reloaded.asset.lod1_mesh,reloaded.asset.lod2_mesh]
	for level in 3:
		if MeshUtil.triangle_count(meshes[level])>budgets[level]:
			_remove_publication(asset,publish_directory)
			return {"error":"发布后的 LOD%d 超出任务预算，已清理本次发布" % level}
	var dependency := _asset_hash(reloaded.asset,publish_directory)
	var publication := {"asset_id":String(asset.asset_id()),"asset_version":dependency,"dependency_hash":dependency,
		"task_id":envelope.task_id,"path":published.path,"candidate_id":envelope.candidate_id}
	return {"error":"","publication":publication,"asset":reloaded.asset}

static func bind(recipe: PCGBuildingRecipe,batch: PCGProductionBatch,publication: Dictionary) -> Dictionary:
	var replacements := []
	for spec_id in batch.spec_tasks:
		if str(batch.spec_tasks[spec_id])!=str(publication.get("task_id","")):
			continue
		for slot_id in batch.spec_slots[spec_id]:
			if recipe.get_slot(slot_id)==null:
				return {"error":"绑定目标槽位不存在："+slot_id}
			var binding := Binding.new()
			binding.slot_id=slot_id; binding.spec_id=spec_id; binding.task_id=str(publication.task_id)
			binding.asset_id=str(publication.asset_id); binding.asset_version=str(publication.asset_version)
			binding.dependency_hash=str(publication.dependency_hash)
			replacements.append(binding)
	if replacements.is_empty():
		return {"error":"发布物没有匹配当前批次的槽位"}
	var next := recipe.with_bindings(replacements)
	var changed := []
	for binding in replacements: changed.append(binding.slot_id)
	var rebuilt := next.rebuild(changed)
	return {"error":"","recipe":rebuilt.recipe,"changed":changed,"reused":rebuilt.reused}

static func placeholder_slots(recipe: PCGBuildingRecipe) -> Array:
	var result := []
	for slot in recipe.slots:
		if recipe.display_state(slot.slot_id)=="placeholder": result.append(slot)
	return result

static func _asset_hash(asset: PCGStandardAsset,directory: String) -> String:
	var hashes := [FileAccess.get_sha256(directory.path_join(String(asset.asset_id())+PCGStandardAssetStore.FILE_SUFFIX))]
	for slot in PCGStandardAssetStore.MESH_SLOTS:
		hashes.append(FileAccess.get_sha256(directory.path_join(asset.mesh_files[slot])))
	return "/".join(hashes).sha256_text()

static func _remove_publication(asset: PCGStandardAsset,directory: String) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory.path_join(String(asset.asset_id())+PCGStandardAssetStore.FILE_SUFFIX)))
	for slot in PCGStandardAssetStore.MESH_SLOTS:
		var name := "%s.%s%s" % [asset.asset_id(),slot,PCGStandardAssetStore.MESH_SUFFIX]
		DirAccess.remove_absolute(ProjectSettings.globalize_path(directory.path_join(name)))
