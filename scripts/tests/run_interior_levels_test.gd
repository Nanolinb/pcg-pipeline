extends SceneTree

const Routes = preload("res://scripts/building/interior_routes.gd")
const Doc = preload("res://scripts/building/plan_document.gd")
var checks := 0
var failures := 0
var ui
var graphical := DisplayServer.get_name()!="headless"

func _initialize():
	call_deferred("run")

func check(passed: bool, label: String):
	checks += 1
	if not passed:
		failures += 1
		printerr("FAIL ",label)

func capture(key: String):
	await process_frame
	await process_frame
	if graphical:
		RenderingServer.force_draw(true)
		var image := root.get_texture().get_image()
		check(image.save_jpg(OS.get_environment("TMPDIR").path_join("pcg-"+key+".jpg"),.95)==OK,key)

func sample(w := 12.,d := 9.) -> PCGBuildingFootprint:
	var f := PCGBuildingFootprint.new()
	f.id = &"Studio"
	f.polygon = PackedVector2Array([Vector2.ZERO,Vector2(w,0),Vector2(w,d),Vector2(0,d)])
	f.floors = 3
	f.floor_height = 3.
	return f

func winding(mesh: Mesh,label: String):
	var arrays := mesh.surface_get_arrays(0)
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in range(0,idx.size(),3):
		var a := vertices[idx[i]]
		var cross := (vertices[idx[i+1]]-a).cross(vertices[idx[i+2]]-a)
		check(cross.dot(normals[idx[i]])<0,label+" clockwise triangle "+str(i))

func hit(mesh: Mesh,point: Vector3,direction: Vector3) -> bool:
	var faces := mesh.get_faces()
	for i in range(0,faces.size(),3):
		var result: Variant = Geometry3D.ray_intersects_triangle(point,direction,faces[i],faces[i+1],faces[i+2])
		if result!=null and point.distance_to(result)<2.0:
			return true
	return false

func ray(a: Vector3,b: Vector3) -> Dictionary:
	return root.world_3d.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,b))

func geometry():
	var f := sample()
	var port := {"s0":4.,"s1":6.,"y0":0.,"y1":2.1,"edge_index":0}
	for fused in [true,false]:
		f.wall_panels_fused = fused
		var result: Dictionary = ui.generator._build_single(f,"test",ui.catalog,[],[],null,[],true,[port])
		check(result.errors.is_empty(),"build "+str(result.errors))
		var building: Node3D = result.root
		var inner := building.get_node("InnerWalls") as MeshInstance3D
		winding(inner.mesh,"inside")
		winding(building.get_node("WallRevealsAndCaps").mesh,"reveal")
		if fused:
			winding(building.get_node("OuterWalls").mesh,"outside")
		check(not hit(inner.mesh,Vector3(5,1,1),Vector3.FORWARD),"port open")
		check(hit(inner.mesh,Vector3(2,.25,1),Vector3.FORWARD),"solid inside")
		building.position.x = 50
		root.add_child(building)
		await physics_frame
		await physics_frame
		var inside := ray(Vector3(52,.25,1),Vector3(52,.25,-1))
		var outside := ray(Vector3(52,.25,-1),Vector3(52,.25,1))
		check(not inside.is_empty() and absf(inside.position.z-.18)<.001,"inner collision")
		check(not outside.is_empty() and absf(outside.position.z)<.001,"outer collision")
		check(ray(Vector3(55,1,1),Vector3(55,1,-1)).is_empty(),"no invisible barrier at port")
		building.free()
	var compact := sample(4.,3.)
	var stair: Dictionary = Routes.solve(compact).stair
	check(stair.get("folded",false),"return stair fits")
	if not stair.is_empty():
		var parts := Routes.flight_parts(stair,0.,3.)
		var last := 0.
		for part in parts:
			var y: float = part.center.y+part.size.y*.5
			check(y>=last-.0001 and y-last<=.18001,"continuous rise")
			last = y
		check(is_equal_approx(last,3.),"landing")
	check(Routes.solve(sample(2.,2.)).warning.contains("1F"),"small footprint warning")
	for bad in [{"-1":{"stairs":[]}},{"2":{"stairs":[1000,2000,6000,2000]}},{"1":{"walls":[null]}},{"0":{"seed":1}},{"3":{"walls":[]}}]:
		f.interior_design.levels = bad
		check(Routes.solve(f).error!="","invalid level")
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

func run():
	ui = load("res://scenes/building_workbench.tscn").instantiate()
	ui.project_path = "user://interior_test_%d.json" % Time.get_ticks_usec()
	root.add_child(ui)
	await process_frame
	hall_clearances()
	await dialog_history()
	await partition_checks()
	await geometry()
	await more_checks()
	var plan := PCGBuildingPlan.new()
	plan.footprints.append(sample())
	check(ui._replace_plan(plan,"test"),"fixture "+ui.status_label.text)
	ui._select_footprint(&"Studio")
	await process_frame
	var tools = ui.floor_tools
	var original: Vector3 = ui.camera_target
	ui.floor_tab.pressed.emit()
	await process_frame
	check(tools.visible and ui.plan_editor.floor_tools==tools,"inline editor")
	tools._use(2)
	# Let the window settle after switching fixtures and changing the toolbar.
	await process_frame
	await process_frame
	await pointer(Vector2(2,2),Vector2(8,2))
	check(tools.layout.stair.get("a",Vector2.ZERO).is_equal_approx(Vector2(2,2)),
		"first floor pointer "+str(tools.layout.stair)+" "+tools.hint.text)
	tools.select_level(1)
	await pointer(Vector2(9,7),Vector2(3,7))
	tools._mode("halls")
	await pointer(Vector2(1,4.5),Vector2(11,4.5))
	var with_hall := Doc.revision(ui.plan)
	await shortcut(root)
	check(tools.layout.halls.is_empty() and tools.level==1,"inline Cmd Z current level")
	await shortcut(root,true)
	check(Doc.revision(ui.plan)==with_hall and tools.layout.halls.size()==1,"inline Cmd Shift Z")
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = ui.plan_editor.global_position+ui.plan_editor.world_to_screen(Vector2(.25,5.25))
	root.push_input(press,true)
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.position = ui.plan_editor.global_position+ui.plan_editor.world_to_screen(Vector2(11.75,5.25))
	root.push_input(drag,true)
	await capture("aisle")
	check(tools.dragging,"preview active")
	await shortcut(root)
	press.pressed = false
	press.position = drag.position
	root.push_input(press,true)
	check(not tools.dragging and Doc.revision(ui.plan)==with_hall,"undo cancels unfinished stroke")
	await pointer(Vector2(.25,5.25),Vector2(11.75,5.25))
	check(tools.layout.halls.size()==2 and absf(tools.layout.halls[1].a.x-.205)<.002,"inline snapped edge")
	await shortcut(root)
	check(Doc.revision(ui.plan)==with_hall,"undo only latest corridor")
	tools._mode("walls")
	await pointer(Vector2(1,3.25),Vector2(5,3.25))
	await pointer(Vector2(6.5,3.25),Vector2(11,3.25))
	await capture("floor")
	var f: PCGBuildingFootprint = ui.plan.footprints[0]
	var solved := Routes.solve(f)
	check(solved.error=="" and solved.levels[1].walls.size()==2 and solved.levels[1].halls.size()==1,"drawing "+tools.hint.text+str(f.interior_design))
	check(solved.levels[0].walls.is_empty() and solved.levels[2].stair.is_empty(),"floor isolation")
	var batch: Dictionary = ui.assets.forecast(ui.plan,ui.building_nodes,ui.catalog)
	check(batch.error=="" and batch.requirements.filter(func(r): return r.family=="partition").size()==2,"different partition lengths")
	var good := Doc.revision(ui.plan)
	await pointer(Vector2(5,1),Vector2(5,8))
	check(Doc.revision(ui.plan)==good,"reject wall through hall")
	ui.undo_redo.undo()
	check(Doc.revision(ui.plan)!=good,"undo")
	ui.undo_redo.redo()
	check(Doc.revision(ui.plan)==good,"redo")
	ui._change_parameter(&"floors",2)
	check(Doc.revision(ui.plan)==good,"do not lose upper flight")
	ui._save_plan()
	var saved := Doc.read(ui.catalog,ui.project_path)
	check(saved.error=="" and Doc.revision(saved.plan)==good,"round trip "+str(saved.error))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ui.project_path))
	var structure: Node3D = ui.building_nodes.Studio.get_node("InteriorStructure")
	for level in [1,2]:
		var slab: MeshInstance3D = structure.get_node("Floor_Studio_0_%d" % level)
		for z in [2.,7.]:
			check(hit(slab.mesh,Vector3(5,1,z),Vector3.DOWN)==(z!=[2.,7.][level-1]),"cut follows lower flight")
	await physics_frame
	await physics_frame
	check(not ray(Vector3(2,3.5,4),Vector3(2,2.5,4)).is_empty(),"slab collision")
	check(ray(Vector3(5,3.5,2),Vector3(5,2.5,2)).is_empty(),"no hidden floor over stair")
	check(not ray(Vector3(5,2.5,2),Vector3(5,1,2)).is_empty(),"tread collision")
	check(not ray(Vector3(2,.5,4),Vector3(2,-.5,4)).is_empty(),"ground collision")
	check(not ray(Vector3(3,4,3),Vector3(3,4,3.6)).is_empty(),"partition blocks")
	check(ray(Vector3(5.75,4,3),Vector3(5.75,4,3.6)).is_empty(),"door gap")
	check(ray(Vector3(3,1,3),Vector3(3,1,3.6)).is_empty(),"no wall below")
	ui.footprint_tab_button.pressed.emit()
	ui._split_selected()
	check(Doc.revision(ui.plan)==good and ui.status_label.text.contains("切分边"),"split across authored flight rolled back")
	check(not tools.visible and ui.camera_target==original,"restore camera")
	var inner: MeshInstance3D = ui.building_nodes.Studio.get_node("InnerWalls")
	var original_material := inner.material_override
	ui._toggle_interior_preview()
	check(inner.material_override==original_material and original_material.transparency==BaseMaterial3D.TRANSPARENCY_DISABLED,"opaque far wall")
	await capture("section")
	ui._toggle_interior_preview()
	if graphical:
		var old_fov: float = ui.camera.fov
		ui.camera.fov = 80.
		ui.camera.position = Vector3(1.5,1.55,7.9)
		ui.camera.look_at(Vector3(5.5,1.45,1.))
		await capture("inside")
		ui.camera.fov = old_fov
	ui.floor_tab.pressed.emit()
	ui.floor_tools.select_level(1)
	await door_checks()
	ui.footprint_tab_button.pressed.emit()
	if graphical:
		ui.camera.fov = 95.
		ui.camera.position = Vector3(6.125,4.48,5.78)
		ui.camera.look_at(Vector3(6.125,4.17,3.25))
		await capture("door-room")
	ui.free()
	await process_frame
	print("INTERIOR_LEVELS: ","PASS" if failures==0 else "FAIL"," checks=",checks," failed=",failures)
	quit(1 if failures else 0)

func more_checks():
	var source := sample()
	var first := sample(6.,9.).polygon
	var second := PackedVector2Array([Vector2(12,0),Vector2(12,9),Vector2(6,9),Vector2(6,0)])
	Routes.edit(source.interior_design,1,"walls",[7000,5500,9000,5500])
	var divided := Routes.split(source,first,second)
	check(divided.error=="" and divided.first.levels["1"].walls.is_empty(),"line assigned once "+divided.error)
	var right := source.duplicate(true) as PCGBuildingFootprint
	right.polygon = second
	right.interior_design = divided.second
	var wall: Dictionary = Routes.solve(right).levels[1].walls[0]
	check(wall.a.is_equal_approx(Vector2(7,5.5)) and wall.b.is_equal_approx(Vector2(9,5.5)),"re-encode in rotated frame")
	var original := Doc.revision(ui.plan)
	ui.floor_tab.pressed.emit()
	await process_frame
	ui.floor_tools.example()
	await process_frame
	check(ui.plan.footprints.size()==4 and ui.floor_tools.level==1 and ui.floor_tools.visible,"append example")
	ui.undo_redo.undo()
	check(Doc.revision(ui.plan)==original,"undo sample")
	ui.footprint_tab_button.pressed.emit()
	var plan := PCGBuildingPlan.new()
	var a := sample(8.,8.)
	var b := sample(8.,8.)
	b.id = &"Annex"
	b.floor_height = 3.4
	b.wall_panels_fused = false
	for i in b.polygon.size():
		b.polygon[i].x += 6
	plan.footprints.assign([a,b])
	check(ui._replace_plan(plan,"fusion"),"fusion plan")
	ui._select_footprint(a.id)
	ui._select_footprint(b.id,true)
	ui._fuse_selected()
	await physics_frame
	await physics_frame
	var owner: Node3D = ui.building_nodes.Annex
	var interior: Node3D = owner.get_node("InteriorStructure")
	check(interior.get_meta("floor_connection_count")>0,"split-level connections")
	check(ray(Vector3(5.,1,4.),Vector3(9.,1,4.)).is_empty(),"both overlapping walls open")
	check(not ray(Vector3(5.,.25,2.),Vector3(9.,.25,2.)).is_empty(),"overlap outside portal remains closed")
	ui._on_section_selected(a.id)
	ui.floor_tab.pressed.emit()
	ui.floor_tools.select_level(1)
	ui.floor_tools._mode("walls")
	await pointer(Vector2(1,4.5),Vector2(4,4.5))
	var parent: PCGBuildingFootprint = ui.plan.footprints[0]
	for section in parent.fused_sections:
		check(section.interior_design.has("levels")==(section.id==a.id),"isolated fusion source")
	ui.footprint_tab_button.pressed.emit()
	ui._separate_selected()
	check(ui.plan.get_footprint(a.id).interior_design.has("levels"),"partition persists after separation")
	var small := sample(4.,3.)
	var model: Dictionary = ui.generator.build_building(small,"test",ui.catalog)
	var slots := preload("res://scripts/district/demand.gd").collect({"root":model.root},ui.catalog,{})
	check(slots.filter(func(slot): return slot.family=="return_stair").size()==2,"two return stairs counted")
	model.root.free()
	for shape in [sample(),PCGBuildingPlan.demo().footprints[0]]:
		for angle in [.0,.3,1.57]:
			var target := shape.duplicate(true) as PCGBuildingFootprint
			for i in target.polygon.size():
				target.polygon[i] = target.polygon[i].rotated(angle)+Vector2(-17,6)
			var result := PCGBuildingMeshFactory.thick_shell(target.normalized_polygon(),target.height(),.18)
			check(result.errors.is_empty(),"rotated shell")
			winding(result.inner,"rotated inner")
			for column in PCGBuildingInteriorGenerator.new()._column_parts(target,[]):
				for i in target.polygon.size():
					var p := Vector2(column.center.x,column.center.z)
					var q := Geometry2D.get_closest_point_to_segment(p,target.polygon[i],target.polygon[(i+1)%target.polygon.size()])
					check(q.distance_to(p)>.29,"column inset at corners")

func partition_checks():
	var f := sample()
	f.floors = 1
	for mm in [0,180,205,250]:
		f.interior_design.walls = [[mm,4000,12000-mm,4000]]
		var route := Routes.solve(f)
		check(route.error=="" and absf(route.walls[0].a.x-.18)<.001 and absf(route.walls[0].b.x-11.82)<.001,"flush "+str(mm))
	var diagonal := Routes.wall_path(f,Vector2(0,3),Vector2(12,6))
	check(not diagonal.is_empty() and diagonal.left and diagonal.right,"diagonal joins")
	var left_hits := 0
	for point in diagonal.zone:
		check(point.x>=.1799 and point.x<=11.8201,"trim entire end faces")
		if absf(point.x-.18)<.001:
			left_hits += 1
	check(left_hits==2,"both sides of diagonal end meet inner face")
	check(Routes.wall_path(f,Vector2(-2,3),Vector2(11,6)).is_empty(),"no pulling distant points through facade")
	var l := PCGBuildingPlan.demo().footprints[0]
	check(Routes.wall_path(l,Vector2(-2,-1.5),Vector2(1.8,.6)).is_empty(),"no shortcut across concave corner")
	var first := sample(6.,9.).polygon
	var second := PackedVector2Array([Vector2(12,0),Vector2(12,9),Vector2(6,9),Vector2(6,0)])
	f.interior_design.walls = [{"line":[7000,4000,12000,4000],"doors":[{"at":2000,"kind":"leaf"}]}]
	var divided := Routes.split(f,first,second)
	check(divided.error=="","split with attached door "+divided.error)
	if divided.error=="":
		var room := f.duplicate(true) as PCGBuildingFootprint
		room.polygon = second
		room.interior_design = divided.second
		var door: Dictionary = Routes.solve(room).walls[0].doors[0]
		check(door.kind=="leaf" and door.a.is_equal_approx(Vector2(8.5,4)),"rotated frame keeps door")
	for invalid in [[],[{}],[{"at":"1000","kind":"leaf"}],[{"at":900,"kind":"bad"}],
			[{"at":500,"kind":"open"}],[{"at":1100,"kind":"leaf"},{"at":2000,"kind":"open"}]]:
		f.interior_design.walls[0].doors = invalid
		check(Routes.solve(f).error!="","reject malformed or conflicting opening "+str(invalid))
	f.interior_design.walls = [{"line":[0,4000,12000,4000],"doors":[{"at":5000,"kind":"open"}]},[5000,2000,5000,6000]]
	check(Routes.solve(f).error!="","door cannot be blocked by second partition")
	f.interior_design.walls = [[0,4000,12000,4000]]
	var edited := f.interior_design.duplicate(true)
	check(Routes.set_door(edited,0,Routes.solve(f).walls,Vector2(6,4),"open",.1)=="" and edited.walls[0] is Array,"override inherited wall only")
	var editor = ui.route_dialog
	editor.edit(f)
	editor._mode("walls")
	await process_frame
	await process_frame
	editor.wall_tools.choose("leaf")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = editor.project(Vector2(6,4))
	editor._drag(click)
	check(editor.solution.walls[0].doors.size()==1 and editor.solution.walls[0].doors[0].kind=="leaf","standard layer door")
	await capture("wall-editor")
	editor._undo()
	check(editor.solution.walls[0].doors.is_empty(),"standard layer undo")
	editor.hide()

func door_checks():
	var tools = ui.floor_tools
	tools._mode("walls")
	tools._clear()
	await pointer(Vector2(.25,3.25),Vector2(12,3.25))
	check(tools.layout.walls.size()==1 and tools.layout.walls[0].left and tools.layout.walls[0].right,"snap in plan")
	var solid := Doc.revision(ui.plan)
	tools.wall_tools.buttons.open.pressed.emit()
	var gap := Vector2(4.5,3.25)
	var leaf := Vector2(7.75,3.25)
	await pointer(gap,gap)
	await physics_frame
	await physics_frame
	check(ray(Vector3(gap.x,4.,3.),Vector3(gap.x,4.,3.6)).is_empty(),"open door passes")
	check(not ray(Vector3(gap.x,5.45,3.),Vector3(gap.x,5.45,3.6)).is_empty(),"lintel remains")
	check(not ray(Vector3(.20,4.,3.),Vector3(.20,4.,3.6)).is_empty(),"contact at inside skin")
	tools.wall_tools.buttons.leaf.pressed.emit()
	await pointer(leaf,leaf)
	await capture("door-plan")
	await physics_frame
	await physics_frame
	var hit_leaf := ray(Vector3(leaf.x,4.,3.),Vector3(leaf.x,4.,3.6))
	check(not hit_leaf.is_empty() and hit_leaf.collider.get_parent().get_meta("structure_kind")=="door_leaf","closed leaf blocks")
	check(tools.layout.walls[0].doors.size()==2,"two holes on one segment")
	var both := Doc.revision(ui.plan)
	var report: Dictionary = ui.assets.forecast(ui.plan,ui.building_nodes,ui.catalog)
	check(report.error=="" and report.requirements.filter(func(r): return r.family=="interior_door_leaf").size()==1,"leaf forecast")
	ui._save_plan()
	var restored := Doc.read(ui.catalog,ui.project_path)
	check(restored.error=="" and Doc.revision(restored.plan)==both,"door save/reload")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ui.project_path))
	await pointer(Vector2(.35,3.25),Vector2(.35,3.25))
	check(Doc.revision(ui.plan)==both,"reject opening too close to end")
	await pointer(gap,gap)
	await physics_frame
	await physics_frame
	check(not ray(Vector3(gap.x,4.,3.),Vector3(gap.x,4.,3.6)).is_empty(),"replace gap with door")
	ui.undo_redo.undo()
	check(Doc.revision(ui.plan)==both,"door undo")
	ui.undo_redo.redo()
	tools.wall_tools.buttons.solid.pressed.emit()
	await pointer(gap,gap)
	await pointer(leaf,leaf)
	check(Doc.revision(ui.plan)==solid,"restore both to solid")
	await physics_frame
	await physics_frame
	check(not ray(Vector3(gap.x,4,3.),Vector3(gap.x,4,3.6)).is_empty(),"restored solid blocks")
	ui.undo_redo.undo()
	ui.undo_redo.undo()
	ui.undo_redo.undo()
	check(Doc.revision(ui.plan)==both,"restore open and closed pair")

func shortcut(target: Window,redo := false,ctrl := false,echo := false):
	var event := InputEventKey.new()
	event.keycode = KEY_Z
	event.physical_keycode = KEY_Z
	event.meta_pressed = not ctrl
	event.ctrl_pressed = ctrl
	event.shift_pressed = redo
	event.pressed = true
	event.echo = echo
	target.push_input(event,true)
	event.pressed = false
	target.push_input(event,true)
	await process_frame

func hall_clearances():
	for use in Routes.AISLE:
		for angle in [0.,.37,1.16]:
			var f := sample()
			f.interior_design.use = use
			var tf := Transform2D(angle,Vector2(.06,.14))
			f.polygon = tf*f.polygon
			var width: float = Routes.AISLE[use]
			for grid in [0.,.25]:
				for i in 4:
					var a := f.polygon[i]
					var b := f.polygon[(i+1)%4]
					var axis := (b-a).normalized()
					var normal := Vector2(-axis.y,axis.x)
					for reverse in [false,true]:
						var start := b if reverse else a
						var end := a if reverse else b
						var stroke := Routes.hall_gesture(f,start+normal*.15,end+normal*.15,grid)
						var route := Routes.line(f,stroke.coords,width)
						var gap: float = (route.a-a).dot(normal)-width*.5-Routes.INSET
						var context := "%s angle %.2f side %d grid %.2f gap %.4f" % [use,angle,i,grid,gap]
						check(stroke.valid and stroke.snapped,"fit "+context)
						check(absf(gap-.025)<.002,"long side "+context)
						check(absf((route.a-start).dot(axis)*(-1 if reverse else 1)-.205)<.002,"tip "+context)
						check(absf(route.a.distance_to(route.b)-(a.distance_to(b)-.41))<.003,"both ends "+context)
	var f := sample()
	f.interior_design.use = "office"
	var corner := Routes.hall_gesture(f,Vector2(0,3),Vector2(12,6))
	var route := Routes.line(f,corner.coords,1.5)
	check(corner.valid and absf(minf(route.zone[0].x,route.zone[3].x)-.205)<.002,"diagonal nearest corner")
	check(not Routes.hall_gesture(PCGBuildingPlan.demo().footprints[0],Vector2(-2,-1.5),Vector2(1.8,.6)).valid,"no clipping through concavity")
	check(not Routes.hall_gesture(f,Vector2(2,3),Vector2(2.2,3)).valid,"reject short stroke")
	var free := Routes.hall_gesture(f,Vector2(2.07,4.),Vector2(8.1,4.),.25)
	check(free.valid and not free.snapped and free.coords==[2000,4000,8000,4000],"interior keeps grid")
	f.interior_design.halls = [[250,4500,11750,4500]]
	check(Routes.solve(f).halls[0].a.is_equal_approx(Vector2(.25,4.5)),"keep authored setback on reload")

func dialog_history():
	var editor = ui.route_dialog
	var source := sample()
	source.floors = 1
	source.interior_design.use = "office"
	var before := Doc.revision(ui.plan)
	editor.edit(source)
	editor._mode("halls")
	await process_frame
	await process_frame
	var points := [Vector2(.1,4.5),Vector2(11.9,4.5)]
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = editor.project(points[0] if down else points[1])
		editor.canvas.gui_input.emit(event)
	var first: Dictionary = editor.section.interior_design.duplicate(true)
	check(first.halls.size()==1 and first.halls[0]==[205,4500,11795,4500],"dialog snapped "+str(first))
	await capture("aisle-dialog")
	editor._clear()
	await shortcut(editor)
	check(editor.section.interior_design==first,"Cmd Z undo clear")
	await shortcut(editor,false,false,true)
	check(editor.section.interior_design==first,"ignore repeated Z")
	await shortcut(editor)
	await shortcut(editor)
	check(editor.section.interior_design.halls.is_empty() and Doc.revision(ui.plan)==before,"local history exhausted")
	editor._apply({"use":"office","halls":[[0,0,10,0]],"stairs":[]})
	await shortcut(editor,true)
	check(editor.section.interior_design==first,"redo preserved after rejected gesture")
	await shortcut(editor,false,true)
	check(editor.section.interior_design.halls.is_empty(),"Ctrl Z")
	await shortcut(editor,true,true)
	check(editor.section.interior_design==first,"Ctrl Shift Z")
	editor._change_use(0)
	await shortcut(editor,true)
	check(editor.section.interior_design.use=="warehouse" and editor.future.is_empty(),"new edit cuts redo branch")
	check(source.interior_design.halls.is_empty() and Doc.revision(ui.plan)==before,"unsubmitted edits isolated")
	editor.hide()
	editor.edit(source)
	check(editor.future.is_empty() and editor.history.is_empty(),"fresh dialog history")
	editor.hide()
	await process_frame
