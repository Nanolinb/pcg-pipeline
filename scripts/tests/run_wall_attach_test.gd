extends SceneTree

const Attach = preload("res://scripts/building/wall_attach.gd")
const Doc = preload("res://scripts/building/plan_document.gd")
var checks := 0
var failures := 0
var folder := "user://wall-attach-test-%d" % Time.get_ticks_usec()

func _initialize():
	call_deferred("run")

func expect(value: bool,label: String):
	checks += 1
	if not value:
		failures += 1
		printerr("WALL_ATTACH_FAIL: ",label)

func building() -> PCGBuildingFootprint:
	var f := PCGBuildingFootprint.new()
	f.id = &"Hangar"
	f.polygon = PackedVector2Array([Vector2.ZERO,Vector2(16,0),Vector2(16,10),Vector2(0,10)])
	f.floors = 2
	f.floor_height = 3.
	return f

func run():
	DirAccess.make_dir_recursive_absolute(folder)
	var catalog := PCGBuildingComponentCatalog.new()
	catalog.load_from("res://assets/building_components")
	expect(catalog.errors.is_empty(),"catalog loads industrial gate")
	var gate := catalog.get_definition(&"gate_industrial")
	expect(gate!=null and gate.role==PCGBuildingComponentDefinition.Role.GATE,"gate role")
	var inspector := PCGAssetMeshInspector.new()
	expect(inspector.inspect_mesh(gate.get_mesh()).ok,"gate mesh is closed with UV and normals")
	var f := building()
	var item := Attach.make("gate_industrial",0,.5,2.52,6.,5.,"gate_main")
	f.custom_attachments.append(item)
	expect(Attach.validation_errors(f,catalog).is_empty(),"valid custom attachment")
	var plan := PCGBuildingPlan.new()
	plan.footprints.append(f)
	var exclusions := plan.facade_exclusions_for(f.id)
	expect(exclusions.size()==2 and exclusions[0].floor==0 and exclusions[1].floor==1,"all crossed floors avoid automatic windows")
	var signature: int = plan.facade_signature_for(f.id).hash()
	item.width = 6.5
	expect(plan.facade_signature_for(f.id).hash()!=signature,"resize invalidates facade cache")
	var generator := PCGBuildingGenerator.new()
	var built := generator.build_plan(plan,catalog)
	expect(built.errors.is_empty(),"plan builds with custom gate")
	var custom: Node = built.root.get_node("Building_Hangar/CustomAttachments")
	expect(custom.get_child_count()==1 and built.root.get_node("Building_Hangar/StandardComponents").get_child_count()>0,"custom and standard component roots stay separate")
	var visual := custom.get_child(0) as MeshInstance3D
	expect(is_equal_approx(visual.transform.basis.get_scale().x,6.5/gate.size.x),"actual gate width scale")
	expect(visual.get_meta("attachment_id")=="gate_main","stable attachment id in generated mesh")
	var demand: Array = preload("res://scripts/district/demand.gd").collect({"root":built.root.get_node("Building_Hangar")},catalog)
	expect(demand.any(func(slot): return slot.family=="gate_industrial" and slot.mm==[6500,5000,240] and slot.id.ends_with("gate_main")),"custom gate enters asset demand with stable anchor and measured size")
	built.root.free()
	var path := folder+"/plan.json"
	expect(Doc.save(plan,catalog,path)=="","save custom attachment")
	var reopened := Doc.read(catalog,path)
	expect(reopened.error=="","reopen custom attachment "+reopened.error)
	if reopened.error=="":
		var loaded: Dictionary = reopened.plan.get_footprint(f.id).custom_attachments[0]
		expect(loaded.id=="gate_main" and is_equal_approx(loaded.width,6.5) and loaded.edge is int,"round trip preserves and normalizes data")
	var encoded := Doc.encode(f)
	encoded.erase("custom_attachments")
	var legacy := PCGBuildingFootprint.new()
	expect(Doc.decode(encoded,legacy) and legacy.custom_attachments.is_empty(),"legacy footprint without attachment field")
	var bad := f.duplicate(true)
	bad.custom_attachments[0].u = .01
	expect(not Attach.validation_errors(bad,catalog).is_empty(),"reject gate crossing a corner")
	var hit := Attach.raycast_facade(f,Vector3(8,2.5,-10),Vector3.BACK)
	expect(not hit.is_empty() and hit.edge==0 and is_equal_approx(hit.u,.5),"ray picks facade coordinates")
	var resized := Attach.resize_drag(f,item,"width",Vector3(6,2.5,-10),Vector3.BACK)
	expect(is_equal_approx(resized.get("width",0.),4.),"width handle uses wall-plane distance")
	var moved := Attach.wall_plane_drag(f,item,Vector3(7,3.5,-10),Vector3.BACK)
	expect(is_equal_approx(moved.get("u",0.),7./16.) and is_equal_approx(moved.get("center_y",0.),3.5),"move handle preserves wall plane")
	test_height_grip(catalog)
	await ui(plan,catalog,path)
	mixed_facade(catalog,path)
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)
	print("WALL_ATTACH: %s checks=%d failed=%d" % ["PASS" if failures==0 else "FAIL",checks,failures])
	quit(0 if failures==0 else 1)

func ui(plan: PCGBuildingPlan,catalog,path: String):
	var workbench = load("res://scenes/building_workbench.tscn").instantiate()
	workbench.project_path = path
	workbench.plan = plan
	root.add_child(workbench)
	await process_frame
	var f := plan.get_footprint(&"Hangar")
	workbench._select_attachment(f,"gate_main")
	expect(workbench.attachment_panel.visible,"selection exposes numeric panel")
	workbench._on_attachment_value_changed(7.,"width")
	expect(is_equal_approx(f.custom_attachments[0].width,7.),"numeric edit updates source")
	workbench.undo_redo.undo()
	expect(is_equal_approx(workbench.plan.get_footprint(&"Hangar").custom_attachments[0].width,6.5),"numeric edit undo")
	workbench.undo_redo.redo()
	expect(is_equal_approx(workbench.plan.get_footprint(&"Hangar").custom_attachments[0].width,7.),"numeric edit redo")
	var selected = workbench.plan.get_footprint(&"Hangar").custom_attachments[0]
	var bottom := Attach.bottom_y(selected)
	workbench._on_attachment_value_changed(4.,"height")
	expect(is_equal_approx(selected.height,4.) and is_equal_approx(Attach.bottom_y(selected),bottom),"numeric height keeps original base")
	workbench._on_attachment_value_changed(8.,"height")
	expect(is_equal_approx(selected.height,4.) and is_equal_approx(Attach.bottom_y(selected),bottom),"invalid height restores height and center")
	workbench.undo_redo.undo()
	selected = workbench.plan.get_footprint(&"Hangar").custom_attachments[0]
	expect(is_equal_approx(selected.height,5.) and is_equal_approx(Attach.bottom_y(selected),bottom),"height undo restores both values")
	workbench.queue_free()
	await process_frame

func mixed_facade(catalog: PCGBuildingComponentCatalog,path: String):
	expect(catalog.get_definition(&"gate_industrial").geometry==12 and catalog.get_definition(&"hangar_door_basic").geometry==13,"distinct serialized door geometry IDs")
	var plan := PCGBuildingPlan.new()
	var f := building()
	f.floors = 1
	f.floor_height = 5.
	plan.footprints.append(f)
	f.mounts.append({"kind":"hangar_door_basic","edge":2,"at":8000,"width":6000,"height":3500,"sill":20,"opened":true})
	expect(preload("res://scripts/building/road_controller.gd").protected_building(plan,f),"road replan preserves manual mounts alone")
	var item := Attach.make("gate_industrial",2,.5,1.55,4.,3.,"gate_main")
	f.custom_attachments.append(item)
	expect("墙面附着" in str(f.validation_errors()),"wall attachment cannot cover a manual opening")
	item.edge = 0
	var road := PCGGroundRoad.new()
	road.id = &"Service"
	road.points = PackedVector2Array([Vector2(0,-10),Vector2(16,-10)])
	road.heights = PackedFloat32Array([0.,1.])
	plan.ground_roads.append(road)
	var error := Doc.save(plan,catalog,path)
	expect(error=="","save both doors and road "+error)
	if error!="": return
	var loaded := Doc.read(catalog,path)
	expect(loaded.error=="","read mixed plan "+loaded.error)
	if loaded.error!="": return
	var copy: PCGBuildingFootprint = loaded.plan.get_footprint(f.id)
	expect(copy.mounts.size()==1 and copy.mounts[0].opened and copy.custom_attachments.size()==1 and loaded.plan.ground_roads[0].heights==road.heights,"both door states and road elevations survive")
	var built := PCGBuildingGenerator.new().build_plan(loaded.plan,catalog)
	expect(built.errors.is_empty(),"build mixed facade")
	if built.errors.is_empty():
		var slots := preload("res://scripts/district/demand.gd").collect({"root":built.root.get_node("Building_Hangar")},catalog)
		expect(slots.any(func(slot): return slot.family=="gate_industrial" and slot.id.ends_with("gate_main") and slot.mm==[4000,3000,240]),"custom slot retains anchor and size")
		expect(slots.any(func(slot): return slot.family=="hangar_door_basic" and slot.mm==[6000,3500,220]),"openable slot retains dimensions")
	if built.root: built.root.free()

func test_height_grip(catalog):
	var f := building()
	var plan := PCGBuildingPlan.new()
	plan.footprints.append(f)
	f.ground_elevation = 1.75
	for family in ["gate_industrial","door_basic","double_door_canopy_basic"]:
		for base in [.02,3.02]:
			var item := Attach.make(family,0,.5,base+1.,3.,2.,"test")
			f.custom_attachments.assign([item])
			for target in [2.8,1.5,-1.,8.]:
				f.ground_elevation = 1.75
				var origin := Vector3(8,f.ground_elevation+base+target,-10)
				item.merge(Attach.resize_drag(f,item,"height",origin,Vector3.BACK),true)
				expect(is_equal_approx(Attach.bottom_y(item),base) and is_equal_approx(item.height,clampf(target,Attach.MIN_HEIGHT,f.height()-base)),family+" height follows top only")
				expect(Attach.validation_errors(f).is_empty(),family+" height stays in wall")
				if target in [1.5,2.8]:
					var built := PCGBuildingGenerator.new().build_plan(plan,catalog)
					var visual := built.root.get_node("Building_Hangar/CustomAttachments").get_child(0) as MeshInstance3D
					var box := visual.transform*visual.get_aabb()
					expect(absf(box.position.y-base)<.00001 and absf(box.end.y-base-target)<.00001,family+" visible mesh spans sill to grip")
					built.root.free()
