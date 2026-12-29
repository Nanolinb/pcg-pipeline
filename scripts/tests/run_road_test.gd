extends SceneTree

const Roads = preload("res://scripts/building/road_controller.gd")
const RoadMesh = preload("res://scripts/building/road_generator.gd")
const Doc = preload("res://scripts/building/plan_document.gd")
var checks := 0
var failures := 0
var folder := "user://road-test-%d" % Time.get_ticks_usec()

func _initialize():
	call_deferred("run")

func expect(value: bool,label: String):
	checks += 1
	if not value:
		failures += 1
		printerr("ROAD_TEST_FAIL: ",label)

func building(id: StringName,x: float) -> PCGBuildingFootprint:
	var f := PCGBuildingFootprint.new()
	f.id = id
	f.polygon = PackedVector2Array([Vector2(x,0),Vector2(x+6,0),Vector2(x+6,6),Vector2(x,6)])
	f.floors = 1
	return f

func fixture() -> PCGBuildingPlan:
	var plan := PCGBuildingPlan.new()
	plan.footprints.assign([building(&"A",0),building(&"B",20)])
	plan.bindings = {"slot_a":{"asset":"asset_a","version":"1","task":"task_a","spec":"spec_a"}}
	return plan

func road() -> PCGGroundRoad:
	var r := PCGGroundRoad.new()
	r.id = &"main_road"
	r.points = PackedVector2Array([Vector2(-10,3),Vector2(15,3)])
	r.width = 4.
	return r

func run():
	DirAccess.make_dir_recursive_absolute(folder)
	var plan := fixture()
	var original := Doc.revision(plan)
	var protected := Roads.apply(plan,road(),"protect")
	expect(not protected.ok and protected.conflicts.size()==1,"protect reports building conflict")
	expect(Doc.revision(plan)==original,"preview does not mutate source")
	expect(protected.plan.get_footprint(&"A").polygon==plan.get_footprint(&"A").polygon,"protect keeps intersecting building")
	var retreated := Roads.apply(plan,road(),"retreat")
	expect(retreated.ok and retreated.moved==[&"A"],"retreat moves only intersecting building")
	expect(not Roads.intersects(retreated.plan.get_footprint(&"A"),retreated.plan.ground_roads[0]),"retreated building clears road")
	expect(retreated.plan.get_footprint(&"B").semantic_data()==plan.get_footprint(&"B").semantic_data(),"unselected building is byte-equivalent semantically")
	expect(retreated.plan.get_footprint(&"A").interior_design==plan.get_footprint(&"A").interior_design and retreated.plan.bindings==plan.bindings,"interior and bindings unchanged")
	var replanned := Roads.apply(plan,road(),"replan")
	expect(replanned.ok and replanned.moved.has(&"A"),"replan handles movable building")
	var locked := fixture()
	locked.get_footprint(&"A").custom_attachments.append(preload("res://scripts/building/wall_attach.gd").make("gate_industrial",0,.5,2.3,4.,4.5,"gate"))
	var preserved := Roads.apply(locked,road(),"replan")
	expect(not preserved.ok and preserved.plan.get_footprint(&"A").polygon==locked.get_footprint(&"A").polygon,"replan protects custom attachments")
	var catalog := PCGBuildingComponentCatalog.new()
	catalog.load_from("res://assets/building_components")
	var path := folder+"/road.json"
	expect(Doc.save(retreated.plan,catalog,path)=="","save road plan")
	var reopened := Doc.read(catalog,path)
	expect(reopened.error=="","reopen road plan "+reopened.error)
	if reopened.error=="":
		expect(reopened.plan.ground_roads.size()==1 and reopened.plan.ground_roads[0].points==road().points,"road round trip")
	var encoded := Doc.encode(plan)
	encoded.erase("ground_roads")
	var legacy := PCGBuildingPlan.new()
	expect(Doc.decode(encoded,legacy) and legacy.ground_roads.is_empty(),"legacy plan without roads")
	var mesh := RoadMesh.mesh(road())
	expect(mesh.get_surface_count()==1 and mesh.get_aabb().size.length()>10.,"road mesh generated")
	var arrays := mesh.surface_get_arrays(0)
	expect(arrays[Mesh.ARRAY_TEX_UV]!=null and arrays[Mesh.ARRAY_NORMAL]!=null and arrays[Mesh.ARRAY_INDEX].size()==36,"road mesh has metre UV normals and closed segment indices")
	await ui(retreated.plan)
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)
	print("ROAD_TEST: %s checks=%d failed=%d" % ["PASS" if failures==0 else "FAIL",checks,failures])
	quit(0 if failures==0 else 1)

func ui(next: PCGBuildingPlan):
	var workbench = load("res://scenes/building_workbench.tscn").instantiate()
	workbench.plan = fixture()
	root.add_child(workbench)
	await process_frame
	expect(workbench._replace_plan(next,"apply test road"),"workbench applies road plan")
	expect(workbench.road_root.get_child_count()==1,"workbench builds road root")
	workbench.undo_redo.undo()
	expect(workbench.plan.ground_roads.is_empty(),"road application undo restores no-road state")
	workbench.undo_redo.redo()
	expect(workbench.plan.ground_roads.size()==1 and workbench.road_root.get_child_count()==1,"road application redo restores data and mesh")
	workbench.queue_free()
	await process_frame
