extends RefCounted

const Demand = preload("res://scripts/district/demand.gd")
const Doc = preload("res://scripts/building/plan_document.gd")
const Util = preload("res://addons/pcg_shared/mesh_build_util.gd")
const DEFAULT := "写实废土，风蚀混凝土、氧化钢、修补织物"
var demand := Demand.new()
var task_dir := ""
var asset_dir := PCGStandardAssetStore.DEFAULT_DIRECTORY
var library := {}
var versions := {}
var tasks := {}

func scan() -> void:
	demand.scan(task_dir,asset_dir)
	library.clear()
	versions.clear()
	tasks.clear()
	for task in demand.tasks:
		tasks[String(task.task_id)] = task
	for asset in demand.assets:
		var id := String(asset.asset_id())
		var hashes := [FileAccess.get_sha256(PCGStandardAssetStore.new().asset_path(id,asset_dir))]
		for kind in PCGStandardAssetStore.MESH_SLOTS:
			hashes.append(FileAccess.get_sha256(asset_dir.path_join(asset.mesh_files[kind])))
		if asset.material_profile_path!="":
			hashes.append(FileAccess.get_sha256(asset.material_profile_path))
		if not hashes.has("") and asset.validation_errors().is_empty():
			versions[id] = "/".join(hashes).sha256_text()
			library[id] = asset

# A decorative slot can accept a visual only within its original solved volume.
# The actual mesh includes e.g. an awning's supports beyond the nominal cloth size.
static func envelope(mesh: MeshInstance3D) -> Array:
	var box := mesh.mesh.get_aabb()
	var mm := []
	for v in [box.position,box.end]:
		for axis in 3:
			mm.append(roundi(v[axis]*1000))
	return mm

static func brief_for(plan: PCGBuildingPlan,owner: String,family: String) -> String:
	for key in [owner+"/"+family,owner+"/*","*/"+family,"*/*"]:
		if plan.briefs.has(key):
			return plan.briefs[key]
	return DEFAULT

func _expected(row: Dictionary) -> PCGAssetTask:
	var task := demand._task(row,{"title":row.brief.left(18),"brief":row.brief})
	task.style_tags = PackedStringArray([row.brief.replace(",","，"),row.family])
	task.interface_requirements = "plan/v1/%s · +Y 上 +Z 外 · 挂点原点 · 包络 mm %s" % [row.family,str(row.bounds)]
	if not row.bounds.is_empty():
		task.set_facade_origin(row.bounds)
	return task

static func compatible(task: PCGAssetTask, expected: PCGAssetTask) -> bool:
	if not task or task.status==&"rejected" or not task.validation_errors(true).is_empty():
		return false
	for field in ["category","origin_convention","interface_requirements","style_tags","variable_appearance","target_size",
			"size_min","size_max","outward_axis","up_axis","collision_policy","uv_policy","precision_tier",
			"tri_budget","lod1_budget","lod2_budget","material_budget","texture_size","fixed_features","prohibited_features"]:
		if task.get(field)!=expected.get(field):
			return false
	return is_equal_approx(task.root_embed,expected.root_embed)

static func fits(asset: PCGStandardAsset,task: PCGAssetTask,bounds: Array) -> bool:
	if bounds.is_empty() or not asset or not task or asset.category!=task.category:
		return false
	if asset.outward_axis!=Vector3.BACK or asset.up_axis!=Vector3.UP or asset.collision_policy!=task.collision_policy or asset.uv_policy!=task.uv_policy:
		return false
	if not asset.dimensions.is_equal_approx(task.target_size) or not asset.mesh_aabb().size.is_equal_approx(task.target_size):
		return false
	if absf(asset.root_embed-task.root_embed)>.001:
		return false
	var expected := Vector3(bounds[0],bounds[1],bounds[2])/1000.0
	if (asset.mesh_aabb().position-asset.root_offset).distance_to(expected)>.001:
		return false
	var derived := asset.derive_occupancy()
	for zone in PCGStandardAsset.OCCUPANCY_SLOTS:
		var allowed: AABB = PCGStandardAsset.parse_aabb(derived[zone])
		var actual := asset.occupancy_zone(zone)
		if not allowed.grow(.0001).encloses(actual) or not actual.grow(.0001).encloses(allowed):
			return false
	var budgets := [task.tri_budget,task.lod1_budget,task.lod2_budget]
	var lods := [asset.normalized_mesh,asset.lod1_mesh,asset.lod2_mesh]
	for i in 3:
		var mesh: ArrayMesh = lods[i]
		if not mesh or Util.triangle_count(mesh)>budgets[i] or mesh.get_surface_count()>task.material_budget:
			return false
		if not asset.mesh_aabb().grow(.001).encloses(mesh.get_aabb()):
			return false
	return true

# Measured on committed geometry. Procedural surfaces never become inventory slots.
static func measure(root:Node3D,f,totals:Dictionary):
	if root.has_node("RoofSurface"):
		var mesh := root.get_node("RoofSurface")
		var key := String(mesh.get_meta("roof_kind"))
		var areas:Dictionary = mesh.get_meta("roof_areas",{key:mesh.get_meta("roof_area")})
		for kind in areas:
			totals.area_m2[kind] = totals.area_m2.get(kind,0.)+float(areas[kind])
		totals.zones += int(mesh.get_meta("roof_zones"))
	elif not f.is_fused() and not preload("res://scripts/building/roof.gd").pitched(f.roof):
		totals.area_m2.flat = totals.area_m2.get("flat",0.)+absf(PCGBuildingFootprint.signed_area(f.normalized_polygon()))
		totals.zones += 1
	if root.has_node("Sections"):
		for i in f.fused_sections.size():
			measure(root.get_node("Sections").get_child(i),f.fused_sections[i],totals)
	if root.has_node("InteriorStructure"):
		for part in root.get_node("InteriorStructure").get_children():
			match String(part.get_meta("structure_kind","")):
				"floor_steps": totals.cross_wing += 1
				"floor_slab":
					totals.slabs += 1
					if part.get_meta("attic",false): totals.attic_slabs += 1

func forecast(plan: PCGBuildingPlan,roots: Dictionary,catalog: PCGBuildingComponentCatalog) -> Dictionary:
	var groups := {}
	var unmatched := plan.bindings.duplicate()
	var totals := {"area_m2":{},"zones":0,"slabs":0,"attic_slabs":0,"cross_wing":0}
	var anchors := {}
	var count := 0
	for f in plan.footprints:
		if not roots.has(f.id) or roots[f.id].get_meta("semantic_digest")!=PCGCanonicalSerializer.hash_document(plan.facade_signature_for(f.id)):
			return {"error":"请先修复过期的建筑白盒 "+String(f.id)}
		measure(roots[f.id],f,totals)
		var owner := String(f.id)
		for slot in Demand.collect({"root":roots[f.id]},catalog,anchors):
			var bounds := []
			if anchors.has(slot.id):
				bounds = envelope(anchors[slot.id])
				for axis in 3:
					slot.mm[axis] = bounds[axis+3]-bounds[axis]
			var brief := brief_for(plan,owner,slot.family)
			var spec := [slot.family,slot.category,slot.mm,bounds,brief]
			var key := "plan_"+JSON.stringify(spec).sha256_text().left(24)
			if not groups.has(key):
				groups[key] = {"key":key,"family":slot.family,"category":slot.category,
					"title":slot.title,"mm":slot.mm,"bounds":bounds,"brief":brief,"style":brief,
					"slots":[],"owners":{},"options":[],"pinned":0,"unavailable":0}
			var row: Dictionary = groups[key]
			row.slots.append(String(slot.id))
			row.owners[owner] = row.owners.get(owner,0)+1
			if plan.bindings.has(slot.id):
				row.pinned += 1
				unmatched.erase(slot.id)
			count += 1
	var batch := {"schema":1,"inactive":unmatched.keys(),"unavailable":0,"procedural":totals,"excluded":["道路与路边设施","独立管线","未确认地图候选"],"revision":Doc.revision(plan),
		"requirements":groups.values(),"instances":count,"drafts":[],"errors":[],"notices":demand.notices,"error":""}
	batch.requirements.sort_custom(func(a,b): return a.slots.size()>b.slots.size() if a.slots.size()!=b.slots.size() else a.key<b.key)
	for row in batch.requirements:
		var expected := _expected(row)
		row.task = ""
		for task in demand.tasks:
			if compatible(task,expected):
				row.task = String(task.task_id)
				break
		for id in library:
			var asset: PCGStandardAsset = library[id]
			if compatible(tasks.get(String(asset.task_id)),expected) and fits(asset,expected,row.bounds):
				row.options.append({"asset":id,"version":versions[id],"task":String(asset.task_id),"spec":row.key})
		if row.pinned:
			for id in row.slots:
				if plan.bindings.has(id) and not row.options.has(plan.bindings[id]):
					row.unavailable += 1
			batch.unavailable += row.unavailable
		if row.task=="":
			batch.errors.append_array(expected.validation_errors(true))
			batch.drafts.append({"format_version":expected.FORMAT_VERSION,"app_version":"0.16.3","payload":expected.to_dict()})
	return batch

# Re-query on confirmation. No mutation on failure, including on a stale library.
func preview(plan: PCGBuildingPlan,roots: Dictionary,catalog: PCGBuildingComponentCatalog,
		revision: String, requests: Dictionary) -> Dictionary:
	scan()
	var batch := forecast(plan,roots,catalog)
	if batch.error!="" or batch.revision!=revision:
		return {"error":"方案已更改，请重新预览"}
	var next := plan.bindings.duplicate(true)
	var remaining := requests.duplicate()
	for row in batch.requirements:
		if not requests.has(row.key):
			continue
		var pin: Variant = requests[row.key]
		if pin!=null and not row.options.has(pin):
			return {"error":"版本或接口已变化，保留原绑定"}
		for id in row.slots:
			if pin==null:
				next.erase(id)
			else:
				next[id] = pin.duplicate()
		remaining.erase(row.key)
	if not remaining.is_empty() or requests.is_empty():
		return {"error":"未找到目标规格"}
	return {"error":"","bindings":next}

func display(plan: PCGBuildingPlan,root: Node3D,catalog: PCGBuildingComponentCatalog) -> int:
	var anchors := {}
	Demand.collect({"root":root},catalog,anchors)
	var applied := 0
	for id in anchors:
		var host: MeshInstance3D = anchors[id]
		var pin: Dictionary = plan.bindings.get(id,{})
		var child := host.get_node_or_null("Published") as MeshInstance3D
		var asset: PCGStandardAsset = library.get(pin.get("asset",""))
		var task: PCGAssetTask = tasks.get(pin.get("task",""))
		var usable: bool = asset!=null and task!=null and versions[pin.asset]==pin.version and asset.task_id==pin.task
		if usable:
			var family := String(host.get_meta("component_id"))
			var bounds := envelope(host)
			var mm := [bounds[3]-bounds[0],bounds[4]-bounds[1],bounds[5]-bounds[2]]
			var brief := task.variable_appearance
			var spec := [family,"decoration",mm,bounds,brief]
			var key := "plan_"+JSON.stringify(spec).sha256_text().left(24)
			var expected := _expected({"key":key,"mm":mm,"family":family,"category":"decoration",
				"style":brief,"brief":brief,"title":family,"bounds":bounds})
			usable = pin.spec==key and compatible(task,expected) and fits(asset,expected,bounds)
		if not usable:
			if child:
				child.free()
			host.layers = host.get_meta("original_layers",host.layers)
			continue
		if not child:
			host.set_meta("original_layers",host.layers)
			child = MeshInstance3D.new()
			child.name = "Published"
			host.add_child(child)
		host.layers = 0
		child.mesh = asset.normalized_mesh
		child.position = -asset.root_offset
		child.set_meta("binding",pin)
		applied += 1
	return applied
