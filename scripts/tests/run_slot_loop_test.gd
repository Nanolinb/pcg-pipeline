extends SceneTree

const Pipeline = preload("res://scripts/contracts/slot_pipeline.gd")
const Slot = preload("res://scripts/contracts/component_slot.gd")
const Batch = preload("res://scripts/contracts/production_batch.gd")
const Candidate = preload("res://scripts/contracts/candidate_envelope.gd")
const Recipe = preload("res://scripts/contracts/building_recipe.gd")
var checks := 0
var failures := 0
var root_dir := "user://slot-loop-%d" % Time.get_ticks_usec()
var task_dir := ""
var publish_dir := ""

func _initialize():
	call_deferred("run")

func expect(value: bool,label: String):
	checks += 1
	if not value:
		failures += 1
		printerr("SLOT_LOOP_FAIL: ",label)

func make_recipe() -> PCGBuildingRecipe:
	var recipe := Recipe.new()
	recipe.recipe_id = "district_whitebox"
	for family in ["door","vent","sign"]:
		var count: int = {"door":5,"vent":4,"sign":3}[family]
		for index in count:
			var slot := Slot.new()
			slot.slot_id = "slot_%s_%d" % [family,index]
			slot.building_id = "building_%d" % (index%2)
			slot.family = family
			slot.category = "door" if family=="door" else "decoration"
			slot.dims_mm = Vector3(1200,2200,240) if family=="door" else Vector3(600,400,300)
			slot.position = Vector3(index*2.,1.2,0.)
			slot.style_ref = "waste-industrial"
			slot.placeholder_kind = "deco" if family=="sign" else "whitebox"
			recipe.slots.append(slot)
	recipe.initialize_instances()
	return recipe

func candidate_for(task_id: String,id: String,source := "ai") -> PCGCandidateEnvelope:
	var envelope := Candidate.new()
	envelope.candidate_id=id; envelope.task_id=task_id; envelope.source_type=source
	envelope.source_path = "fixture://"+id
	if source=="ai":
		envelope.provenance = {"tool":"test-generator","prompt":"industrial compatible component","seed":"seed-42"}
	return envelope

func mesh_for(size: Vector3) -> ArrayMesh:
	var source: ArrayMesh = load("res://assets/raw/valid_crate.tres")
	var data := source.surface_get_arrays(0)
	var original: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var source_uvs: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var normals_in: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var factor := size/source.get_aabb().size
	var steps := 4
	for face in 6:
		var base := vertices.size()
		var p: Array[Vector3] = []
		var uv: Array[Vector2] = []
		for corner in 4:
			p.append(original[face*4+corner]*factor)
			uv.append(source_uvs[face*4+corner])
		for y in range(steps+1):
			for x in range(steps+1):
				var u := float(x)/steps
				var v := float(y)/steps
				vertices.append(p[0].lerp(p[1],u).lerp(p[3].lerp(p[2],u),v))
				normals.append(normals_in[face*4])
				uvs.append(uv[0].lerp(uv[1],u).lerp(uv[3].lerp(uv[2],u),v))
		for y in steps:
			for x in steps:
				var a := base+y*(steps+1)+x
				var b := a+1
				var d := a+steps+1
				var c := d+1
				indices.append_array([a,b,c,a,c,d])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices; arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_TEX_UV]=uvs; arrays[Mesh.ARRAY_INDEX]=indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh

func open_mesh(size: Vector3) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO,Vector3(size.x,0.,0.),Vector3(0.,size.y,size.z)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK,Vector3.BACK,Vector3.BACK])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO,Vector2.RIGHT,Vector2.UP])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0,1,2])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh

func digest(directory: String) -> String:
	var rows := []
	if DirAccess.dir_exists_absolute(directory):
		var files := DirAccess.get_files_at(directory)
		files.sort()
		for file in files:
			rows.append(file+":"+FileAccess.get_sha256(directory.path_join(file)))
	return "\n".join(rows).sha256_text()

func run():
	task_dir = root_dir+"/tasks"; publish_dir = root_dir+"/published"
	DirAccess.make_dir_recursive_absolute(task_dir); DirAccess.make_dir_recursive_absolute(publish_dir)
	var recipe := make_recipe()
	expect(recipe.validation_errors().is_empty() and Pipeline.placeholder_slots(recipe).size()==12,"12 functional placeholders")
	var made := Pipeline.create_batch(recipe.slots,task_dir)
	expect(made.error=="" and made.batch.spec_slots.size()==3 and made.batch.created_tasks.size()==3,"12 slots merge into three L0 tasks")
	if made.error!="":
		finish()
		return
	var batch: PCGProductionBatch = made.batch
	var task_files := DirAccess.get_files_at(task_dir).size()
	var reused := Pipeline.create_batch(recipe.slots,task_dir)
	expect(reused.error=="" and reused.batch.created_tasks.is_empty() and reused.batch.reused_tasks.size()==3 and DirAccess.get_files_at(task_dir).size()==task_files,"same specs reuse tasks without duplicates")
	var batch_copy := Batch.new()
	expect(batch_copy.from_dict(batch.to_dict())=="" and batch_copy.spec_slots==batch.spec_slots,"production batch round trip")
	var task_by_family := {}
	for spec in made.specs:
		task_by_family[spec.family] = batch.task_for_spec(spec.spec_id)
	var before_recipe := recipe.to_dict().duplicate(true)
	var before_tasks := digest(task_dir); var before_publish := digest(publish_dir)
	var missing := candidate_for(task_by_family.door,"candidate_missing_trace")
	missing.provenance = {"tool":"test-generator"}
	var rejected := Pipeline.submit_candidate(missing,mesh_for(Vector3(1.2,2.2,.24)),batch,task_dir,publish_dir)
	expect(rejected.error!="" and rejected.error.contains("溯源"),"AI candidate without full provenance rejected")
	expect(recipe.to_dict()==before_recipe and digest(task_dir)==before_tasks and digest(publish_dir)==before_publish,"source rejection has zero side effects")
	var published_by_family := {}
	for source in ["ai","human","procedural"]:
		var family: String = {"ai":"door","human":"vent","procedural":"sign"}[source]
		var size := Vector3(1.2,2.2,.24) if family=="door" else Vector3(.6,.4,.3)
		var envelope := candidate_for(task_by_family[family],"candidate_"+family+"_"+source,source)
		var submitted := Pipeline.submit_candidate(envelope,mesh_for(size),batch,task_dir,publish_dir)
		expect(submitted.error=="",source+" candidate passes unified L1 "+submitted.error)
		if submitted.error=="":
			published_by_family[family] = submitted.publication
			expect(submitted.asset.asset_id()!="" and submitted.asset.normalized_mesh!=null,"published asset reloads with mesh")
		var bound := Pipeline.bind(recipe,batch,submitted.get("publication",{}))
		expect(bound.error=="","batch binding for "+family)
		if bound.error=="":
			recipe = bound.recipe
	expect(recipe.bindings.size()==12 and Pipeline.placeholder_slots(recipe).is_empty(),"all slots bound after three publications")
	var sign_slot := recipe.get_slot("slot_sign_0")
	expect(sign_slot.placeholder_kind=="deco" and recipe.display_state(sign_slot.slot_id)=="published","Deco placeholder survives display replacement")
	var path := root_dir+"/recipe.json"
	expect(recipe.save(path)=="","recipe save")
	var reopened := Recipe.read(path)
	expect(reopened.error=="" and reopened.recipe.slots.size()==12 and reopened.recipe.bindings.size()==12,"recipe reopen preserves slots and bindings")
	var old_instances: Dictionary = recipe.instances.duplicate(true)
	var old_bindings: Array = recipe.to_dict().bindings.duplicate(true)
	recipe.get_slot("slot_door_0").position.x += 2.
	var local := recipe.rebuild(["slot_door_0"])
	expect(local.rebuilt==["slot_door_0"] and local.reused.size()==11,"only one slot marked for local rebuild")
	var unchanged := true
	for id in old_instances:
		if id!="slot_door_0" and local.recipe.instances[id]!=old_instances[id]: unchanged=false
	expect(unchanged and local.recipe.instances["slot_door_0"]!=old_instances["slot_door_0"],"unrelated slot instance hashes unchanged")
	expect(local.recipe.to_dict().bindings==old_bindings,"local rebuild does not alter unrelated bindings")
	recipe = local.recipe
	before_recipe = recipe.to_dict().duplicate(true); before_publish = digest(publish_dir); before_tasks = digest(task_dir)
	var bad := candidate_for(task_by_family.vent,"candidate_bad_open","human")
	var bad_result := Pipeline.submit_candidate(bad,open_mesh(Vector3(.6,.4,.3)),batch,task_dir,publish_dir)
	expect(bad_result.error!="" and bad_result.error.contains("几何"),"open candidate fails L1")
	expect(recipe.to_dict()==before_recipe and digest(task_dir)==before_tasks and digest(publish_dir)==before_publish,"bad candidate leaves recipe bindings and publish directory unchanged")
	finish()

func finish():
	for directory in [task_dir,publish_dir,root_dir]:
		if DirAccess.dir_exists_absolute(directory):
			for file in DirAccess.get_files_at(directory): DirAccess.remove_absolute(directory.path_join(file))
	for directory in [task_dir,publish_dir,root_dir]:
		if DirAccess.dir_exists_absolute(directory): DirAccess.remove_absolute(directory)
	print("SLOT_LOOP: %s checks=%d failed=%d" % ["PASS" if failures==0 else "FAIL",checks,failures])
	quit(0 if failures==0 else 1)
