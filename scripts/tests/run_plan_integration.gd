extends SceneTree

const Doc = preload("res://scripts/building/plan_document.gd")
const Layout = preload("res://scripts/building/sample_layout.gd")
const Trace = preload("res://scripts/district/plan_trace.gd")
const Util = preload("res://addons/pcg_shared/mesh_build_util.gd")
var tmp := "user://plan_test_%s" % Time.get_ticks_usec()
var ui
var checks := 0
var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool,label: String):
	checks += 1
	if not ok:
		printerr("FAIL ",label)
		failures += 1

func capture(window: Window,key: String):
	await process_frame
	await process_frame
	if DisplayServer.get_name()!="headless":
		RenderingServer.force_draw(true)
		check(window.get_texture().get_image().save_jpg(OS.get_environment("TMPDIR").path_join("pcg-"+key+".jpg"),.94)==OK,key)

func run():
	if "--fixture" in OS.get_cmdline_user_args():
		var catalog := PCGBuildingComponentCatalog.new()
		catalog.load_from("res://assets/building_components")
		if not FileAccess.file_exists(Doc.PATH) and OS.get_environment("PCG_TEST_HOME")==OS.get_environment("HOME") and OS.get_user_data_dir().begins_with(OS.get_environment("HOME")+"/"):
			quit(0 if Doc.save(PCGBuildingPlan.demo(),catalog)=="" else 1)
		else:
			quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tmp))
	ui = load("res://scenes/district_workbench.tscn").instantiate()
	ui.project_path = tmp+"/plan.json"
	ui.assets.task_dir = tmp
	ui.assets.asset_dir = tmp
	root.add_child(ui)
	await capture(root,"workbench")
	test_decoration_io(ui.catalog)
	var original_root: Node = ui.building_nodes.house_l
	var components := original_root.get_node("StandardComponents")
	var count := components.get_child_count()
	check(count>10 and components.visible,"native auto attachments visible on launch")
	ui.attachment_button.button_pressed = false
	check(not components.visible and components.get_child_count()==count,"attachment visibility only")
	ui.attachment_button.button_pressed = true
	check(components.visible and ui.building_nodes.house_l==original_root,"original whitebox preserved")
	if DisplayServer.get_name()!="headless":
		await small_plan()
		original_root = ui.building_nodes.house_l
		ui.find_child("放大顶视图",true,false).pressed.emit()
		await capture(ui.detail_window,"detail")
		check(ui.detail_plan_editor.plan==ui.plan and ui.detail_window.visible,"native shared top plan")
		ui.detail_window.hide()
		ui.find_child("表面组件",true,false).pressed.emit()
		var surface = ui.surface_window.get_child(0)
		await physics_frame
		surface._place_component(&"arch_window",Vector2(0,.4),surface.wall)
		await capture(ui.surface_window,"surface")
		check(surface.components.size()==1 and surface.hosts.size()==2,"surface hosts and actual component")
		surface._open_building()
		check(not ui.surface_window.visible and ui.building_nodes.house_l==original_root,"surface return keeps building")
		ui._open_surface()
		check(ui.surface_window.get_child(0)==surface and surface.components.size()==1,"surface reopens with same edit")
		ui.surface_window.hide()
	ui.plan.skybridges[0].set_node_handle(0,&"out",Vector3(1,.4,-.3))
	ui._toggle_terrain()
	var original := Doc.encode(ui.plan)
	ui._save_plan()
	check(FileAccess.file_exists(ui.project_path),ui.status_label.text)
	ui._add_footprint()
	ui._read_plan()
	check(Doc.encode(ui.plan)==original,"restore original bridge, handles and slope "+ui.status_label.text)
	ui.session.undo()
	check(ui.plan.footprints.size()==4,"undo load")
	ui.session.redo()
	var batch: Dictionary = ui.assets.forecast(ui.plan,ui.building_nodes,ui.catalog)
	check(batch.error=="" and batch.instances>0 and batch.errors.is_empty(),"live demo forecast "+str(batch.get("errors")))
	PCGAtomicStore.new().save(ui.project_path,'{"schema":1,"plan":{}}')
	ui._read_plan()
	check(Doc.encode(ui.plan)==original,"corrupted file leaves plan intact")
	var offer := {"base":Doc.revision(ui.plan),"sample":String(ui.selected_id),"kind":"line","length":68,"width":8,"spacing":3,"setback":3,"bend":40}
	check(Layout.validate_offer(ui.plan,offer)=="","current proposal")
	offer.base = "stale"
	check(Layout.validate_offer(ui.plan,offer)!="","stale proposal")
	offer.base = Doc.revision(ui.plan)
	ui._open_sample(offer)
	var layout = ui.get_child(-1)
	await capture(layout,"layout")
	check(layout.next.footprints.size()>8,"real preview with demo footprint")
	check(Doc.encode(layout.next)==Doc.encode(Layout.from_offer(ui.plan,offer)),"same preview from agent and window")
	layout.queue_free()
	await process_frame
	var trace := Trace.new()
	trace.polygon_mode = true
	trace.source = Image.create(600,400,false,Image.FORMAT_RGB8)
	trace.source.fill(Color.WHITE)
	for i in 12:
		var at := Vector2i(14+(i%4)*145,12+int(i/4)*132)
		trace.source.fill_rect(Rect2i(at,Vector2i(106,87)),Color.BLACK)
		trace.source.fill_rect(Rect2i(at+Vector2i(54,38),Vector2i(52,49)),Color.WHITE)
	trace.recognize()
	var plan := trace.to_plan(60)
	trace.free()
	check(plan.footprints.size()==12 and plan.footprints[0].polygon.size()>=6,"twelve concave outlines")
	if not plan.footprints.is_empty():
		check(ui._replace_plan(plan,"mask"),"native import "+ui.status_label.text)
		var sample: PCGBuildingFootprint = plan.footprints[0]
		sample.interior_design.use = "workshop"
		sample.floor_height = 3.55
		for kind in ["line","arc","ring"]:
			var road := Layout.Site.INITIAL.duplicate()
			road.kind = kind
			road.length = 145
			var next := Layout.arrange(plan,sample,road,3,3)
			check(next.footprints.size()>8 and not ui._road_conflict(next),"sample spacing "+kind)
			for f in next.footprints:
				check(f.floor_height==sample.floor_height and f.interior_design==sample.interior_design and absf(f.signed_area(f.polygon)-sample.signed_area(sample.polygon))<.001,"sample shape and use "+kind)
			if kind=="arc":
				next.site.layers.bridge = true
				check(ui._replace_plan(next,"arc"),"apply arc "+ui.status_label.text)
		ui._save_plan()
		check(Doc.read(ui.catalog,ui.project_path).error=="","save hand-authored sample layout "+ui.status_label.text)
		await capture(root,"arc")
	await assets()
	ui._open_layout()
	var w = ui.get_child(-1)
	await capture(w,"draft")
	var draft = w.get_child(0)
	draft.detail()
	await process_frame
	var review = w.get_child(-1)
	check(review is ConfirmationDialog and review.visible,"review template handoff")
	review.confirmed.emit()
	await process_frame
	check(ui.plan.site.has("lots") and ui.plan.footprints.size()==8,"import template")
	ui.session.undo()
	check(ui.plan.site.has("source"),"recover authored layout")
	ui.queue_free()
	await process_frame
	for file in DirAccess.get_files_at(tmp):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp.path_join(file)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	print("PLAN_INTEGRATION_CHECKS ",checks," failed ",failures)
	if failures==0:
		print("PLAN_INTEGRATION: PASS")
	quit(1 if failures else 0)

func assets():
	var mgr = ui.assets
	mgr.scan()
	var f: PCGBuildingFootprint = ui.plan.footprints[0]
	var before: Node = ui.building_nodes[f.id]
	var first: Dictionary = mgr.forecast(ui.plan,ui.building_nodes,ui.catalog)
	check(first.error=="" and first.errors.is_empty(),"forecast with arc")
	var mix := {"*/awning_basic":"柴油朋克，铆接铁框与波西米亚条纹织物"}
	ui.set_art("briefs",mix)
	var next: Dictionary = mgr.forecast(ui.plan,ui.building_nodes,ui.catalog)
	check(before==ui.building_nodes[f.id] and next.instances==first.instances,"brief keeps native node and slots")
	var eligible: Array = next.requirements.filter(func(row): return row.family=="awning_basic")
	check(not eligible.is_empty() and eligible[0].brief==mix.values()[0],"per-family brief")
	if eligible.is_empty(): return
	var row: Dictionary = eligible[0]
	var task: PCGAssetTask = mgr._expected(row)
	task.task_id = "prior_compatible_task"
	var stored := PCGAssetTaskStore.new().save_task(task,tmp)
	check(stored.ok,"save L0 "+str(stored.errors))
	mgr.scan()
	var refresh: Dictionary = mgr.forecast(ui.plan,ui.building_nodes,ui.catalog)
	check(refresh.drafts.size()+1==next.drafts.size(),"reuse by spec, different task ID")
	ui._review_assets()
	var panel = ui.get_child(-1)
	panel.selected = panel.batch.requirements.find_custom(func(r): return r.key==row.key)
	var l0 = panel._production(false)
	check(l0.current_task.task_id==task.task_id,"open matching L0")
	l0.close_requested.emit()
	await process_frame
	panel.selected = panel.batch.requirements.find_custom(func(r): return r.key==row.key)
	var l1 = panel._production(true)
	check(l1.current_task.task_id==task.task_id,"open matching L1")
	# Preserve the existing closed UV fixture's winding. Only resize its test envelope.
	var box: ArrayMesh = load("res://assets/raw/valid_crate.tres")
	var data := box.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	for i in points.size():
		points[i] = points[i]*task.target_size/box.get_aabb().size
	data[Mesh.ARRAY_VERTEX] = points
	var raw := ArrayMesh.new()
	raw.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
	l1.set_source_mesh(raw,"fixture://facade")
	check(l1.calibrate().ok,"calibrate fixture")
	for kind in 3:
		check(l1.trial_fit(kind).ok,"trial "+str(kind))
	l1.generate_whitebox()
	l1.generate_collision()
	l1.generate_lod_status()
	l1.publish_dir_edit.text = tmp
	var published: Dictionary = l1.publish()
	check(published.ok,"publish fixture "+str(published.get("error")))
	if not published.ok:
		print(l1._blocking_entries(l1.last_acceptance))
	l1.close_requested.emit()
	panel.queue_free()
	await process_frame
	mgr.scan()
	var updated: Dictionary = mgr.forecast(ui.plan,ui.building_nodes,ui.catalog)
	var spec: Dictionary = updated.requirements.filter(func(r): return r.key==row.key)[0]
	check(spec.options.size()==1,"validated L1 option")
	if spec.options.is_empty(): return
	var pin: Dictionary = spec.options[0]
	var loaded: PCGStandardAsset = mgr.library[pin.asset]
	var correct := loaded.occupancy.duplicate(true)
	loaded.occupancy.clearance.max[1] += 1
	check(not mgr.fits(loaded,task,row.bounds),"excess clearance")
	loaded.occupancy = correct
	loaded.up_axis = Vector3.LEFT
	check(not mgr.fits(loaded,task,row.bounds),"wrong axis")
	ui._review_assets()
	var window = ui.get_child(-1)
	var item = window.table.get_root().get_first_child()
	while item and window.batch.requirements[item.get_metadata(0)].key!=row.key:
		item = item.get_next()
	item.select(0)
	await capture(window,"assets")
	window._prepare_binding(false)
	check(window.confirm.visible and ui.plan.bindings.is_empty(),"preview only")
	window.confirm.confirmed.emit()
	window.confirm.hide()
	window.queue_free()
	await process_frame
	check(ui.plan.bindings.size()==row.slots.size() and ui.building_nodes[f.id]==before,"batch with no rebuild")
	var live: int = ui.building_root.find_children("Published","MeshInstance3D",true,false).size()
	check(live==row.slots.size(),"actual mesh display")
	ui.session.undo()
	check(ui.plan.bindings.is_empty() and ui.building_root.find_children("Published","MeshInstance3D",true,false).is_empty(),"undo to placeholders")
	ui.session.redo()
	ui._save_plan()
	ui._read_plan()
	check(ui.plan.bindings.size()==live and ui.building_root.find_children("Published","MeshInstance3D",true,false).size()==live,"reopen pins")
	ui._rebuild_building(ui.plan.footprints[-1].id)
	check(before==ui.building_nodes[f.id] and ui.building_root.find_children("Published","MeshInstance3D",true,false).size()==live,"local rebuild")
	var snapshot: Dictionary = ui.plan.bindings.duplicate(true)
	var request := {}
	request[row.key] = pin
	check(mgr.preview(ui.plan,ui.building_nodes,ui.catalog,updated.revision,request).error!="","stale proposal")
	var current: Dictionary = mgr.forecast(ui.plan,ui.building_nodes,ui.catalog)
	check(current.unavailable==0 and current.inactive.is_empty(),"published pins available")
	request["unknown"] = pin
	check(mgr.preview(ui.plan,ui.building_nodes,ui.catalog,current.revision,request).error!="","invalid batch")
	request.erase("unknown")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp.path_join(loaded.mesh_files.lod1)))
	check(mgr.preview(ui.plan,ui.building_nodes,ui.catalog,current.revision,request).error!="" and ui.plan.bindings==snapshot and ui.building_root.find_children("Published","MeshInstance3D",true,false).size()==live,"missing LOD leaves previous display intact")

	var offline: Dictionary = mgr.forecast(ui.plan,ui.building_nodes,ui.catalog)
	check(offline.unavailable==live and offline.inactive.is_empty(),"forecast flags missing LOD")
	for building in ui.building_nodes.values():
		mgr.display(ui.plan,building,ui.catalog)
	check(ui.plan.bindings==snapshot and ui.building_root.find_children("Published","MeshInstance3D",true,false).is_empty(),"missing LOD returns to whitebox on refresh")

func pointer(a: Vector2,b: Vector2,shift := false):
	var start: Vector2 = ui.plan_editor.global_position+ui.plan_editor.world_to_screen(a)
	var end: Vector2 = ui.plan_editor.global_position+ui.plan_editor.world_to_screen(b)
	for down in [true,false]:
		var point := start if down else end
		var motion := InputEventMouseMotion.new()
		motion.position = point
		motion.global_position = point
		motion.button_mask = 0 if down else MOUSE_BUTTON_MASK_LEFT
		motion.relative = Vector2.ZERO if down else end-start
		root.push_input(motion,true)
		var click := InputEventMouseButton.new()
		click.position = point
		click.global_position = point
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		click.shift_pressed = shift
		root.push_input(click,true)
		await process_frame
	await process_frame

func small_plan():
	var rect: Rect2 = ui.plan_editor.get_global_rect()
	var tower: Node3D = ui.building_nodes.house_tower
	var annex: PCGBuildingFootprint = ui.plan.get_footprint(&"house_annex")
	var original := annex.polygon.duplicate()
	var original_id: int = ui.building_nodes.house_annex.get_instance_id()
	await pointer(original[0],Vector2(-1.5,3.25))
	check(ui.selected_id==annex.id and annex.polygon[0]==Vector2(-1.5,3.25),"inline vertex drag")
	check(ui.building_nodes.house_annex.get_instance_id()!=original_id and ui.building_nodes.house_tower==tower,"local rebuild from small viewport")
	ui.session.undo()
	check(ui.plan.get_footprint(annex.id).polygon==original,"inline vertex undo")
	await pointer(Vector2(.7,4.3),Vector2(1.7,4.3))
	check(ui.plan.get_footprint(annex.id).polygon[0].is_equal_approx(original[0]+Vector2.RIGHT),"inline building move")
	ui.session.undo()
	ui.skybridge_tab_button.pressed.emit()
	await process_frame
	check(ui.menu.pages.bridge.visible and not ui.menu.pages.building.visible and ui.plan_editor.get_global_rect()==rect,"plan stays fixed while switching bridge tools")
	ui.footprint_tab_button.pressed.emit()
	check(ui.tool_scroll.scroll_vertical==0,"return to footprint tools")
	var next := PCGBuildingPlan.new()
	for i in 2:
		var f := PCGBuildingFootprint.new()
		f.id = "test_%d" % i
		f.floor_height = 2.6+i*.6
		f.floors = 3+i
		f.polygon = PackedVector2Array([Vector2(-4,-3),Vector2(0,-3),Vector2(0,3),Vector2(-4,3)])
		f.polygon = FootprintGeometryOps.translated_shape(f.polygon,Vector2(i*4,0))
		next.footprints.append(f)
	ui._replace_plan(next,"small plan test")
	await process_frame
	await pointer(Vector2(-2,0),Vector2(-2,0))
	await pointer(Vector2(2,0),Vector2(2,0),true)
	check(ui.selected_ids.size()==2 and not ui.fusion_button.disabled,"inline shift multiselect")
	ui.fusion_button.pressed.emit()
	check(ui.plan.footprints.size()==1 and ui.plan.footprints[0].fused_sections.size()==2,"fuse from inline selection")
	var fused := Doc.encode(ui.plan)
	ui._save_plan()
	check(Doc.read(ui.catalog,ui.project_path).error=="","fused save")
	ui._separate_selected()
	ui._read_plan()
	check(Doc.encode(ui.plan)==fused and ui.assets.forecast(ui.plan,ui.building_nodes,ui.catalog).error=="","reopen fused plan and scan")
	for i in 4:
		ui.session.undo()
	check(ui.plan.footprints.size()==3 and ui.plan.skybridges.size()==1,"undo to original")
	ui._select_footprint(&"house_l")
	ui._reset_camera()

func test_decoration_io(catalog: PCGBuildingComponentCatalog):
	var plan := PCGBuildingPlan.demo()
	var f := plan.footprints[0]
	var before := Doc.encode(f)
	before.erase("decoration_rules")
	var old := PCGBuildingFootprint.new()
	check(Doc.decode(before,old) and old.decoration_rules.is_empty(),"legacy plan uses default decorations")
	f.decoration_rules = f.default_decoration_rules()
	var ac = f.decoration_rules.filter(func(r): return r.component_id==&"air_conditioner_basic")[0]
	ac.probability = .37
	ac.enabled = false
	ac.floor_scope = PCGFacadeDecorationRule.FloorScope.GROUND
	var path := tmp+"/decorations.json"
	check(Doc.save(plan,catalog,path)=="","save custom decoration rules")
	var result := Doc.read(catalog,path)
	check(result.error=="" and Doc.revision(plan)==Doc.revision(result.plan),"custom rules survive JSON round trip")
	if result.error=="":
		var saved = result.plan.footprints[0].decoration_rules
		check(saved.size()==f.decoration_rules.size() and saved.all(func(rule): return rule is PCGFacadeDecorationRule)
			and saved.any(func(rule): return rule is PCGFacadeDecorationRule and rule.semantic_data()==ac.semantic_data()),"typed AC rule preserved")
	var entry: Dictionary = ac.semantic_data()
	var invalid := entry.duplicate()
	invalid.floor_scope = 99
	for bad in [["():<Resource#123>"],[entry,entry],[invalid]]:
		before.decoration_rules = bad
		check(not Doc.decode(before,PCGBuildingFootprint.new()),"reject corrupt decoration rule")
