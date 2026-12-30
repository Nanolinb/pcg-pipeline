extends SceneTree

const T = preload("res://scripts/building/interior_templates.gd")
const Routes = preload("res://scripts/building/interior_routes.gd")
const Doc = preload("res://scripts/building/plan_document.gd")
var checks := 0
var failed := 0
var ui
var folder := "user://room-test-%d" % Time.get_ticks_usec()

func _initialize():
	call_deferred("run")

func check(ok:bool,label:String):
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ",label)

func building(w:=16.,d:=12.) -> PCGBuildingFootprint:
	var f := PCGBuildingFootprint.new()
	f.id = &"Studio"
	f.polygon = T._rect(Vector2(w,d))
	f.floor_height = 3.
	f.floors = 3
	return f

func run():
	DirAccess.make_dir_recursive_absolute(folder)
	vertical()
	access()
	await interaction()
	for name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	DirAccess.remove_absolute(folder)
	print("ROOM_EDITING: %s checks=%d failed=%d" % ["PASS" if failed==0 else "FAIL",checks,failed])
	quit(0 if failed==0 else 1)

func vertical():
	var f := building()
	var one:Dictionary = T.presets()[3]
	f.interior_design.stairs = [5000,6000,11000,6000]
	var before := f.interior_design.duplicate(true)
	var pin := T.fit(one,f,1,false,0,Vector2(8,6))
	check(pin.error!="","fixed core crosses landing")
	var safe := T.fit(one,f,1,true,0)
	check(safe.error=="","unpin and relocate "+safe.error)
	check(f.interior_design==before,"fit is isolated")
	if safe.error=="":
		check(safe.stats.kept and safe.spec.levels["1"].stairs==before.stairs,"retain authored flight")
		check(safe.stats.skipped>0,"skip conflicting copies")
		f.interior_design = safe.spec
		var solved := Routes.solve(f)
		check(solved.error+solved.warning=="","stack complete")
		for i in 2:
			var flight:Dictionary = solved.levels[i].stair
			check(solved.levels[i+1].incoming==flight,"incoming well")
			for level in [i,i+1]:
				check(Routes._free(Routes._padded(flight,Routes.LANDING),solved.levels[level].walls),"both platforms clear")
		var model:Node3D = PCGBuildingInteriorGenerator.new().build([f]).root
		check(model.get_meta("column_count")>0,"open storeys keep columns")
		for node in model.get_children():
			if node.get_meta("structure_kind")==&"column_grid":
				var shapes := node.find_children("*","CollisionShape3D",true,false)
				check(shapes.size()==1,"column collision")
				for p in shapes[0].shape.get_faces():
					check(p.y<=3.001 or p.y>=5.999,"no columns in furnished level")
			if node.get_meta("structure_kind")==&"corridor":
				check(node.find_children("*","CollisionShape3D",true,false).is_empty(),"corridor overlay has no collision")
		model.free()
	var small := building(4.4,5.5)
	check(T.fit(one,small).error!="","reject loss of automatic upper access")
	var office:Dictionary = T.presets()[1]
	var original := building(19.,10.)
	original.interior_design.stairs = [1000,1000,6500,1000]
	var result := T.fit(office,original)
	check(result.error=="" and result.spec.stairs==original.interior_design.stairs,"original line wins over template")
	if result.error=="":
		original.interior_design = result.spec
		var model:Node3D = PCGBuildingInteriorGenerator.new().build([original]).root
		check(model.get_meta("column_count")==0,"no posts on partitioned standard floors")
		model.free()

func access():
	var office:Dictionary = T.presets()[1]
	for angle in [0.,.38,1.51,PI]:
		var f := building(19.,10.)
		f.polygon = Transform2D(angle,Vector2(18.5,-12.3))*f.polygon
		var raw := T.fit(office,f,1,true,0,null,false)
		var fixed := T.fit(office,f,1,true,0)
		check(raw.error=="" and raw.access.ok==7 and raw.access.missing==2,"shared walls and clipped door loss "+str(angle))
		check(fixed.error=="" and fixed.access.ok==7 and fixed.access.issues==0,"omit blind cells "+str(angle))
		if fixed.error!="" or raw.error!="": continue
		check(fixed.stats.removed==2 and fixed.spec.levels["1"].walls.slice(0,6)==raw.spec.levels["1"].walls.slice(0,6),"core is immutable")
		check(fixed.spec.levels["1"].stairs==raw.spec.levels["1"].stairs,"no relocation in cleanup")
		f.interior_design = fixed.spec
		var solved := Routes.solve(f)
		check(solved.warning+solved.error=="" and T.Access.inspect(f,solved.levels[1]).ok==7,"final stored geometry matches audit")
	var f := building(12.,10.)
	f.floors = 1
	var rectangle := [[3000,3000,8000,3000],[8000,3000,8000,7000],[8000,7000,3000,7000],[3000,7000,3000,3000]]
	var hall := [1000,1500,11000,1500]
	var opening := {"line":rectangle[0],"doors":[{"at":2600,"kind":"open"}]}
	f.interior_design.walls = rectangle.duplicate(true)
	f.interior_design.halls = [hall]
	var inspect := func():
		var solved := Routes.solve(f)
		check(solved.error=="","legal fixture "+solved.error)
		return T.Access.inspect(f,solved)
	check(inspect.call().missing==1,"all solid")
	f.interior_design.walls[0] = opening
	check(inspect.call().ok==1,"door faces corridor")
	f.interior_design.halls = [[1000,8500,11000,8500]]
	check(inspect.call().away==1,"hall behind room")
	f.interior_design.halls = [[1000,1500,5100,1500]]
	check(inspect.call().away==1,"normal misses short strip")
	f.interior_design.halls = [hall]
	f.interior_design.walls.append([4300,2500,6700,2500])
	check(inspect.call().blocked==1,"intervening wall")
	f.interior_design.walls.pop_back()
	f.interior_design.walls[2] = {"line":rectangle[2],"doors":[{"at":2600,"kind":"leaf"}]}
	var two:Dictionary = inspect.call()
	check(two.ok==1 and two.rooms[0].doors.size()==2,"one qualifying door among two")
	f.interior_design.halls = []
	check(inspect.call().unmarked>0,"no hall gives unknown")
	f.interior_design.halls = [hall]
	f.interior_design.walls = [{"line":[0,4000,12000,4000],"doors":[{"at":8000,"kind":"open"}]},[6000,4000,6000,10000]]
	var split:Dictionary = inspect.call()
	check(split.ok==1 and split.missing==1,"T junction and exterior-bound rooms")
	var sample := building(12.,10.)
	sample.interior_design = {"use":"housing","stairs":[2000,9000,8000,9000],"walls":rectangle.duplicate(true),"halls":[hall],
		"levels":{"1":{"halls":[[1000,7800,11000,7800]]}}}
	sample.interior_design.walls[0] = opening
	var stack := Routes.solve(sample)
	check(stack.error=="","multilevel fixture "+stack.error)
	if stack.error=="":
		var audit := T.Access.report(sample,stack,-1)
		check(audit.affected==["2F"] and audit.level==1 and audit.away==1,"per-floor overrides change orientation check")

func gesture(target,a:Vector2,b:Vector2):
	for i in 3:
		var event:InputEventMouse
		if i==1:
			event = InputEventMouseMotion.new()
		else:
			event = InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = i==0
		event.position = a if i==0 else b
		if target==ui.plan_editor:
			target._gui_input(event)
		else:
			target.gui_input.emit(event)

func option(btn:OptionButton,i:int):
	btn.select(i)
	btn.item_selected.emit(i)

func capture(label:String):
	await process_frame
	await process_frame
	if DisplayServer.get_name()!="headless":
		RenderingServer.force_draw(true)
		check(root.get_texture().get_image().save_png(OS.get_environment("TMPDIR").path_join(label+".png"))==OK,"capture "+label)

func wall_tests():
	var view = ui.plan_editor
	var f := building()
	f.interior_design = {"use":"housing","stairs":[4000,10000,10000,10000],"halls":[],
		"walls":[{"line":[5000,0,5000,7000],"doors":[{"at":3000,"kind":"open"}]},[2000,7000,14000,7000]],
		"levels":{"1":{"walls":[[11000,0,11000,7000]]}}}
	var plan := PCGBuildingPlan.new()
	plan.footprints.append(f)
	check(ui._replace_plan(plan,"联动测试"),"wall plan")
	ui._select_footprint(f.id)
	view.fit_to_content()
	var before := Doc.revision(ui.plan)
	gesture(view,view.world_to_screen(Vector2(8,0)),view.world_to_screen(Vector2(9,-1)))
	var moved = ui.plan.get_footprint(f.id)
	check(moved.polygon[0]==Vector2(0,-1) and moved.polygon[1]==Vector2(16,-1),"outer normal drag "+str(moved.polygon))
	var solved := Routes.solve(moved)
	check(absf(solved.walls[0].a.y+.82)<.003 and absf(solved.levels[1].walls[0].a.y+.82)<.003,"standard and floor wall follow")
	check(absf(solved.walls[0].doors[0].a.y-2.5)<.002 and absf(solved.stair.a.y-10)<.002,"door and stairs stay in place")
	ui.undo_redo.undo()
	check(Doc.revision(ui.plan)==before,"exterior undo")
	ui.undo_redo.redo()
	await capture("outer-slide")
	ui.floor_tab.pressed.emit()
	await process_frame
	var floor_ui = ui.floor_tools
	floor_ui._mode("walls")
	floor_ui.wall_tools.choose("slide")
	gesture(view,view.world_to_screen(Vector2(8,7)),view.world_to_screen(Vector2(9,8)))
	check(absf(floor_ui.layout.walls[0].b.y-8)<.002 and absf(floor_ui.layout.walls[1].a.y-8)<.002,"linked T wall "+floor_ui.hint.text)
	var revision := Doc.revision(ui.plan)
	gesture(view,view.world_to_screen(Vector2(8,8)),view.world_to_screen(Vector2(8,10)))
	check(Doc.revision(ui.plan)==revision,"cannot drag across protected stairs")
	floor_ui.leave()
	await process_frame

func interaction():
	ui = load("res://scenes/building_workbench.tscn").instantiate()
	ui.project_path = folder+"/project.json"
	root.add_child(ui)
	await process_frame
	var plan := PCGBuildingPlan.new()
	plan.footprints.append(building())
	check(ui._replace_plan(plan,"test"),"load")
	ui._select_footprint(&"Studio")
	ui._toggle_interior_preview()
	ui.camera_yaw = .25
	ui.camera.size = 17.
	ui._update_camera()
	var cam:Vector3 = ui.camera_target
	var dialog = ui.template_dialog
	dialog.library_path = folder+"/library"
	ui._templates()
	dialog.width_m.value = 16
	dialog.depth_m.value = 12
	dialog._choose(1)
	dialog.omit_blind.button_pressed = false
	check(dialog.result.error=="" and dialog.result.access.missing>0 and dialog.get_ok_button().disabled,"unsafe preview gated")
	await capture("room-audit")
	dialog.keep_issues.button_pressed = true
	check(not dialog.get_ok_button().disabled,"explicit exception")
	dialog.omit_blind.button_pressed = true
	check(not dialog.keep_issues.button_pressed and dialog.result.access.issues==0,"automatic correction and reset exception")
	await capture("room-fixed")
	dialog._blank()
	await process_frame
	await process_frame
	var edit = dialog.editor
	var tools = edit.rooms
	edit._mode("halls")
	gesture(edit.canvas,edit.project(Vector2(1,8)),edit.project(Vector2(15,8)))
	edit._mode("room")
	gesture(edit.canvas,edit.project(Vector2(3,3)),edit.project(Vector2(8,7)))
	check(tools.facing==2 and edit.solution.walls.size()==4,"nearest hall wins over drag direction")
	var hit:Vector2 = edit.project(Vector2(5,5))
	tools.reset()
	gesture(edit.canvas,hit,hit)
	check(not tools.selected.is_empty(),"select existing room")
	if tools.selected.is_empty(): return
	var key := InputEventKey.new()
	key.keycode = KEY_R
	key.pressed = true
	edit.push_input(key)
	check(tools.facing==3 and edit.solution.walls[3].doors.size()==1,"R rotates clockwise")
	for i in 4:
		tools.directions[i+1].pressed.emit()
		check(tools.facing==i and edit.solution.walls[i].doors.size()==1,"choose side")
		for pos in 3:
			option(tools.location,pos)
			check(tools.location.selected==pos,"door preset")
	option(tools.entry,2)
	check(tools.selected.doors.is_empty() and tools.location.disabled,"solid")
	option(tools.entry,1)
	check(tools.selected.doors[0].kind=="leaf","restore leaf")
	var start:Vector2 = tools.selected.doors[0].center
	gesture(edit.canvas,edit.project(start),edit.project(Vector2(6.2,7)))
	check(tools.selected.doors[0].center.distance_to(Vector2(6.2,7))<.002,"drag across wall")
	edit._undo()
	check(tools.selected.doors[0].center.distance_to(start)<.002,"atomic drag undo")
	edit._redo()
	check(tools.facing==2 and tools.location.selected==3,"redo custom")
	var previous:Dictionary = edit.section.interior_design.duplicate(true)
	gesture(edit.canvas,edit.project(Vector2(6,4)),edit.project(Vector2(10,9)))
	check(edit.section.interior_design==previous,"reject hall obstruction")
	gesture(edit.canvas,hit,hit)
	check(edit.status.text.contains("点房间"),"clear old placement errors")
	await capture("room")
	edit.confirmed.emit()
	edit.hide()
	dialog.scope.select(0)
	dialog._refresh()
	check(dialog.result.error=="","fit new room "+dialog.result.error)
	dialog.confirmed.emit()
	dialog.hide()
	await process_frame
	check(ui._interior_preview_id==&"Studio" and ui.camera_target==cam and ui.camera_yaw==.25 and ui.camera.size==17.,"retain custom view")
	check(not ui._interior_material_backup.is_empty(),"replacement transparent")
	ui.undo_redo.undo()
	ui.undo_redo.redo()
	check(ui._interior_preview_id==&"Studio" and ui.camera_target==cam,"redo preview")
	ui.floor_tab.pressed.emit()
	await process_frame
	var floor_ui = ui.floor_tools
	floor_ui.select_level(1)
	floor_ui._mode("room")
	tools = floor_ui.rooms
	var view = ui.plan_editor
	hit = view.world_to_screen(Vector2(5,5))
	gesture(view,hit,hit)
	check(not tools.selected.is_empty() and tools.facing==2,"reselect template room on 2F")
	if tools.selected.is_empty(): return
	var before := Doc.revision(ui.plan)
	ui._input(key)
	check(tools.facing==3 and Doc.revision(ui.plan)!=before,"room shortcut on floor")
	check(Routes.solve(floor_ui.section).levels[0].walls[2].doors.size()==1,"only second floor")
	var after := Doc.revision(ui.plan)
	ui.undo_redo.undo()
	check(before==Doc.revision(ui.plan) and tools.facing==2,"floor undo")
	ui.undo_redo.redo()
	check(after==Doc.revision(ui.plan) and tools.facing==3,"floor redo")
	await capture("room-floor")
	gesture(view,view.world_to_screen(Vector2(8,5)),view.world_to_screen(Vector2(9,5)))
	check(not tools.selected.is_empty() and absf(floor_ui.layout.walls[1].a.x-9)<.002 and absf(floor_ui.layout.walls[2].a.x-9)<.002,"resize existing room "+floor_ui.hint.text)
	var single := Doc.revision(ui.plan)
	tools.all_floors.pressed.emit()
	var all := Routes.solve(floor_ui.section)
	for layer in all.levels:
		check(layer.walls.size()==4 and layer.walls[3].doors.size()==1 and absf(layer.walls[1].a.x-9)<.002,"apply room to all floors "+floor_ui.hint.text)
	ui.undo_redo.undo()
	check(Doc.revision(ui.plan)==single,"whole building one undo")
	ui.undo_redo.undo()
	check(Doc.revision(ui.plan)==after,"wall slide undo")

	check(Doc.save(ui.plan,ui.catalog,ui.project_path)=="","save")
	var reopen := Doc.read(ui.catalog,ui.project_path)
	check(reopen.error=="" and Doc.revision(reopen.plan)==after,"reopened plan")
	ui.camera_target += Vector3(2.,0.,1.)
	cam = ui.camera_target
	ui._templates()
	dialog._draft(T.presets()[3])
	dialog._refresh()
	check(dialog.result.error=="","floor template fit")
	dialog.confirmed.emit()
	dialog.hide()
	await process_frame
	check(floor_ui.visible and floor_ui.level==1 and ui.camera_target==cam and floor_ui.mode=="room","retain 2F slice and camera")
	floor_ui.leave()
	ui._templates()
	dialog._choose(1)
	dialog.scope.select(1)
	dialog._refresh()
	dialog.confirmed.emit()
	dialog.hide()
	check(ui._interior_preview_id==&"Studio","template from exterior opens review")
	ui._exit_interior_preview()
	ui._edit_routes()
	var standard = ui.route_dialog
	standard._mode("room")
	await process_frame
	tools = standard.rooms
	for angle in [0.,.32,PI*.25,PI*.5,PI*1.25]:
		var one := T.module(T.presets()[3])
		one.polygon = Transform2D(angle,Vector2(4,1))*one.polygon
		standard.edit(one)
		await process_frame
		hit = standard.project(Routes.frame(one)*Vector2(2,3))
		gesture(standard.canvas,hit,hit)
		check(not tools.selected.is_empty(),"reverse winding room on rotated footprint")
		if tools.selected.is_empty(): continue
		var initial:int = tools.facing
		for i in 4:
			standard.push_input(key)
			check(tools.facing==(initial+i+1)%4 and tools.selected.doors[0].edge==posmod(2-i,4),"rotation on reverse winding")
		standard.hide()
	var many := T.module(T.presets()[3])
	many.interior_design.walls[0] = {"line":many.interior_design.walls[0],"doors":[{"kind":"open","at":1500}]}
	standard.edit(many)
	await process_frame
	hit = standard.project(Vector2(2,3))
	gesture(standard.canvas,hit,hit)
	standard.push_input(key)
	check(tools.selected.is_empty() and standard.status.text.contains("多个门") and many.interior_design==standard.section.interior_design,"multi-door protection")
	standard.hide()
	check(ui._interior_material_backup.is_empty(),"no stale material backups")
	await wall_tests()
	ui.queue_free()
	await process_frame
