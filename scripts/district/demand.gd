extends RefCounted

const PANEL_NAMES = {"solid":"实墙板","window":"窗洞墙板","door":"门洞墙板","corner":"墙角收口","passage":"廊桥通道墙板"}
const Role = PCGBuildingComponentDefinition.Role
var tasks: Array[PCGAssetTask] = []
var assets: Array[PCGStandardAsset] = []
var notices: Array[String] = []

func scan(task_dir := "",asset_dir := "") -> void:
	assets.clear()
	var store := PCGAssetTaskStore.new()
	var library := PCGStandardAssetStore.new()
	tasks = store.list_tasks(task_dir)
	notices = store.last_report.duplicate()
	if DirAccess.dir_exists_absolute(library.directory if asset_dir=="" else asset_dir):
		assets = library.list_assets(asset_dir)
		notices.append_array(library.last_report)

static func _slot(id: String, family: String, title: String, size: Vector3, category := "other") -> Dictionary:
	return {"id":id, "family":family, "title":title, "category":category,
		"mm":[roundi(size.x*1000), roundi(size.y*1000), roundi(size.z*1000)]}

# Collect only successful placements. Decorations and their host window can share
# a bay, so each component family has its own namespace.
static func collect(built: Dictionary, catalog: PCGBuildingComponentCatalog, anchors := {}) -> Array:
	var out := []
	var root: Node3D = built.root
	if root.has_node("Sections"):
		for section in root.get_node("Sections").get_children():
			out.append_array(collect({"root":section},catalog,anchors))
		_collect_stairs(root,out)
		return out
	for panel in root.get_meta("derived_panels",[]):
		var k := String(panel.panel_kind)
		var w: float = panel.s1-panel.s0 if panel.has("s0") else PCGBuildingInteriorGenerator.WALL_THICKNESS
		out.append(_slot(panel.slot_id,"panel_"+k,PANEL_NAMES[k],
			Vector3(w,panel.y1-panel.y0,PCGBuildingInteriorGenerator.WALL_THICKNESS),"host"))
	var counters := {}
	for group_name in ["StandardComponents","CustomAttachments"]:
		if not root.has_node(group_name):
			continue
		for mesh in root.get_node(group_name).get_children():
			var def := catalog.get_definition(mesh.get_meta("component_id"))
			var key := String(def.id)
			if mesh.has_meta("window_open"):
				key += "_open"
			var index: int = counters.get(key,0)
			counters[key] = index+1
			if mesh.get_meta("occluded_by_passage",false):
				continue
			var anchor := str(mesh.get_meta("slot_id",mesh.get_meta("attachment_id",str(index))))
			var category := "decoration"
			match def.role:
				Role.DOOR, Role.DOUBLE_DOOR, Role.GATE: category = "door"
				Role.WINDOW: category = "window"
				Role.CORNER_POST: category = "support"
			var title := def.display_name + (" · 开启" if mesh.has_meta("window_open") else "")
			out.append(_slot("%s:%s:%s" % [root.get_meta("footprint_id"),key,anchor],
				key,title,mesh.get_meta("mounted_size",def.size*mesh.scale.abs()),category))
			if mesh.has_meta("slot_id") and def.role in [Role.AWNING,Role.WINDOW_DRYING_ROD]:
				anchors[out.back().id] = mesh
	_collect_stairs(root,out)
	return out

static func _collect_stairs(root: Node3D,out: Array) -> void:
	if not root.has_node("InteriorStructure"):
		return
	for part in root.get_node("InteriorStructure").get_children():
		if part.get_meta("structure_kind","")==&"partition":
			var offsets: PackedStringArray = part.get_meta("opening_offsets",PackedStringArray())
			var family := "partition" if offsets.is_empty() else "partition_open_"+ "_".join(offsets)
			var label := "室内隔墙" if offsets.is_empty() else "开洞隔墙 · %d 洞" % offsets.size()
			out.append(_slot(String(part.name),family,label,part.get_meta("unit_size"),"walls"))
		if part.get_meta("structure_kind","")==&"door_leaf":
			out.append(_slot(String(part.name),"interior_door_leaf","室内门扇",part.get_meta("unit_size"),"door"))
		if part.get_meta("structure_kind","")==&"stair_flight":
			var folded: bool = part.get_meta("folded",false)
			out.append(_slot("%s:stair:%d" % [part.get_meta("section_id"),part.get_meta("floor")],
				"return_stair" if folded else "stair_flight","折返梯" if folded else "标准直梯",part.get_meta("unit_size"),"stairs"))

func _task(row: Dictionary, style: Dictionary) -> PCGAssetTask:
	var task := PCGAssetTask.new()
	task.task_id = row.key
	task.display_name = style.title + " · " + row.title
	task.category = row.category
	task.purpose = "街区建筑组件 / " + row.family
	task.style_tags = PackedStringArray([row.style, row.family])
	task.target_size = Vector3(row.mm[0],row.mm[1],row.mm[2])/1000.0
	task.size_min = task.target_size
	task.size_max = task.target_size
	task.interface_requirements = "district/v1/%s · 米 · +Y 向上、+Z 朝外 · 保留宿主接口与占用" % row.family
	task.variable_appearance = style.brief
	task.fixed_features = "功能、尺寸、原点、碰撞、开口和连接位置"
	task.prohibited_features = "不得侵入通行净空或改变功能白盒"
	task.tri_budget = 2400
	task.lod1_budget = 1200
	task.lod2_budget = 300
	task.texture_size = 1024
	task.material_budget = 2
	task.acceptance_notes = "建议预算。需 L1 尺寸、占用、挂点、碰撞与 LOD 验收。"
	return task

func _match(expected: PCGAssetTask) -> Dictionary:
	# Layout drafts lack the final attachment envelope. Leave L1 matching
	# to the building workbench once the real placement is known.
	for task in tasks:
		if task.status != &"rejected" and task.task_id == expected.task_id \
				and task.interface_requirements == expected.interface_requirements \
				and task.category == expected.category and task.style_tags == expected.style_tags \
				and task.target_size.is_equal_approx(expected.target_size) and task.validation_errors(true).is_empty():
			return {"status":"existing","ref":String(task.task_id)}
	return {"status":"missing","ref":""}

func forecast(entries: Dictionary, design) -> Dictionary:
	var groups := {}
	var total := 0
	for id in design.LOTS:
		if not entries.has(id):
			continue
		var style: String = design.state.lots[id].style
		for slot in entries[id].slots:
			var key := "d1_%s_%s_%dx%dx%d" % [style,slot.family,slot.mm[0],slot.mm[1],slot.mm[2]]
			if not groups.has(key):
				groups[key] = {"key":key,"style":style,"family":slot.family,"title":slot.title,
					"category":slot.category,"mm":slot.mm,"slots":[]}
			groups[key].slots.append(slot.id)
			total += 1
	var rows := groups.values()
	rows.sort_custom(func(a,b): return a.slots.size()>b.slots.size() if a.slots.size()!=b.slots.size() else a.key<b.key)
	var drafts := []
	var errors := []
	for row in rows:
		var task := _task(row,design.styles[row.style])
		row.merge(_match(task))
		if row.status == "missing":
			errors.append_array(task.validation_errors(true))
			drafts.append({"format_version":task.FORMAT_VERSION,"app_version":"0.16.3","payload":task.to_dict()})
	return {"schema":1,"revision":design.digest(design.state),"instances":total,
		"requirements":rows,"drafts":drafts,"errors":errors,"notices":notices}

static func export_batch(batch: Dictionary, path: String) -> String:
	if not batch.errors.is_empty():
		return str(batch.errors)
	return PCGAtomicStore.new().save(path,JSON.stringify(batch,"\t")).error

# Human-only handoff to the existing L0 workbench. Preflight the whole batch,
# never overwrite a rejected task or an ID conflict. Roll back only our new files.
func handoff(batch: Dictionary, directory := "") -> Dictionary:
	var store := PCGAssetTaskStore.new()
	var pending := []
	var seen := {}
	for draft in batch.drafts:
		var task := PCGAssetTask.new()
		var issues := task.from_dict(draft.payload)
		issues.append_array(task.validation_errors(true))
		if not issues.is_empty():
			return {"error":str(issues),"count":0}
		var path := store.task_path(task.task_id,directory)
		if seen.has(path) or FileAccess.file_exists(path):
			return {"error":"任务已存在，请刷新库存并检查冲突：" + String(task.task_id),"count":0}
		seen[path] = true
		pending.append(task)
	var created := []
	for task in pending:
		var result := store.save_task(task,directory)
		if not result.ok:
			for path in created:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
			return {"error":str(result.errors),"count":0}
		created.append(result.path)
	return {"error":"","count":created.size()}
