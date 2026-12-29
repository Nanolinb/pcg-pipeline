extends SceneTree

const T = preload("res://scripts/building/interior_templates.gd")
const Trace = preload("res://scripts/building/interior_template_trace.gd")
const Routes = preload("res://scripts/building/interior_routes.gd")
const Doc = preload("res://scripts/building/plan_document.gd")
var checks := 0
var failures := 0
var folder := "user://test-interior-%d" % Time.get_ticks_usec()
var ui

func _initialize():
	call_deferred("run")

func check(ok: bool,label: String):
	checks += 1
	if not ok:
		failures += 1
		if failures<15:
			printerr("FAIL ",label)

func building(w := 19.,d := 10.) -> PCGBuildingFootprint:
	var f := PCGBuildingFootprint.new()
	f.id = &"Studio"
	f.polygon = T._rect(Vector2(w,d))
	f.floor_height = 3.
	return f

func corner() -> PCGBuildingFootprint:
	var f := building()
	f.polygon = PackedVector2Array([Vector2.ZERO,Vector2(19,0),Vector2(19,6),Vector2(15,10),
		Vector2(4,10),Vector2(4,7),Vector2(2,7),Vector2(2,10),Vector2(0,10)])
	return f

func run():
	DirAccess.make_dir_recursive_absolute(folder)
	prototypes()
	trace()
	geometries()
	await interaction()
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)
	print("INTERIOR_TEMPLATES: %s checks=%d failed=%d" % ["PASS" if failures==0 else "FAIL",checks,failures])
	quit(0 if failures==0 else 1)

func prototypes():
	var f := building()
	for t in T.presets():
		check(T.validate(t)=="",t.name)
		var saved := folder.path_join(t.name+".json")
		check(T.save(t,saved)=="","save")
		var doc := T.read(saved)
		check(doc.error=="" and JSON.stringify(doc.data)==JSON.stringify(t),"round trip")
		var result := T.fit(t,f,-1,false)
		check(result.error=="" and result.plan.walls.size()==t.layout.walls.size(),"core only")
		check(not f.interior_design.has("walls"),"preview isolated")
		check(T.fit(t,building(3.,4.)).error!="","refuse small")
		check(T.fit(t,f,-1,true,0,Vector2.ZERO).error!="","pin must contain core")
	var office: Dictionary = T.presets()[1]
	var narrow := T.fit(office,building(9.,8.))
	var continuous := T.fit(office,f)
	check(continuous.error=="" and continuous.plan.halls.size()==1 and continuous.plan.halls[0].a.distance_to(continuous.plan.halls[0].b)>16,"continuous aisle")
	check(narrow.error=="" and narrow.turn==1,"rotate narrow")
	var exact := T.fit(office,building(7.6,8.4))
	check(exact.error=="" and exact.spec.walls==office.layout.walls,"exact wall and door offsets")
	var bad := office.duplicate(true)
	bad.layout.walls[0]=[0,1,2,"bad"]
	for item in [null,{},bad,T.make("../x",5000,5000,{}),T.make("foo",1000,6000,office.layout),
			T.make("foo",8000,9000,{"levels":{},"use":"office","stairs":[],"halls":[]})]:
		check(T.validate(item)!="","reject malformed")
	f.interior_design = {"use":"housing","stairs":[],"halls":[],"levels":{"2":{"walls":[[0,3000,19000,3000]]}}}
	var extract := T.capture(f,2)
	check(extract.error=="" and extract.data.layout.walls==[[180,3000,18820,3000]],"extract actual tips")
	var fitted := T.fit(office,f,-1,false)
	check(fitted.error=="" and fitted.spec.levels==f.interior_design.levels,"keep floor exceptions")
	var top := T.fit(office,f,2,false)
	check(top.error=="" and top.spec.levels["2"].stairs.is_empty() and top.spec.use=="housing","top floor and scope")
	var bounded := T.fit(office,building(100,100))
	check(bounded.error=="" and bounded.stats.limit and bounded.spec.walls.size()<=32,"bounded")

func trace():
	var image := Image.create(1000,800,false,Image.FORMAT_RGB8)
	image.fill(Color.WHITE)
	check(Trace.trace(image,10.,"office").error!="","blank")
	image.fill_rect(Rect2i(0,0,1000,10),Color.BLACK)
	image.fill_rect(Rect2i(100,496,350,8),Color.BLACK)
	image.fill_rect(Rect2i(550,496,350,8),Color.BLACK)
	image.fill_rect(Rect2i(100,296,800,8),Color("14bba8"))
	image.fill_rect(Rect2i(200,106,600,8),Color("ffa040"))
	image.fill_rect(Rect2i(96,500,8,220),Color.BLACK)
	image.save_png(folder+"/layout.png")
	var read := Trace.trace(image,10.,"office")
	check(read.error=="","trace "+read.error)
	if read.error=="":
		var layout: Dictionary = read.data.layout
		check(layout.walls.size()==2 and layout.walls[0].doors==[{"at":4000,"kind":"open"}],"door")
		check(layout.halls==[[1000,3000,9000,3000]] and layout.stairs==[2000,1100,8000,1100],"colored routes")
		check(T.fit(read.data,building()).error=="","trace to native")

func geometries():
	for angle in [0.,.38,1.51]:
		for turn in 4:
			for t in T.presets():
				var f := corner()
				f.polygon = Transform2D(angle,Vector2(14.5,-2.8))*f.polygon
				var r := T.fit(t,f,-1,true,turn,null,false)
				var clean := T.fit(t,f,-1,true,turn)
				var label := "%s %s %s " % [angle,turn,t.name]
				check(r.error=="",label+r.error)
				if r.error!="":
					continue
				check(r.stats.copies>0 and r.stats.cut>0,label+"copies")
				check(clean.error=="",label+"cleanup")
				if clean.error=="":
					check(clean.access.issues<=r.access.issues and clean.access.ok>=r.access.ok,label+"access")
					check(clean.spec.walls.slice(0,t.layout.walls.size())==r.spec.walls.slice(0,t.layout.walls.size()),label+"original core")
					check(clean.plan.stair==r.plan.stair,label+"stairs protected")
				var count: int = t.layout.walls.size()
				for i in count:
					var item: Variant = t.layout.walls[i]
					check(r.plan.walls[i].doors.size()==(item.doors.size() if item is Dictionary else 0),label+"intact core")
				for wall in r.plan.walls:
					check(Geometry2D.clip_polygons(wall.zone,f.polygon).is_empty(),label+"wall inside")
				if angle==.38 and turn==0:
					f.interior_design = r.spec
					var model: Node3D = PCGBuildingInteriorGenerator.new().build([f]).root
					var parts := 0
					for mesh in model.get_children():
						if mesh.get_meta("structure_kind") not in [&"partition",&"door_leaf"]:
							continue
						parts += 1
						var shapes := mesh.find_children("*","CollisionShape3D",true,false)
						check(shapes.size()==1,label+"collision")
						for pt in shapes[0].shape.get_faces():
							check(Geometry2D.is_point_in_polygon(Vector2(pt.x,pt.z),f.polygon),label+"collision inside")
					check(parts>=count*3,label+"meshes")
					model.free()

func capture(key: String):
	await process_frame
	await process_frame
	if DisplayServer.get_name()!="headless":
		RenderingServer.force_draw(true)
		var image := root.get_texture().get_image()
		check(image.save_jpg(OS.get_environment("TMPDIR").path_join("pcg-"+key+".jpg"),.95)==OK,key)

func interaction():
	ui = load("res://scenes/building_workbench.tscn").instantiate()
	ui.project_path = folder+"/project.json"
	root.add_child(ui)
	await process_frame
	var plan := PCGBuildingPlan.new()
	plan.footprints.append(corner())
	check(ui._replace_plan(plan,"test"),"plan "+ui.status_label.text)
	ui._select_footprint(&"Studio")
	ui.floor_tab.pressed.emit()
	await process_frame
	var before := Doc.revision(ui.plan)
	var dialog = ui.template_dialog
	dialog.library_path = folder+"/user"
	ui._templates()
	dialog._blank()
	await process_frame
	await process_frame
	var edit = dialog.editor
	for down in [true,false]:
		var mouse := InputEventMouseButton.new()
		mouse.pressed = down
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.position = edit.project(Vector2(1,2) if down else Vector2(5,6))
		edit.canvas.gui_input.emit(mouse)
	check(edit.solution.walls.size()==4 and edit.solution.walls[0].doors.size()==1,"drag room with opening")
	edit._erase_at(Vector2(1,4))
	check(edit.solution.walls.size()==3,"erase single segment")
	edit._undo()
	edit._undo()
	check(edit.solution.walls.is_empty(),"room is one action")
	edit._redo()
	edit.confirmed.emit()
	edit.hide()
	check(dialog.data.layout.walls.size()==4 and Doc.revision(ui.plan)==before,"draft only")
	dialog._choose(1)
	check(dialog.scope.selected==2,"floor entry")
	dialog.scope.select(0)
	dialog._refresh()
	check(dialog.result.error=="","display "+dialog.result.error)
	await capture("templates")
	if DisplayServer.get_name()!="headless":
		check(dialog.size.y<=root.size.y,"preview fits window "+str(dialog.size))
	dialog._edit()
	await process_frame
	await capture("template-editor")
	dialog.editor._clear_walls()
	check(dialog.editor.section.interior_design.get("walls",[]).is_empty(),"editor isolation")
	dialog.editor._undo()
	dialog.editor.confirmed.emit()
	dialog.editor.hide()
	check(dialog.data.layout.walls.size()==6 and before==Doc.revision(ui.plan),"local undo")
	dialog.draft_name.text = "Studio B"
	dialog._save()
	check(FileAccess.file_exists(dialog.library_path+"/Studio B.json"),"library")
	dialog._save()
	check(dialog.status.text.contains("同名"),"no overwrite")
	dialog.picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog._file(folder+"/user/Studio B.json")
	check(dialog.data.name=="Studio B","load shared")
	dialog.width_m.value = 10
	dialog._file(folder+"/layout.png")
	check(dialog.data.name=="平面图草稿","trace import "+dialog.status.text)
	dialog._choose(1)
	dialog.scope.select(0)
	dialog._refresh()
	dialog.confirmed.emit()
	dialog.hide()
	await process_frame
	var revision := Doc.revision(ui.plan)
	check(revision!=before and ui.floor_tools.layout.walls.size()>6,"submit "+ui.status_label.text)
	await capture("template-floor")
	ui.undo_redo.undo()
	check(Doc.revision(ui.plan)==before,"one undo")
	ui.undo_redo.redo()
	check(Doc.revision(ui.plan)==revision,"redo")
	check(Doc.save(ui.plan,ui.catalog,ui.project_path)=="","save plan")
	DirAccess.remove_absolute(folder+"/user/Studio B.json")
	DirAccess.remove_absolute(folder+"/user")
	var reopened := Doc.read(ui.catalog,ui.project_path)
	check(reopened.error=="" and Doc.revision(reopened.plan)==revision,"reopen without library")
	dialog.open(null,-1)
	await process_frame
	check(dialog.get_ok_button().disabled and dialog.result.error=="","independent authoring")
	dialog.hide()
	ui.queue_free()
	await process_frame
