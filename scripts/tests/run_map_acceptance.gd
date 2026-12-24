extends SceneTree

const Source = preload("res://scripts/map_import/map_source.gd")
const Yard = preload("res://scripts/map_import/courtyard.gd")
const Doc = preload("res://scripts/building/plan_document.gd")
const Roof = preload("res://scripts/building/roof.gd")
const Routes = preload("res://scripts/building/interior_routes.gd")
const ImportPanel = preload("res://scripts/map_import/map_panel.gd")
var checks := 0
var failed := 0
var ui
var temp := "user://map-pass-%d" % Time.get_ticks_usec()

func _initialize():
	call_deferred("run")

func test(ok:bool,message:String):
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ",message)

func run():
	ui = load("res://scenes/district_workbench.tscn").instantiate()
	root.add_child(ui)
	await process_frame
	courtyards()
	stairs()
	ui.queue_free()
	await process_frame
	print("MAP_ACCEPTANCE: ","PASS" if failed==0 else "FAIL"," checks=",checks," failed=",failed)
	quit(int(failed!=0))

func feature(id:String,ring:Array,props:Dictionary) -> Dictionary:
	return {"id":id,"type":"Feature","properties":props,"geometry":{"type":"Polygon","coordinates":[ring]}}

func rect(x,y,w,h) -> Array:
	return [[x,y],[x+w,y],[x+w,y+h],[x,y+h],[x,y]]

func parse(items:Array):
	var reader := Source.new()
	reader.parse({"type":"FeatureCollection","pcg_units":"m","features":items})
	return reader

func courtyards():
	var item := feature("court",rect(0,0,52,36),{"levels":2,"floor_height":3.,"roof_shape":"gable"})
	item.geometry.coordinates.append_array([rect(10,10,10,12),rect(32,10,10,12)])
	var draft = parse([item]).prepare(ui.plan,false,0)
	test(draft.added==1,"multiple courtyards "+str(draft.issues))
	if draft.added==0: return
	var f = draft.plan.footprints[0]
	test(f.fused_sections.size()==5 and not Roof.combined(f),"two yards not covered")
	var sum_area := 0.
	for wing in f.fused_sections:
		sum_area += PCGBuildingFootprint.signed_area(wing.normalized_polygon())
	test(absf(sum_area-1632.)<.01,"net area without either courtyard")
	var anchor := PCGSkybridgeConnector.new()
	anchor.id = "access"
	anchor.building_id = f.id
	anchor.edge_index = 0
	anchor.edge_t = .3
	draft.plan.connectors.append(anchor)
	var original:Vector3 = anchor.anchor(f).position
	test(ui._replace_plan(draft.plan,"court"),"commit courtyard "+ui.status_label.text)
	var old := Doc.revision(ui.plan)
	for i in 2:
		var separate := Yard.convert_wings(ui.plan,f.id)
		test(separate.error=="","detach "+separate.error)
		if separate.error!="": return
		var restored := Yard.convert_wings(separate.plan,separate.plan.footprints[2].id)
		test(restored.error=="","restore "+restored.error)
		if restored.error!="": return
		var owner = restored.plan.footprints[0]
		test(restored.plan.connectors[0].anchor(owner).position.distance_to(original)<.001,"bridge anchor invariant")
		test(ui._replace_plan(separate.plan,"detach") and ui._replace_plan(restored.plan,"restore"),"conversion session")
		var file := temp+".json"
		test(Doc.save(ui.plan,ui.catalog,file)=="","save")
		var loaded := Doc.read(ui.catalog,file)
		test(loaded.error=="" and loaded.plan.connectors[0].anchor(loaded.plan.footprints[0]).position.distance_to(original)<.001,"reload bridge")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
		ui.session.undo()
		test(ui.plan.footprints.size()==5,"undo restore")
		ui.session.redo()
		test(ui.plan.footprints.size()==1,"redo restore")
	for i in 4: ui.session.undo()
	test(Doc.revision(ui.plan)==old,"undo four actions")
	var invalid := item.duplicate(true)
	invalid.geometry.coordinates[2] = rect(15,10,10,9)
	test(parse([invalid]).prepare(ui.plan,false,0).added==0,"overlapping voids rejected")

func wing(id:String,box:Rect2,height:float):
	var f := PCGBuildingFootprint.new()
	f.id = id
	f.polygon = Roof.rectangle(box.position,box.end)
	f.floor_height = height
	f.floors = 2
	return f

func stairs():
	var gen := PCGBuildingInteriorGenerator.new()
	var a = wing("A",Rect2(0,0,12,12),2.6)
	var b = wing("B",Rect2(12,0,12,12),4.8)
	var result := gen.build([a,b])
	test(result.connections==1,"shared landing 2.6 to 4.8")
	if result.connections:
		var step = result.root.get_node("FloorSteps_A_B_0")
		test(step.get_meta("zone")[0].x>=12. and step.get_child_count()>0,"ascend on upper side")
		var slab = result.root.get_node("Floor_B_0_1")
		test(slab.get_meta("openings").has(step.get_meta("zone")) and slab.get_child_count()>0,"upper stairwell cut")
	result.root.free()
	var pad := gen._safe_landing(a,b)
	var opposite := gen._safe_landing(b,a)
	test(not pad.is_empty() and pad[0].distance_to(opposite[-1])<.001,"same portal both ways")
	var shallow = wing("B",Rect2(12,0,5.6,20),6.6)
	pad = gen._safe_landing(a,shallow)
	test(not pad.is_empty(),"automatically relocated portal")
	if pad.is_empty(): return
	var folded := gen._through_wall(pad,a,shallow,2.6,6.6,4.)
	test(folded.get("folded",false) and folded.has("entry"),"short bay folded return")
	a.interior_design.walls = [Routes.encode(a,Vector2(11,0),Vector2(11,12))]
	var manual = a.interior_design.duplicate(true)
	test(Routes.solve(a).error=="","valid blocking partition")
	var blocked := gen.build([a,b])
	test(blocked.connections==0 and not blocked.root.get_meta("route_warnings").is_empty(),"blocked route warned")
	test(a.interior_design==manual,"manual wall protected")
	blocked.root.free()
