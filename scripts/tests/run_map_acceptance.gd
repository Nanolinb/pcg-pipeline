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
	await wall_insets()
	stairs()
	regions()
	images()
	limits()
	await roofs()
	await access()
	delivery()
	await dual_views()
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

func regions():
	var panel := ImportPanel.new()
	ui.add_child(panel)
	panel.open(ui)
	var q = preload("res://scripts/map_import/map_query.gd").new()
	panel.add_child(q)
	q.setup(panel)
	q.cache_path = temp+".geojson"
	var tiny := feature("shed",rect(0,0,2.4,2.8),{})
	var measured := feature("known",rect(6,0,2.4,2.8),{"levels":4})
	var tall := feature("height",rect(12,0,2.4,2.8),{"height":9.})
	panel.import_mode.select(1)
	panel.load_data({"type":"FeatureCollection","pcg_units":"m","features":[tiny,measured,tall]},"compact")
	var initial = panel.result.plan
	test(panel.compact.visible and panel.result.compact=={"shed":1} and initial.footprints[0].floors==1,"compact unsourced building")
	test(initial.footprints[1].floors==4 and is_equal_approx(initial.footprints[2].height(),9.),"preserve measured compact heights")
	panel.compact.button_pressed = false
	test(panel.result.plan.footprints[0].floors==3 and initial.footprints[0].floors==1,"opt out only changes draft")
	panel.compact.button_pressed = true
	var newer = parse([feature("shed",rect(0,0,2.4,2.8),{"levels":2})]).prepare(initial,true,0,true)
	test(newer.updated==1 and newer.plan.footprints[0].floors==2,"real floor value supersedes inferred single storey")
	var items := []
	for i in 3: items.append(feature("h"+str(i),rect(12*i+2,2,7,7),{"levels":1}))
	items.append(feature("hangar",rect(8,12,20,5),{"levels":1}))
	var payload := {"type":"FeatureCollection","pcg_units":"m","features":items,"blocks":[rect(0,0,12,20),rect(12,0,12,20),rect(24,0,12,20)],"roads":[[[0,0],[12,20]]]}
	q.accept(payload)
	test(panel.region.blocks.size()==3 and panel.region.roads.size()==1,"road overlay")
	for block in panel.region.blocks: panel.region.apply_region(block,false,false)
	test(panel.result.added==4,"3 blocks one hangar")
	panel.region.apply_region(Roof.rectangle(Vector2(13,1),Vector2(22,10)),true,false)
	test(panel.result.added==3,"subtract parking")
	q.accept({"features":[]})
	test(panel.result.added==3,"empty coverage keeps draft")
	q.restore()
	test(panel.result.added==4 and panel.region.blocks.size()==3,"offline restore")
	q.pid = OS.create_process("/bin/sleep",["20"])
	q.started = Time.get_ticks_msec()-121000
	q._process(0.)
	test(q.pid<0 and "超时" in panel.notice.text and panel.result.added==4,"timeout preserves preview")
	q.pid = OS.create_process("/bin/sleep",["20"])
	q.query()
	test(q.pid<0 and "取消" in panel.notice.text and panel.result.added==4,"cancel preserves preview")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(q.cache_path))
	var shape := feature("U",[[0,0],[24,0],[24,20],[16,20],[16,6],[8,6],[8,20],[0,20],[0,0]],{"levels":1})
	panel.load_data({"type":"FeatureCollection","pcg_units":"m","features":[shape]},"U")
	panel.region.apply_region(Roof.rectangle(Vector2(-2,10),Vector2(26,22)),false,true)
	test(panel.result.added==2 and panel.src.rows[1].key!=panel.src.rows[0].key,"multipart crop")
	var yard := feature("Y",rect(0,0,40,40),{"levels":1})
	yard.geometry.coordinates.append(rect(10,10,10,10))
	panel.load_data({"type":"FeatureCollection","pcg_units":"m","features":[yard]},"Y")
	panel.region.apply_region(Roof.rectangle(Vector2(0,0),Vector2(28,28)),false,true)
	test(panel.src.rows[0].holes.size()==1,"preserve enclosed yard")
	panel.region.apply_region(Roof.rectangle(Vector2(0,0),Vector2(16,28)),false,true)
	test(panel.src.rows[0].holes.is_empty() and panel.src.rows[0].poly.size()==8,"open yard notch")
	if OS.has_environment("PCG_MAP_FIXTURE"):
		var file = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("PCG_MAP_FIXTURE")))
		panel.import_mode.select(1)
		q.accept(file)
		var count:int = panel.result.added
		var before := Doc.revision(panel.result.plan)
		q.restore()
		test(count>0 and Doc.revision(panel.result.plan)==before,"real offline cache")
		var reasons := {}
		for row in panel.result.plan.map_data.pending:
			var issue:String = row.get("reason","")
			reasons[issue] = reasons.get(issue,0)+1
		test(not reasons.has(""),"individual geometry diagnostics")
		print("SAMPLE accepted=",count," pending=",panel.result.plan.map_data.pending.size()," ",reasons)
		test(ui._replace_plan(panel.result.plan,"sample"),"actual 3D "+ui.status_label.text)
		var total := 0
		var rooms := 0
		var walls := 0
		var warnings := 0
		for f in ui.plan.footprints:
			var model:Node3D = ui.building_nodes[f.id]
			var layers := model.find_children("InnerWalls","MeshInstance3D",true,false)
			total += maxi(1,f.fused_sections.size())
			rooms += layers.size()
			walls += model.find_children("WallCollision","StaticBody3D",true,false).size()
			if not model.get_node("InteriorStructure").get_meta("route_warnings").is_empty():
				warnings += 1
		test(rooms==total and rooms==walls,"every section has an inner skin and collision")
		print("BUILD sections=",total," inner_walls=",rooms," collisions=",walls," buildings_with_route_warnings=",warnings)
		if OS.has_environment("PCG_LEGACY"):
			var prior := Doc.read(ui.catalog,OS.get_environment("PCG_LEGACY"))
			test(prior.error=="","legacy map file")
			if prior.error=="":
				var delta = panel.src.prepare(prior.plan,true,0,true)
				var repeat = panel.src.prepare(delta.plan,true,0,true)
				print("MIGRATION old=",prior.plan.footprints.size()," added=",delta.added," updated=",delta.updated," pending=",delta.plan.map_data.pending.size())
				test(delta.plan.footprints.size()==count and delta.updated==0 and delta.plan.map_data.pending.is_empty(),"recover only failed items")
				test(repeat.added+repeat.updated==0 and Doc.revision(delta.plan)==Doc.revision(repeat.plan),"repeat stable migration")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(q.cache_path))
	panel.hide()

func images():
	var panel := ImportPanel.new()
	ui.add_child(panel)
	panel.open(ui)
	var photo = panel.photo
	photo.draft_path = temp+"-draft.json"
	var path := temp+".png"
	var sheet := Image.create(1000,520,false,Image.FORMAT_RGB8)
	sheet.fill(Color.WHITE)
	sheet.save_png(path)
	photo.load_photo(ProjectSettings.globalize_path(path))
	test(photo.contours.is_empty() and panel.get_ok_button().disabled,"blank")
	for rect2 in [Rect2i(0,100,50,70),Rect2i(200,200,24,28),Rect2i(350,200,120,105)]:
		sheet.fill_rect(rect2,Color.BLACK)
	sheet.save_png(path)
	photo.load_photo(ProjectSettings.globalize_path(path))
	photo.width.value = 500
	photo.set_width()
	test(photo.contours.size()==3 and panel.result.added==2,"small and truncated at 500m")
	photo.labels = [{"x":.4,"y":.25*2,"text":"6F"},{"x":.4,"y":.51,"text":"层高3米"},{"x":.41,"y":.46,"text":"檐高18m"},{"x":.42,"y":.46,"text":"总高18米"}]
	photo.rebuild()
	var index = panel.src.rows.find_custom(func(r):return r.props.has("levels"))
	test(index>=0 and panel.src.rows[index].props.levels==6 and panel.src.rows[index].props.height==18 and panel.src.rows[index].props.floor_height==3 and panel.src.rows[index].props.eave_height==18,"four height channels")
	var key = panel.src.rows[index].key
	panel.src.rows[index].selected = false
	var shape = photo.contours[index].duplicate()
	shape[0] += Vector2(4,5)
	test(photo.correct(index,shape),"move image vertex")
	photo.save_draft()
	photo.restore()
	test(photo.contours[index][0].distance_to(shape[0])<.001 and panel.src.rows[index].key==key and not panel.src.rows[index].selected and photo.corrections==1,"draft pixels selection identity")
	var actual := ProjectSettings.globalize_path("res://docs/screenshots/map-import.png")
	photo.load_photo(actual)
	photo.selected_color = photo.source.get_pixel(70,130)
	photo.recognize()
	var hits := 0
	for point in [Vector2(70,130),Vector2(491,180),Vector2(170,410),Vector2(510,410)]:
		if photo.contours.any(func(poly):return Geometry2D.is_point_in_polygon(point,poly)): hits += 1
	print("SCREENSHOT hits=",hits," extracted=",photo.contours.size())
	test(hits==4 and photo.contours.size()==4,"workbench screenshot")
	if OS.has_environment("PCG_OCR_LABELS"):
		photo.labels = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("PCG_OCR_LABELS")))
		photo.rebuild()
		test(panel.result.added==4,"all screenshot buildings accepted")
		test(photo.uncertain.size()==4 and panel.src.rows.all(func(r):return not r.props.has("levels")),"low confidence held")
		photo.approve_labels()
		for row in panel.src.rows:
			var center:Vector2 = Roof.BOUNDS.polygon_bounds(photo.transform.affine_inverse()*row.poly).get_center()
			test(row.props.get("levels")== (1 if center.x<360 else (4 if center.y<300 else 3)),"approved OCR "+row.label)
	var original = ui.plan
	var refs := PCGBuildingPlan.new()
	ui.plan = refs
	var frame := Transform2D(.59,Vector2(42,17)).scaled(Vector2.ONE*.3)
	for contour in photo.contours:
		var f := PCGBuildingFootprint.new()
		f.id = "fixture"+str(refs.footprints.size())
		f.polygon = frame*contour
		refs.footprints.append(f)
	photo.auto_align()
	test((photo.transform*Vector2(111,217)).distance_to(frame*Vector2(111,217))<.01,"rotated reference")
	photo.contours = []
	for i in 4:
		var a := Vector2(50*(i%2),50*floorf(i/2.))
		var poly := Roof.rectangle(a,a+Vector2(20,20))
		photo.contours.append(poly)
		refs.footprints[i].polygon = frame*poly
	var prior = photo.transform
	photo.auto_align()
	test(photo.transform==prior and "重复" in photo.note.text,"ambiguous repeated grid")
	ui.plan = original
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(photo.draft_path))
	panel.hide()

func limits():
	var src = parse([feature("base",rect(0,0,20,20),{"levels":2,"floor_height":3.})])
	src.zones = [Roof.rectangle(Vector2(40,0),Vector2(100,56))]
	src.manual_zones = src.zones.duplicate()
	src.excluded = [Roof.rectangle(Vector2(40,0),Vector2(55,56))]
	src.road_bands = [Roof.rectangle(Vector2(50,20),Vector2(100,27))]
	var blank := PCGBuildingPlan.new()
	var next
	for policy in 3:
		src.populate(blank,0,policy,true)
		test(src.rows.size()>1,"growth proposed")
		for row in src.rows:
			if row.get("estimate",false):
				test(Geometry2D.intersect_polygons(row.poly,src.excluded[0]).is_empty() and Geometry2D.intersect_polygons(row.poly,src.road_bands[0]).is_empty(),"road + park "+str(policy))
		next = src.prepare(blank,false,0)
	test(next.added>1 and Doc.save(next.plan,ui.catalog,temp+".json")=="","save reserved")
	var restored := Doc.read(ui.catalog,temp+".json")
	test(restored.error=="" and restored.plan.map_data.reserved.size()==1 and restored.plan.map_data.growth.size()==1,"persist zones")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(temp+".json"))
	var other := Source.new()
	var f = restored.plan.footprints[-1]
	test(other.placement_error(restored.plan,f,Roof.rectangle(Vector2(52,1),Vector2(66,13)))!="","partial intrusion")
	test(other.placement_error(restored.plan,f,Roof.rectangle(Vector2(60,14),Vector2(80,31)))!="","cross road both edges outside")
	test(other.placement_error(restored.plan,f,Roof.rectangle(Vector2(95,5),Vector2(115,15)))!="","straddle boundary")
	var first = restored.plan.footprints[0]
	restored.plan.map_data.sources[String(first.id)].locks = ["floor_height"]
	var incoming = parse([feature("base",rect(0,0,20,20),{"levels":4,"height":16,"building":"office"})])
	var update = incoming.prepare(restored.plan,true,0,true)
	test(update.updated==1 and update.plan.footprints[0].interior_design.use=="office" and update.plan.footprints[0].floors==2,"independent field despite height conflict")
	var split = parse([feature("base",rect(0,0,10,20),{"levels":3}),feature("new",rect(10,0,10,20),{"levels":3})])
	var diff = split.prepare(restored.plan,true,0,true)
	test(diff.added+diff.updated==0 and restored.plan.footprints[0].floors==2,"split ambiguity")

func roofs():
	var hangar := PackedVector2Array([Vector2.ZERO,Vector2(36,0),Vector2(36,12),Vector2(9,12),Vector2(9,19),Vector2(0,19)])
	var config := {"type":"arch","rise":4.}
	var before := Roof.zones(hangar,config)
	hangar[3].x = 14
	hangar[4].x = 14
	var after := Roof.zones(hangar,config)
	test(before.size()==2 and after.size()==2 and Roof.BOUNDS.polygon_bounds(before[0])==Roof.BOUNDS.polygon_bounds(after[0]),"unchanged arch")
	var rotated := Transform2D(.26,Vector2(200,100))*hangar
	test(Roof.zones(rotated,config).size()==2,"rotation stable auto split")
	var poly := Roof.rectangle(Vector2.ZERO,Vector2(30,20))
	var cuts := [Roof.divider(poly,Vector2(0,6),Vector2(30,14)),Roof.divider(poly,Vector2(12,0),Vector2(12,20))]
	config.merge({"split":"manual","cuts":cuts,"styles":{"0":{"type":"hip"},"2":{"type":"shed"}}})
	var zones := Roof.zones(poly,config)
	test(zones.size()==4,"crossing manual cuts")
	var f = wing("mixed",Rect2(0,0,30,20),3.)
	f.roof = config
	var result = ui.generator.build_building(f,"a",ui.catalog)
	test(result.errors.is_empty(),"mixed mesh "+str(result.errors))
	if result.root:
		var roof = result.root.get_node("RoofSurface")
		var triangles:PackedVector3Array = roof.mesh.get_faces()
		var area := 0.
		for i in range(0,triangles.size(),3):
			area += absf((triangles[i+1]-triangles[i]).cross(triangles[i+2]-triangles[i]).y)*.5
		test(absf(area-600.)<.02,"roof projection "+str(area))
		test(roof.get_meta("roof_areas").size()==3,"area by local type")
		var hull = result.root.get_node("RoofCollision").get_child(0).shape
		test(hull.get_faces().size()==triangles.size(),"collision follows seams")
		result.root.free()
	var plan := PCGBuildingPlan.new()
	plan.footprints.append(f)
	test(ui._replace_plan(plan,"mixed roof"),"mixed roof apply")
	var file := temp+"-mixed.json"
	test(Doc.save(ui.plan,ui.catalog,file)=="" and Doc.revision(Doc.read(ui.catalog,file).plan)==Doc.revision(ui.plan),"mixed roof persisted")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	ui.selected_id = f.id
	var dlg = preload("res://scripts/building/roof_editor.gd").new()
	dlg.edit(ui)
	await process_frame
	test(dlg.cuts.size()==2 and dlg.styles.size()==2,"restore zone editor")
	if DisplayServer.get_name()!="headless":
		await process_frame
		RenderingServer.force_draw(true)
		dlg.get_texture().get_image().save_png(OS.get_environment("TMPDIR").path_join("zones.png"))
	dlg.remove_cut()
	test(dlg.cuts.size()==1 and Roof.zones(poly,dlg.config()).size()==2,"merge by removing divider")
	dlg.hide()

func clearance_probe(model:Node3D,steps:Array,tag:String):
	root.add_child(model)
	model.position = Vector3(1400,0,1500)
	await physics_frame
	await physics_frame
	var space := model.get_world_3d().direct_space_state
	var checked := 0
	var bad := 0
	for part in steps:
		for side in [-.42,0.,.42]:
			var sample:Vector3 = model.global_position+part.center+part.basis*Vector3(0,part.size.y*.5,side*part.size.z)
			var floor_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(sample+Vector3.UP*.04,sample-Vector3.UP*.04))
			var above := space.intersect_ray(PhysicsRayQueryParameters3D.create(sample+Vector3.UP*.02,sample+Vector3.UP*1.998))
			if not above.is_empty() or floor_hit.is_empty():
				bad += 1
				if bad<3: print("BLOCK ",tag," ",sample," floor=",not floor_hit.is_empty()," overhead=",above.get("position")," ",above.get("collider"))
			checked += 1
	test(bad==0 and checked>=12,tag+" clearance "+str(bad)+"/"+str(checked))
	print("PHYSICS ",tag," probes=",checked," blocked=",bad)
	model.free()

func access():
	var f = wing("loft",Rect2(0,0,16,14),3.)
	f.floors = 1
	f.roof = {"type":"gable","rise":4.,"space":"attic"}
	var routes := Routes.solve(f)
	test(routes.error=="","attic available")
	if routes.error!="": return
	var flight:Dictionary = routes.levels[-1].stair
	var steps := Routes.flight_parts(flight,0,3.)
	var exit := Roof.exit_area(flight)
	for i in 8:
		var slice := exit.duplicate()
		slice.size.x = .3
		slice.center += Vector3.UP*3.+exit.basis*Vector3((i-3.5)*.3,0,0)
		steps.append(slice)
	var model = ui.generator.build_building(f,"loft",ui.catalog)
	test(model.errors.is_empty(),"loft mesh")
	if model.root: await clearance_probe(model.root,steps,"attic")
	var port := PCGSkybridgeConnector.new()
	port.floor = 0
	port.id = "exit"
	port.building_id = f.id
	var site := PCGBuildingPlan.new()
	site.footprints.append(f)
	site.connectors.append(port)
	var gesture := Routes.encode(f,Vector2(8,.85),Vector2(8,5.85))
	f.interior_design.levels = {"0":{"stairs":gesture}}
	test(f.validation_errors().is_empty(),"hand stair without bridge")
	test("廊桥" in str(site.validation_errors()) and f.interior_design.levels["0"].stairs==gesture,"protected hand stair near bridge")
	f.interior_design.erase("levels")
	f.roof = {"type":"arch","rise":6.,"space":"attic"}
	site.connectors.clear()
	test(site.validation_errors().is_empty() and f.attic_ports.is_empty(),"clear detached bridge")
	var first := Routes.solve(f)
	if first.error=="":
		var old:Dictionary = first.levels[0].stair
		site.connectors.append(port)
		test(site.validation_errors().is_empty() and f.attic_ports.size()==1,"reserve bridge")
		var updated := Routes.solve(f)
		test(not Routes._free(old,f.attic_ports) and updated.error=="" and Routes._free(updated.levels[0].stair,f.attic_ports),"bridge relocates automatic stair")
	else: test(false,first.error)
	var gen := PCGBuildingInteriorGenerator.new()
	var low = wing("A",Rect2(0,0,12,12),2.6)
	for folded in [false,true]:
		var upper = wing("B",Rect2(12,0,5.6,20) if folded else Rect2(12,0,12,12),6.6 if folded else 4.8)
		var group := PCGBuildingFootprint.new()
		group.id = "joined"
		group.polygon = Geometry2D.merge_polygons(low.polygon,upper.polygon)[0]
		group.fused_sections = [low,upper]
		group.fused_floor_offsets = PackedInt32Array([0,0])
		group.floors = 2
		var pad := gen._safe_landing(low,upper)
		if pad.is_empty():
			test(false,"missing portal")
			continue
		var resolved := gen._through_wall(pad,low,upper,2.6,upper.floor_height,upper.floor_height-2.6)
		var built = ui.generator.build_building(group,"wing",ui.catalog)
		test(built.errors.is_empty() and built.root.get_meta("floor_connection_count")==1,"connected wings "+str(built.errors))
		if built.root: await clearance_probe(built.root,resolved.parts,"return" if folded else "straight")

func bill() -> Dictionary:
	var result:Dictionary = ui.assets.forecast(ui.plan,ui.building_nodes,ui.catalog)
	test(result.error=="" and result.errors.is_empty(),"bill for active project")
	var counts := {}
	for row in result.requirements:
		test(not counts.has(row.key),"distinct asset specification")
		counts[row.key] = row.slots.size()
	return {"total":result.instances,"items":counts,"surfaces":result.procedural,"excluded":result.excluded,
		"inactive":result.inactive,"unavailable":result.unavailable}

func delivery():
	var item := feature("mill",rect(0,0,16,14),{"levels":1,"floor_height":3.,"building":"housing"})
	var start = parse([item]).prepare(ui.plan,false,0)
	test(start.added==1 and ui._replace_plan(start.plan,"first block"),"first delivery")
	var edited = ui.plan.duplicate(true)
	var core = edited.footprints[0]
	core.roof = {"type":"gable","space":"attic","rise":4.}
	var stairs := Routes.encode(core,Vector2(8,3),Vector2(8,8))
	core.interior_design.levels = {"0":{"stairs":stairs}}
	var missing := {"asset":"offline","task":"absent","spec":"inactive","version":"test"}
	edited.bindings["old:removed"] = missing
	test(ui._replace_plan(edited,"manual layout"),"custom loft")
	var broken := feature("invalid",rect(40,0,14,14),{"levels":3,"height":4})
	var held = parse([broken]).prepare(ui.plan,true,0)
	test(held.added==0 and held.plan.map_data.pending.size()==1 and "层高" in held.plan.map_data.pending[0].reason,"pending includes repair reason")
	test(ui._verified_roots.is_empty(),"no staged roots after commit")
	var first := bill()
	test(first.surfaces.attic_slabs==1 and first.inactive==["old:removed"] and first.excluded.size()>=3,"unmatched pins separate from demand")
	var annex := feature("annex",rect(24,0,14,14),{"levels":2,"building":"workshop"})
	var extra = parse([annex]).prepare(ui.plan,true,0)
	test(bill()==first,"draft not counted")
	test(extra.added==1 and ui._replace_plan(extra.plan,"annex"),"neighbor applied")
	var before := bill()
	var stable = ui.building_nodes[core.id]
	annex.properties.levels = 3
	item.properties["roof:shape"] = "hipped"
	item.properties["roof:height"] = 2.
	var update = parse([annex,item]).prepare(ui.plan,true,0,true)
	test(update.updated==1 and ui._replace_plan(update.plan,"revision"),"one changed neighbor "+str(update.issues))
	var after := bill()
	test(ui.building_nodes[core.id]==stable and ui.plan.footprints[0].roof==core.roof,"loft unchanged")
	test(after.total>before.total and after.surfaces.slabs==before.surfaces.slabs+1,"new floor demand")
	var again = parse([item,annex]).prepare(ui.plan,true,0,true)
	var reduced = parse([annex]).prepare(again.plan,true,0,true)
	test(again.added+again.updated==0 and bill()==after and again.plan.footprints.size()==2
		and reduced.added+reduced.updated==0 and Doc.revision(reduced.plan)==Doc.revision(ui.plan),"repeat and smaller range preserve demand and neighboring buildings")
	ui.session.undo()
	test(bill()==before,"restore exact demand on undo")
	ui.session.redo()
	test(bill()==after,"restore exact demand on redo")
	var path := temp+"-delivery.json"
	test(Doc.save(ui.plan,ui.catalog,path)=="","save delivery")
	var loaded := Doc.read(ui.catalog,path)
	test(loaded.error=="","reopen delivery "+loaded.error)
	if loaded.error=="":
		ui.session.undo()
		test(ui._replace_plan(loaded.plan,"reopen") and bill()==after,"reopened exact bill")
		test(ui.plan.footprints[0].interior_design.levels["0"].stairs==stairs and ui.plan.bindings["old:removed"]==missing,"hand edits and missing pin persisted")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

# Inject through the Window, including off-button motion after a drag.
func click_at(v,point:Vector2,button:MouseButton,down:bool,shift:=false,double:=false):
	var ev := InputEventMouseButton.new()
	ev.position = v.global_position+v.world_to_screen(point)
	ev.global_position = ev.position
	ev.pressed = down
	ev.button_index = button
	ev.shift_pressed = shift
	ev.double_click = double
	v.get_window().push_input(ev,true)

func motion(v,point:Vector2,mask:=0):
	var ev := InputEventMouseMotion.new()
	ev.position = v.global_position+v.world_to_screen(point)
	ev.global_position = ev.position
	ev.button_mask = mask
	v.get_window().push_input(ev,true)

func dual_views():
	for large in [false,true]:
		var fixture := PCGBuildingPlan.new()
		fixture.footprints.append(wing("east",Rect2(0,0,10,10),3.))
		fixture.footprints.append(wing("west",Rect2(-13,0,10,10),3.))
		test(ui._replace_plan(fixture,"view"),"view fixture")
		ui._select_footprint(&"east")
		if large: ui._open_detail_window()
		await process_frame
		await process_frame
		var v = ui.detail_plan_editor if large else ui.plan_editor
		v.fit_to_content()
		await process_frame
		var mid := Vector2(5,5)
		var left := Vector2(-8,5)
		var before := Doc.revision(ui.plan)
		var tag := "large " if large else "small "
		motion(v,left)
		for down in [true,false]: click_at(v,left,MOUSE_BUTTON_LEFT,down,true)
		test(ui.selected_ids.size()==2,tag+"shift add")
		var scale:float = v._zoom
		for down in [true,false]: click_at(v,mid,MOUSE_BUTTON_WHEEL_UP,down)
		test(v._zoom>scale,tag+"zoom")
		var initial:Vector2 = v._pan_offset
		click_at(v,mid,MOUSE_BUTTON_RIGHT,true)
		motion(v,mid+Vector2(1,0),MOUSE_BUTTON_MASK_RIGHT)
		click_at(v,mid,MOUSE_BUTTON_RIGHT,false)
		var offset:Vector2 = v._pan_offset
		motion(v,mid)
		test(not v._panning and initial!=offset and offset==v._pan_offset,tag+"pan release")
		v.fit_to_content()
		ui._set_editor_mode(PCGBuildingPlanEditor.InteractionMode.CONNECTOR,"")
		test(not v.outline_bar.visible,tag+"switch bridge")
		ui._set_editor_mode(PCGBuildingPlanEditor.InteractionMode.FOOTPRINT,"")
		ui._select_footprint(&"east")
		await process_frame
		var edge := Vector2(5,10)
		motion(v,edge)
		click_at(v,edge,MOUSE_BUTTON_LEFT,true,false,true)
		click_at(v,edge,MOUSE_BUTTON_LEFT,false)
		await process_frame
		var f = ui.plan.get_footprint(&"east")
		test(f.polygon.size()==5,tag+"insert")
		if f.polygon.size()!=5: continue
		v.handles_button.pressed.emit()
		var grip:Vector2 = edge+f.handles[6]
		motion(v,grip)
		click_at(v,grip,MOUSE_BUTTON_LEFT,true)
		motion(v,grip+Vector2(0,1),MOUSE_BUTTON_MASK_LEFT)
		click_at(v,grip+Vector2(0,1),MOUSE_BUTTON_LEFT,false)
		await process_frame
		var moved := Doc.revision(ui.plan)
		test(absf(f.handles[6].y)>.8,tag+"drag bezier")
		motion(v,mid)
		await process_frame
		test(moved==Doc.revision(ui.plan) and v._drag_vertex<0 and not v._drag_building,tag+"no sticky drag")
		for i in 3:
			var key := InputEventKey.new()
			key.keycode = KEY_Z
			key.meta_pressed = i!=1
			key.ctrl_pressed = i==1
			key.pressed = true
			v.get_window().push_input(key,true)
			await process_frame
		test(Doc.revision(ui.plan)==before,tag+"cmd/ctrl z")
		if large: ui.detail_window.hide()

func wall_insets():
	# Collinear authored edit nodes and tiny changes of bearing must keep
	# their edge identities even if the polygon offset operation adds joints.
	var outline := PackedVector2Array([Vector2.ZERO,Vector2(4,0),Vector2(8,0),Vector2(12,.008),Vector2(12,10),Vector2(0,10)])
	var gate := {"edge_index":1,"s0":1.,"s1":3.,"y0":1.,"y1":2.,"depth":.18}
	for angle in [0.,.37,1.87]:
		var tf := Transform2D(angle,Vector2(-200,115))
		var poly := tf*outline
		var original := poly.duplicate()
		var rooms := FootprintGeometryOps.wall_rooms(poly,.18)
		test(rooms.size()==1 and rooms[0].size()==poly.size(),"preserve source wall indices")
		if rooms.is_empty(): continue
		var room := rooms[0]
		for i in poly.size():
			var dir := (poly[i]-poly[i-1]).normalized()
			test(absf(dir.cross(room[i]-poly[i])-.18)<.0001 and absf(dir.cross(room[i-1]-poly[i-1])-.18)<.0001,"constant thickness")
		var shell := PCGBuildingMeshFactory.thick_shell(poly,3.,.18,[gate])
		test(shell.errors.is_empty() and original==poly,"no exterior rewrite")
		if not shell.errors.is_empty(): continue
		for name in ["outer","inner","details"]:
			var data:Array = shell[name].surface_get_arrays(0)
			var n:int = data[Mesh.ARRAY_VERTEX].size()
			test(data[Mesh.ARRAY_TEX_UV].size()==n and data[Mesh.ARRAY_TEX_UV2].size()==n and data[Mesh.ARRAY_COLOR].size()==n and data[Mesh.ARRAY_TANGENT].size()==n*4,name+" streams")
		var wall := StaticBody3D.new()
		var collision := CollisionShape3D.new()
		collision.shape = shell.combined.create_trimesh_shape()
		wall.add_child(collision)
		root.add_child(wall)
		wall.position.y = 420.
		await physics_frame
		await physics_frame
		var space := wall.get_world_3d().direct_space_state
		for x in [2.,4.5,6.,7.5]:
			var a := tf*Vector2(x,-.35)
			var b := tf*Vector2(x,.55)
			var v := Vector3(a.x,421.5,a.y)
			var w := Vector3(b.x,421.5,b.y)
			var front := space.intersect_ray(PhysicsRayQueryParameters3D.create(v,w))
			var back := space.intersect_ray(PhysicsRayQueryParameters3D.create(w,v))
			if x==6.:
				test(front.is_empty() and back.is_empty(),"through opening in authored edge")
			else:
				test(not front.is_empty() and not back.is_empty() and absf(front.position.distance_to(back.position)-.18)<.0003,"solid on both sides")
		wall.free()
	var thin := feature("thin",[[0,0],[6,0],[6,3],[10,3],[10,0],[16,0],[16,7],[10,7],[10,3.2],[6,3.2],[6,7],[0,7],[0,0]],{"levels":1})
	var safe := feature("safe",rect(20,0,10,9),{"levels":2})
	var mix = parse([thin,safe]).prepare(ui.plan,false,0)
	test(mix.added==1 and mix.plan.map_data.pending.size()==1 and mix.plan.map_data.pending[0].key=="thin","disconnected inner shell stays pending")
	var old:Dictionary = mix.plan.map_data.pending[0]
	var retry = parse([safe])
	var resolved := {"source":retry.source,"geometry":safe.geometry.coordinates,"properties":safe.properties,"key":safe.id}
	var foreign := resolved.duplicate(true)
	foreign.source = "other"
	var unrelated := resolved.duplicate(true)
	unrelated.geometry = [rect(50,20,10,10)]
	var held := PCGBuildingPlan.new()
	held.map_data = {"version":1,"origin":[],"pending":[old,resolved,foreign,unrelated],"sources":{}}
	var recovered = retry.prepare(held,true,0,true)
	test(recovered.plan.map_data.pending==[old,foreign,unrelated] and held.map_data.pending.size()==4,"clear only matching legacy failure on successful retry")
	var court := feature("skew",rect(0,0,60,50),{"levels":2,"floor_height":3.9,"building":"office","roof_shape":"gabled"})
	court.geometry.coordinates.append_array([rect(12,10,15,10),rect(12.005,26,15,10)])
	var block = parse([court]).prepare(ui.plan,false,0)
	test(block.added==1 and block.plan.footprints[0].is_fused(),"avoid sliver between slightly misaligned courtyards")
	if block.added!=1:return
	var owner = block.plan.footprints[0]
	owner.seed = 77
	var area := 0.
	for wing in owner.fused_sections:
		area += PCGBuildingFootprint.signed_area(wing.normalized_polygon())
		for pt in [Vector2(20,15),Vector2(20,31)]:
			test(not Geometry2D.is_point_in_polygon(pt,wing.normalized_polygon()),"courtyard remains empty")
	test(absf(area-2700)<.01,"net area of skew courtyard")
	var separated := Yard.convert_wings(block.plan,owner.id)
	if separated.error!="":
		test(false,separated.error)
		return
	var path := temp+"-detached.json"
	test(Doc.save(separated.plan,ui.catalog,path)=="","save detached")
	var saved := Doc.read(ui.catalog,path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	test(saved.error=="","read detached")
	if saved.error!="":return
	saved.plan.footprints[0].floor_height = 4.1
	var joined := Yard.convert_wings(saved.plan,separated.id)
	test(joined.error=="","rejoin after editing wing "+joined.error)
	if joined.error!="":return
	var restored = joined.plan.get_footprint(owner.id)
	test(restored.polygon==owner.polygon and restored.roof==owner.roof and restored.seed==77 and is_equal_approx(restored.floor_height,3.9) and restored.interior_design.use=="office","parent envelope and metadata")
	test(is_equal_approx(restored.fused_sections[0].floor_height,4.1),"live wing edit survives")
