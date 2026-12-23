extends SceneTree

const Doc = preload("res://scripts/building/plan_document.gd")
const ImportDialog = preload("res://scripts/map_import/map_panel.gd")
const Source = preload("res://scripts/map_import/map_source.gd")
const EXAMPLE = "res://assets/map_samples/factory.geojson"
var failures := 0
var checks := 0

func _initialize():
	call_deferred("run")

func check(ok:bool,msg:String):
	checks += 1
	if not ok:
		printerr("FAIL ",msg)
		failures += 1

func run():
	var data = JSON.parse_string(FileAccess.get_file_as_string(EXAMPLE))
	var ui = load("res://scenes/district_workbench.tscn").instantiate()
	root.add_child(ui)
	await process_frame
	var initial := Doc.revision(ui.plan)
	var count: int = ui.plan.footprints.size()
	var panel := ImportDialog.new()
	ui.add_child(panel)
	panel.open(ui)
	panel.load_data(data,"factory")
	await process_frame
	check(panel.result.added==4 and panel.result.plan.footprints.size()==count+4,"append")
	panel.preview_demand()
	check("规格" in panel.notice.text and not panel.needs_sample(),"asset delta and provided heights")
	panel.refresh()
	check(Doc.revision(ui.plan)==initial,"side effect free")
	if DisplayServer.get_name()!="headless":
		await process_frame
		RenderingServer.force_draw(true)
		panel.get_texture().get_image().save_png(OS.get_environment("TMPDIR").path_join("map.png"))
	var sheet := Image.create(1000,640,false,Image.FORMAT_RGB8)
	sheet.fill(Color.WHITE)
	sheet.fill_rect(Rect2i(150,150,135,95),Color.BLACK)
	sheet.fill_rect(Rect2i(500,125,25,25),Color.BLACK)
	var image_path := "user://map_test_%s.png" % Time.get_ticks_usec()
	sheet.save_png(image_path)
	panel.photo.load_photo(ProjectSettings.globalize_path(image_path))
	check(panel.src.rows.size()==2,"small and large buildings")
	check(panel.needs_sample(),"prompt missing heights")
	panel.photo.labels = [{"x":.22,"y":.3,"text":"6F"}]
	panel.photo.width.value = 200
	panel.photo.set_width()
	check(panel.result.plan.footprints[-1].floors==6 or panel.result.plan.footprints[-2].floors==6,"label association")
	check(is_equal_approx(panel.photo.transform.x.length(),.2),"target width")
	var link = panel.photo.between(Vector2.ZERO,Vector2(500,0),Vector2(3,4),Vector2(3,104))
	check((link*Vector2(100,0)).distance_to(Vector2(3,24))<.001,"rotate and calibrate")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(image_path))
	panel.load_data(data,"factory")
	var region = panel.region
	region.start = Vector2(-27,-17)
	region.apply_region(region.rect(Vector2(0,0)),false,false)
	check(panel.result.added==1,"whole crossing")
	region.start = Vector2(9,11)
	region.apply_region(region.rect(Vector2(21,18)),false,false)
	check(panel.result.added==2,"continuous selection")
	region.apply_region(region.rect(Vector2(21,18)),true,false)
	check(panel.result.added==1,"exclude")
	region.start = Vector2(-28,-18)
	region.apply_region(region.rect(Vector2(-16,9)),false,true)
	check(panel.src.rows[0].poly.size()==4,"rectangular clipping")
	panel.load_data(data,"factory")
	panel.import_mode.select(1)
	panel.select_all(false)
	check(panel.get_ok_button().disabled,"empty selection")
	panel.select_all(true)
	var click := InputEventMouseButton.new()
	click.position = panel.offset+Vector2(10,15)*panel.factor
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	panel._input_map(click)
	check(panel.result.added==3,"exclude by point")
	panel._input_map(click)
	panel.apply()
	await process_frame
	check(ui.plan.footprints.size()==4 and ui.plan.map_data.sources.size()==4,"replace")
	check(ui.plan.footprints[1].floors==4,"source floors")
	var revision := Doc.revision(ui.plan)
	ui.session.undo()
	check(Doc.revision(ui.plan)==initial,"undo restores bridge and original")
	ui.session.redo()
	check(Doc.revision(ui.plan)==revision,"redo")
	var path := "user://test-map-%s.json" % Time.get_ticks_usec()
	check(Doc.save(ui.plan,ui.catalog,path)=="","save")
	var loaded := Doc.read(ui.catalog,path)
	check(loaded.error=="" and Doc.revision(loaded.plan)==revision,"reload source state")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var src := Source.new()
	check(src.parse(data)=="","parse")
	check(src.prepare(ui.plan,true,0).added==0,"duplicate")
	var copy = loaded.plan
	copy.footprints[1].floor_height = 3.75
	var updated = data.duplicate(true)
	updated.features[1].properties["building:levels"] = 6
	updated.features[1].properties.floor_height = 3.6
	updated.features.reverse()
	src.parse(updated)
	var diff = src.prepare(copy,true,0,true)
	check(diff.updated==1 and diff.plan.footprints[1].floors==6 and diff.plan.footprints[1].floor_height==3.75,"three way merge")
	check(src.prepare(diff.plan,true,0,true).updated==0,"repeat")
	copy.map_data.sources[String(copy.footprints[1].id)].locks = ["floors"]
	check(src.prepare(copy,true,0,true).updated==0,"lock")
	copy.footprints.remove_at(1)
	check(src.prepare(copy,true,0,true).added==0,"preserve deletion")
	src.zones = [PackedVector2Array([Vector2(50,0),Vector2(110,0),Vector2(110,42),Vector2(50,42)])]
	src.excluded = [PackedVector2Array([Vector2(50,0),Vector2(77,0),Vector2(77,42),Vector2(50,42)])]
	src.populate(copy,0,0,false)
	check(src.rows.size()>4 and not src.rows[-1].selected,"suggest")
	src.populate(copy,0,1,false)
	check(src.rows.size()==4,"grow only when marked")
	src.populate(copy,0,2,false)
	check(src.rows.size()>4 and src.rows.slice(4).all(func(r):return r.selected and r.poly[0].x>=80),"reserved")
	var hole = data.features[1].duplicate(true)
	hole.id = "court"
	hole.geometry.coordinates.append([[12,-11],[17,-11],[17,-5],[12,-5],[12,-11]])
	data.features.append(hole)
	data.features.append({"geometry":{"type":"Polygon","coordinates":[[[0,0],[5,5],[5,0],[0,5],[0,0]]]}})
	check(src.parse(data)=="" and src.pending.size()==1 and src.rows.size()==5,"hold invalid and court")
	var mixed = src.prepare(ui.plan,false,0)
	check(mixed.plan.map_data.pending.size()==1 and mixed.added==5,"preserve raw")
	var court = mixed.plan.footprints[-1]
	check(court.fused_sections.size()==4,"four wings")
	for section in court.fused_sections:
		check(not Geometry2D.is_point_in_polygon(Vector2(15,-8),section.polygon),"courtyard clear")
	court.fused_sections[0].floor_height = 2.6
	court.fused_sections[1].floor_height = 4.8
	mixed.plan.footprints[0].floor_height = 9.
	mixed.plan.footprints[1].floors = 18
	check(ui._replace_plan(mixed.plan,"court"),"height and courtyard "+ui.status_label.text)
	check(Doc.save(ui.plan,ui.catalog,path)=="" and Doc.read(ui.catalog,path).error=="","height persistence")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var a := PCGBuildingFootprint.new()
	a.id = &"A"
	a.polygon = PackedVector2Array([Vector2.ZERO,Vector2(12,0),Vector2(12,12),Vector2(0,12)])
	a.floors = 2
	a.floor_height = 2.6
	var b = a.duplicate(true)
	b.id = &"B"
	b.floor_height = 4.8
	b.polygon = Transform2D(0,Vector2(12,0))*a.polygon
	var generator := PCGBuildingInteriorGenerator.new()
	var built := generator.build([a,b])
	check(built.connections==1,"2.2 m cross-wing flight")
	var steps = built.root.get_node("FloorSteps_A_B_0")
	check(is_equal_approx(steps.get_meta("from_elevation"),2.6) and is_equal_approx(steps.get_meta("to_elevation"),4.8),"target floor")
	check(steps.get_child_count()>0 and not generator.shared_passages(a,[a,b]).is_empty(),"collision and wall opening")
	built.root.free()
	const Roof = preload("res://scripts/building/roof.gd")
	var factory := PCGBuildingGenerator.new()
	for form in Roof.TYPES:
		a.roof = {"type":form,"angle":25.,"rise":3.}
		var model := factory.build_building(a,"test",ui.catalog)
		check(model.errors.is_empty(),form+" generation")
		if model.root:
			var roof = model.root.get_node_or_null("RoofSurface")
			if form=="flat":
				check(not roof,"flat uses old cap")
			else:
				check(roof and roof.get_meta("roof_area")>=143.99,form+" area")
				check(model.root.has_node("RoofCollision") and model.root.get_node("RoofCollision").get_child(0).shape.backface_collision,form+" collision")
				check(roof.mesh.get_aabb().end.y<=a.height()+3.001,form+" bounded")
			model.root.free()
	a.floor_height = 3
	a.floors = 5
	check(a.height()+Roof.rise(a.roof)==18,"18 m")
	a.roof.rise = 4.
	check(a.height()+Roof.rise(a.roof)==19,"19 m")
	a.roof.total = 18
	check(not a.validation_errors().is_empty(),"total locked")
	var hangar = ui.plan.footprints[0]
	check(Roof.zones(hangar.normalized_polygon(),{"type":"arch"}).size()==2,"L split")
	for wing in court.fused_sections:
		wing.roof = {"type":"arch"}
	check(not Roof.combined(court),"no courtyard cap")
	ui.selected_id = hangar.id
	var dlg = preload("res://scripts/building/roof_editor.gd").new()
	dlg.edit(ui)
	dlg.choices[5].pressed.emit()
	dlg.fields.rise.value = 4.
	await process_frame
	if DisplayServer.get_name()!="headless":
		await process_frame
		RenderingServer.force_draw(true)
		dlg.get_texture().get_image().save_png(OS.get_environment("TMPDIR").path_join("roof.png"))
	var old := Doc.revision(ui.plan)
	dlg.apply()
	await process_frame
	check(ui.plan.footprints[0].roof.get("type")=="arch","arch UI commit")
	var batch = ui.assets.forecast(ui.plan,ui.building_nodes,ui.catalog)
	check(batch.error=="" and batch.procedural.area_m2.arch>0 and batch.procedural.zones>=2,"roof metrics")
	var original_count:int = batch.instances
	var original_node = ui.building_nodes[ui.plan.footprints[0].id]
	var nearby = data.duplicate(true)
	nearby.features = [nearby.features[3].duplicate(true)]
	nearby.features[0].id = "neighbor"
	for xy in nearby.features[0].geometry.coordinates[0]:
		xy[0] += 60
	src.parse(nearby)
	var append = src.prepare(ui.plan,true,0)
	check(append.added==1 and ui._replace_plan(append.plan,"append"),"neighbor commit")
	check(ui.building_nodes[ui.plan.footprints[0].id]==original_node,"retain cached roof")
	var appended_batch = ui.assets.forecast(ui.plan,ui.building_nodes,ui.catalog)
	check(appended_batch.instances>original_count,"added demand")
	var repeat = src.prepare(ui.plan,true,0,true)
	check(repeat.updated+repeat.added==0 and Doc.revision(repeat.plan)==Doc.revision(ui.plan),"incremental idempotent")
	ui.session.undo()
	check(ui.assets.forecast(ui.plan,ui.building_nodes,ui.catalog).instances==original_count,"undo demand")
	check(Doc.save(ui.plan,ui.catalog,path)=="" and Doc.revision(Doc.read(ui.catalog,path).plan)==Doc.revision(ui.plan),"roof persistence")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	ui.session.undo()
	check(Doc.revision(ui.plan)==old,"roof undo")
	const Routes = preload("res://scripts/building/interior_routes.gd")
	a.floors = 1
	a.roof = {"type":"gable","space":"closed","rise":4.}
	for mode in ["closed","open","attic"]:
		a.roof.space = mode
		var built_space := factory.build_building(a,"test",ui.catalog)
		check(built_space.errors.is_empty(),mode+" "+str(built_space.errors))
		if built_space.root:
			var shell = built_space.root.get_node("BuildingCaps")
			check(is_equal_approx(shell.mesh.get_aabb().end.y,3. if mode=="closed" else 0.),mode+" top cap")
			var collision = built_space.root.get_node("WallCollision").get_child(-1)
			check(collision.shape.get_faces().size()==(12 if mode=="closed" else 6),mode+" cap collision")
			var interior = built_space.root.get_node("InteriorStructure")
			check(interior.get_meta("stair_flights")==int(mode=="attic"),mode+" stairs")
			if mode=="attic":
				var slab = interior.get_node("Floor_A_0_1")
				check(slab.get_meta("openings").size()==1 and slab.get_child_count()>0,"attic slab cut and collision")
			built_space.root.free()
	var solved := Routes.solve(a)
	check(solved.error=="" and solved.levels[0].stair.a.x>3,"automatic reposition")
	a.interior_design.levels = {"0":{"stairs":Routes.encode(a,Vector2(6,3),Vector2(6,8))}}
	check(Routes.solve(a).error=="","manual center flight")
	var original_stair = a.interior_design.duplicate(true)
	a.roof.rise = 1.8*6./(6.-.55)
	check("20 cm" in Routes.solve(a).error and a.interior_design==original_stair,"protected stair 20cm deficit "+Routes.solve(a).error)
	a.interior_design.erase("levels")
	a.roof.rise = 1.8
	check(not a.validation_errors().is_empty(),"no solution blocks")
	var gallery = JSON.parse_string(FileAccess.get_file_as_string("res://assets/map_samples/roofs.geojson"))
	src.parse(gallery)
	var roofs = src.prepare(ui.plan,false,0)
	check(roofs.added==6 and ui._replace_plan(roofs.plan,"六类屋顶示例"),"gallery "+str(roofs.issues))
	var totals = ui.assets.forecast(ui.plan,ui.building_nodes,ui.catalog)
	check(totals.procedural.area_m2.size()==6 and totals.procedural.attic_slabs==1,"six categories + one attic")
	var edited = ui.plan.duplicate(true)
	edited.footprints[-1].roof.rise = 5.
	gallery.features[-1].properties["roof:height"] = 6.
	src.parse(gallery)
	var protected = src.prepare(edited,true,0,true)
	check(protected.updated==0 and protected.plan.footprints[-1].roof.rise==5,"roof protection")
	if DisplayServer.get_name()!="headless":
		ui.camera_distance = 96.
		ui.camera_yaw = -.17
		ui.camera_pitch = .66
		ui._update_camera()
		await process_frame
		await process_frame
		RenderingServer.force_draw(true)
		root.get_texture().get_image().save_png(OS.get_environment("TMPDIR").path_join("gallery.png"))
	var geo = {"type":"FeatureCollection","features":[{"id":"test","geometry":{"type":"MultiPolygon","coordinates":[[[[112,30],[112.0002,30],[112.0002,30.0001],[112,30.0001],[112,30]]]]}}]}
	check(src.parse(geo)=="" and src.rows.size()==1,"geographic multipolygon")
	check(absf(src.project([112,30.0001]).y+11.132)<.005,"north and scale")
	check(src.parse(null)!="","invalid")
	if OS.has_environment("PCG_MAP_FIXTURE"):
		var online = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("PCG_MAP_FIXTURE")))
		check(src.parse(online)=="" and src.rows.size()>0,"Overture sample")
		print("ONLINE rows ",src.rows.size()," pending ",src.pending.size()," blocks ",online.blocks.size())
	ui.queue_free()
	await process_frame
	print("MAP_IMPORT: ","PASS" if failures==0 else "FAIL"," checks=",checks)
	quit(0 if failures==0 else 1)
