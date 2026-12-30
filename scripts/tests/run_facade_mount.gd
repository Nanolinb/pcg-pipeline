extends SceneTree

const Doc = preload("res://scripts/building/plan_document.gd")
const T = preload("res://scripts/building/interior_templates.gd")
const Mount = preload("res://scripts/building/facade_mount.gd")
var ui
var tools
var checks := 0
var failed := 0
var path := "user://test-facade-%d.json" % Time.get_ticks_usec()

func _initialize():
	call_deferred("run")

func check(ok:bool,label:String):
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ",label)

func mouse(pos:Vector2,mode:int):
	var event:InputEventMouse
	if mode==1:
		event = InputEventMouseMotion.new()
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
	else:
		event = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = mode==0
	event.position = pos
	event.global_position = pos
	root.push_input(event,true)

func drag(a:Vector2,b:Vector2):
	mouse(a,0)
	mouse(a.lerp(b,.5),1)
	mouse(b,1)
	mouse(b,2)

func current() -> PCGBuildingFootprint:
	return ui.plan.get_footprint(&"Hangar")

func screen(x:float,y:float) -> Vector2:
	return ui.camera.unproject_position(Vector3(x,y,12))

func capture(key:String):
	await process_frame
	await process_frame
	if DisplayServer.get_name()!="headless":
		RenderingServer.force_draw(true)
		check(root.get_texture().get_image().save_png(OS.get_environment("TMPDIR").path_join(key+".png"))==OK,"screenshot")

func probe(x:float,y:float) -> bool:
	var query := PhysicsRayQueryParameters3D.create(Vector3(x,y,13),Vector3(x,y,11.7))
	query.hit_back_faces = true
	return not ui.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func run():
	root.size = Vector2i(1440,900)
	root.content_scale_size = Vector2i(1440,900)
	ui = load("res://scenes/building_workbench.tscn").instantiate()
	ui.project_path = path
	root.add_child(ui)
	await process_frame
	var f := PCGBuildingFootprint.new()
	f.id = &"Hangar"
	f.floors = 1
	f.roof = {"type":"arch","rise":3.,"space":"closed"}
	f.wall_color = Color("818789")
	f.floor_height = 8.
	f.polygon = T._rect(Vector2(18,12))
	var plan := PCGBuildingPlan.new()
	plan.footprints.append(f)
	check(ui._replace_plan(plan,"Hangar"),"setup")
	ui._select_footprint(f.id)
	ui.camera_yaw = .12
	ui.camera_pitch = .21
	ui.camera_distance = 31.
	ui.camera_target = Vector3(9,4,9)
	ui._update_camera()
	ui.menu.buttons.facade.pressed.emit()
	tools = ui.mount_editor
	await process_frame
	await process_frame
	var old := Doc.revision(ui.plan)
	var button:Button = tools.library.hangar_door_basic
	drag(button.get_global_rect().get_center(),screen(9,3))
	await process_frame
	check(current().mounts.size()==1,"button to wall "+tools.message.text+" "+str(button.get_global_rect()))
	if current().mounts.size()==1:
		await placed(old)
	await multilevel()
	await example()
	ui.queue_free()
	await process_frame
	if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
	print("FACADE_MOUNT: %s checks=%d failed=%d" % ["PASS" if failed==0 else "FAIL",checks,failed])
	quit(0 if failed==0 else 1)

func placed(old:String):
	var m:Dictionary = current().mounts[0]
	check(m.edge==2 and m.width==8000 and m.height==5000 and abs(m.at-9000)<2,"real dimensions "+str(m))
	check(ui.building_nodes.Hangar.get_meta("component_count")>0,"components")
	drag(tools._points(current(),m)[4],screen(4,2.5))
	check(abs(current().mounts[0].width-10000)<30,"width grip "+str(current().mounts))
	drag(tools._points(current(),current().mounts[0])[6],screen(9,6.02))
	check(abs(current().mounts[0].height-6000)<30,"height grip")
	ui.undo_redo.undo()
	check(current().mounts[0].height==5000 and current().mounts[0].width==10000,"single undo per gesture")
	ui.undo_redo.redo()
	tools.width_m.value = 11.2
	tools.height_m.value = 6.5
	check(current().mounts[0].width==11200 and current().mounts[0].height==6500,"numeric entry")
	await capture("hangar-door")
	var rev := Doc.revision(ui.plan)
	tools.width_m.value = 30
	tools.height_m.value = 8.5
	check(Doc.revision(ui.plan)==rev and is_equal_approx(tools.height_m.value,6.5),"invalid changes rollback")
	var forecast:Dictionary = ui.assets.forecast(ui.plan,ui.building_nodes,ui.catalog)
	check(forecast.error=="" and forecast.requirements.any(func(row): return row.family=="hangar_door_basic" and row.mm[0]==11200 and row.mm[1]==6500),"demand uses mounted size")
	await physics_frame
	await physics_frame
	check(probe(8.6,3.2),"closed collision")
	tools.opened.button_pressed = true
	await capture("hangar-open")
	await physics_frame
	await physics_frame
	check(not probe(8.6,3.2) and probe(9,7.15),"physics aperture through both walls")
	check(Doc.save(ui.plan,ui.catalog,path)=="","save")
	var read := Doc.read(ui.catalog,path)
	check(read.error=="" and Doc.revision(read.plan)==Doc.revision(ui.plan),"round trip "+read.error)
	var model := ui.building_nodes.Hangar.get_node("WallCollision").get_child(0).shape as ConcavePolygonShape3D
	var faces := model.get_faces()
	for i in range(0,faces.size(),3):
		var hit = Geometry3D.segment_intersects_triangle(Vector3(7,3,13),Vector3(7,3,11),faces[i],faces[i+1],faces[i+2])
		check(hit==null,"no shell triangle over opening")
	tools.clear()
	mouse(screen(9,2),0)
	mouse(screen(9,2),2)
	check(tools.selected==0,"reselect opening")
	drag(tools._points(current(),current().mounts[0])[7],screen(9.8,3.25))
	check(abs(current().mounts[0].at-8200)<20,"center move")
	tools.remove_selected()
	check(Doc.revision(ui.plan)==old,"remove restores original")
	ui.undo_redo.undo()
	check(current().mounts.size()==1,"restore removed mount")
	tools.arm("door_basic")
	mouse(screen(9,1),2)
	check(current().mounts.size()==1,"overlap rejected")
	tools.clear()
	tools.arm("window_basic")
	mouse(screen(2,3),2)
	check(current().mounts.size()==2,"second type")
	ui._change_parameter("wall_panels_fused",false)
	check(ui.building_nodes.Hangar.get_node_or_null("WallPanels")!=null,"panel view")
	await physics_frame
	await physics_frame
	check(not probe(8.6,3.2),"panel aperture")

func blocked(a:Vector3,b:Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(a,b)
	query.hit_back_faces = true
	return not ui.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func slab_at(x:float,z:float,y:float) -> bool:
	return blocked(Vector3(x,y+.25,z),Vector3(x,y-.3,z))

func multilevel():
	var f := PCGBuildingFootprint.new()
	f.id = &"Hangar"
	f.floors = 4
	f.floor_height = 3.2
	f.roof = {"type":"arch","rise":3.,"space":"closed"}
	f.polygon = T._rect(Vector2(18,12))
	f.interior_design.use = "warehouse"
	f.wall_color = Color("808888")
	var next := PCGBuildingPlan.new()
	next.footprints.append(f)
	check(ui._replace_plan(next,"Multi"),"four-storey hangar")
	ui._select_footprint(f.id)
	ui.camera_yaw = .19
	ui.camera_pitch = .11
	ui.camera_distance = 33.
	ui.camera_target = Vector3(9,6.5,9)
	ui._update_camera()
	await process_frame
	await process_frame
	var btn:Button = tools.library.window_basic
	drag(btn.get_global_rect().get_center(),screen(2,7.8))
	check(current().mounts.size()==1,"upper window placement")
	if current().mounts.is_empty(): return
	var win:Dictionary = current().mounts[0]
	check(win.get("level")==2 and abs(win.sill-800)<5,"3F local sill "+str(win))
	drag(tools._points(current(),win)[7],screen(2,11.2))
	check(current().mounts[0].get("level")==3,"drag from 3F to 4F")
	tools.floor_no.value = 2
	tools.sill_m.value = .85
	check(current().mounts[0].get("level")==1 and current().mounts[0].sill==850,"2F numeric sill")
	tools.floor_no.value = 4
	await capture("upper-window")
	var stable := Doc.revision(ui.plan)
	tools.height_m.value = 3
	tools.floor_no.value = 5
	ui._change_parameter("floors",3)
	check(stable==Doc.revision(ui.plan),"invalid window and occupied storey rollback")
	ui._change_parameter("floor_height",3.4)
	var tf := Mount.transform_for(current().normalized_polygon(),current().mounts[0],0.,current().floor_height)
	check(is_equal_approx(tf.origin.y,11.65),"floor height follows anchor")
	ui.undo_redo.undo()
	check(Doc.revision(ui.plan)==stable,"parameter undo keeps window")
	tools.clear()
	mouse(screen(2,11.05),0)
	mouse(screen(2,11.05),2)
	check(tools.selected==0,"reselect upper window")
	drag(tools._points(current(),current().mounts[0])[6],screen(2,12.05))
	check(abs(current().mounts[0].height-1600)<20,"resize relative to 4F")
	tools.clear()
	drag(btn.get_global_rect().get_center(),screen(2,4.7))
	check(current().mounts.size()==2,"vertically stacked windows")
	tools.clear()
	drag(tools.library.hangar_door_basic.get_global_rect().get_center(),screen(9,3))
	check(current().mounts.size()==3,"cross-storey gate "+tools.message.text+" "+ui.status_label.text)
	if current().mounts.size()!=3: return
	check(current().mounts[2].height==5000 and tools.gallery_m.visible,"default 5m spans two floors")
	tools.width_m.value = 10.
	tools.height_m.value = 8.6
	tools.gallery_m.value = 2.8
	tools.opened.button_pressed = true
	check(Mount.Hangar.width_mm(current())==2800 and current().mounts[2].height==8600,"gallery input")
	await capture("hangar-gallery")
	var before := Doc.revision(ui.plan)
	tools.height_m.value = 3.
	await physics_frame
	await physics_frame
	check(not tools.gallery_m.visible and slab_at(9,6,3.2) and slab_at(9,10.7,3.2),"lowering gate restores slab")
	tools.height_m.value = 8.6
	check(tools.gallery_m.visible and Doc.revision(ui.plan)==before,"raising restores stored gallery")
	tools.gallery_m.value = 7.
	check(Doc.revision(ui.plan)==before and is_equal_approx(tools.gallery_m.value,2.8),"reject collapsed void")
	await physics_frame
	await physics_frame
	var root3:Node3D = ui.building_nodes.Hangar
	var interior:Node3D = root3.get_node("InteriorStructure")
	check(interior.get_meta("column_count")==0 and interior.get_meta("slab_count")==3 and interior.get_meta("stair_flights")==3,"cantilevered floors and stair stack")
	check(not blocked(Vector3(9,.4,6),Vector3(9,13.1,6)),"unobstructed to pitched roof")
	check(blocked(Vector3(9,13.1,6),Vector3(9,17,6)),"actual roof intact")
	for i in range(1,4):
		var y := i*3.2
		for x in [5.,8.5,12.]:
			for z in [4.,6.,8.]:
				check(not slab_at(x,z,y),"central void "+str([x,z,y]))
			check(slab_at(x,10.7,y)==(i==3),"door throat clipped only below lintel "+str([x,y]))
		check(slab_at(1.5,6,y) and slab_at(16.5,6,y),"side galleries intact")
		check(root3.get_meta("derived_panels").any(func(panel): return panel.get("edge_index")==2 and panel.floor==i-1 and panel.panel_kind==&"door"),"door panel assignment")
	for y in [1.,3.15,4.8,6.35,8.25]:
		check(not blocked(Vector3(9,y,13),Vector3(9,y,5)),"aircraft clearance "+str(y))
	check(probe(9,8.9),"wall above gate")
	check(Doc.save(ui.plan,ui.catalog,path)=="","save gallery")
	var read := Doc.read(ui.catalog,path)
	check(read.error=="" and Doc.revision(read.plan)==before,"gallery round trip "+read.error)
	ui._change_parameter("wall_panels_fused",false)
	await physics_frame
	await physics_frame
	check(ui.building_nodes.Hangar.has_node("WallPanels"),"multi-level panel view")
	for y in [1.,3.15,4.8,6.35,8.25]:
		check(not blocked(Vector3(9,y,13),Vector3(9,y,5)),"panelized clearance "+str(y))
	var shape := ui.building_nodes.Hangar.get_node("WallCollision").get_child(0).shape as ConcavePolygonShape3D
	var triangles := shape.get_faces()
	for y in [4.7,11.1]:
		var clear := true
		for i in range(0,triangles.size(),3):
			if Geometry3D.segment_intersects_triangle(Vector3(2,y,13),Vector3(2,y,11),triangles[i],triangles[i+1],triangles[i+2])!=null:
				clear = false
				break
		check(clear,"shell behind upper window "+str(y))
	ui.undo_redo.undo()
	check(Doc.revision(ui.plan)==before,"return to fused panels")
	ui.floor_tab.pressed.emit()
	ui.floor_tools.select_level(1)
	await capture("hangar-section")
	ui.floor_tools.leave()
	tools._select(current(),2)
	tools.remove_selected()
	await process_frame
	await physics_frame
	await physics_frame
	check(slab_at(9,6,3.2),"restore solid slab after removal")
	ui.undo_redo.undo()
	check(Doc.revision(ui.plan)==before,"undo restores complete void")
	var copy := current().duplicate(true) as PCGBuildingFootprint
	copy.interior_design.stairs = [4000,6000,11000,6000]
	check(not copy.validation_errors().is_empty(),"preserve manual stair")
	copy.interior_design.stairs = []
	copy.interior_design.levels = {"2":{"walls":[[4000,6000,11000,6000]]}}
	check(not copy.validation_errors().is_empty(),"preserve manual upper partition")
	gallery_geometry(current())

func gallery_geometry(source:PCGBuildingFootprint):
	const Routes = preload("res://scripts/building/interior_routes.gd")
	# Two gates on opposite elevations, different lintel heights. The
	# automatic stair on the rear elevation must move clear of the second.
	for angle in [0.,.38,PI*.5,2.2]:
		var f := source.duplicate(true) as PCGBuildingFootprint
		f.polygon = Transform2D(angle,Vector2(35,-21))*f.polygon
		f.mounts.append({"edge":0,"at":9000,"width":8000,"height":5000,"sill":20,"opened":false,"kind":"hangar_door_basic"})
		var solved := Routes.solve(f)
		check(solved.error+solved.warning=="","automatic re-route "+str(angle)+" "+solved.error)
		if solved.error!="": continue
		var model:Node3D = PCGBuildingInteriorGenerator.new().build([f]).root
		check(model.get_meta("route_warnings").is_empty(),"rotated slab generation")
		for i in 3:
			var flight:Dictionary = solved.levels[i].stair
			check(Routes._free(Routes._padded(flight,Routes.LANDING),solved.levels[i].reserved),"flight and landing outside voids")
			var slab:MeshInstance3D = model.get_node("Floor_Hangar_0_%d" % (i+1))
			var top_area := 0.
			var faces := slab.mesh.get_faces()
			for j in range(0,faces.size(),3):
				var a := faces[j]
				var b := faces[j+1]
				var c := faces[j+2]
				if minf(a.y,minf(b.y,c.y))>.119:
					top_area += (b-a).cross(c-a).length()*.5
			var expected := 17.64*11.64-12.04*6.04
			if i<2: expected -= 10.3*2.8
			if i==0: expected -= 8.3*2.8
			expected -= absf(PCGBuildingFootprint.signed_area(flight.zone))
			check(absf(expected-top_area)<.04,"rotated clipped area "+str([angle,i,top_area,expected]))
		model.free()
	var concave := source.duplicate(true) as PCGBuildingFootprint
	concave.polygon = PackedVector2Array([Vector2.ZERO,Vector2(18,0),Vector2(18,12),Vector2(0,12),Vector2(0,7),Vector2(-5,7),Vector2(-5,0)])
	concave.polygon.remove_at(0)
	for m in concave.mounts: m.edge = 1
	var issues := concave.validation_errors()
	check(issues.is_empty(),"L-shaped footprint "+str(issues))
	if issues.is_empty():
		var model:Node3D = PCGBuildingInteriorGenerator.new().build([concave]).root
		check(model.get_meta("slab_count")==3 and model.get_meta("column_count")==0,"concave gallery")
		model.free()
	var old := source.duplicate(true) as PCGBuildingFootprint
	old.mounts = [old.mounts[0]]
	old.mounts[0].erase("level")
	check(old.validation_errors().is_empty() and is_equal_approx(Mount.hole(old.mounts[0],old.floor_height).y0,.85),"legacy first-floor window")
	var malformed := source.duplicate(true) as PCGBuildingFootprint
	malformed.mounts[0].level = 1.2
	check(not malformed.validation_errors().is_empty(),"reject fractional storey")
	malformed.mounts[0].level = 2
	malformed.mounts[2].gallery_mm = "bad"
	check(not malformed.validation_errors().is_empty(),"reject malformed gallery")


func example():
	var old := Doc.revision(ui.plan)
	var count:int = ui.plan.footprints.size()
	var command := false
	for menu in ui.find_children("*","MenuButton",true,false):
		var popup:PopupMenu = menu.get_popup()
		for i in popup.item_count:
			if popup.get_item_text(i)=="添加四层机库示例":
				popup.id_pressed.emit(popup.get_item_id(i))
				command = true
	check(command and ui.plan.footprints.size()==count+1,"menu appends example "+ui.status_label.text)
	if not command or ui.plan.footprints.size()!=count+1: return
	await process_frame
	var demo:PCGBuildingFootprint = ui.plan.get_footprint(ui.selected_id)
	check(demo.floors==4 and demo.mounts.size()==2 and tools.selected==0 and tools.gallery_m.visible,"focus example gate")
	const Role = PCGBuildingGenerator.Definition.Role
	var nodes := ui.building_nodes[demo.id].get_node("StandardComponents").get_children() as Array
	var residential := [Role.BALCONY,Role.AWNING,Role.WINDOW_DRYING_ROD,Role.ROOF_DRYING_RACK]
	check(not nodes.any(func(n): return n.get_meta("component_role") in residential),"no residential decorations on hangar")
	check(nodes.filter(func(n): return n.has_meta("mount_index")).size()==2,"keep manual hangar components")
	check(demo.mounts[1].level==3 and demo.mounts[0].opened,"example upper window and open gate")
	hangar_ac(demo.id)
	ui.floor_tab.pressed.emit()
	ui.floor_tools.select_level(1)
	check(ui.floor_tools.layout.voids.size()==2,"example gallery and throat")
	ui.floor_tools.leave()
	ui.undo_redo.undo()
	check(Doc.revision(ui.plan)==old,"remove example restores existing plan")

func ac_slots(building: Node) -> Array:
	var slots := []
	for node in building.get_node("StandardComponents").get_children():
		if node.get_meta("component_id")==&"air_conditioner_basic" and not node.get_meta("occluded_by_passage",false):
			slots.append(node.get_meta("host_window_id"))
	return slots

func hangar_ac(id: StringName):
	var panel: VBoxContainer = ui.decoration_panel
	var ac := panel.get_node_or_null("air_conditioner_basic")
	check(ac != null and not panel.has_node("awning_basic"),"hangar offers AC without residential controls")
	if ac==null: return
	var original := ac_slots(ui.building_nodes[id])
	check(original.size()>1,"20 percent samples multiple hangar windows independently")
	check(str(original.size())+" 台" in panel.get_node("HangarStatus").text,"reported AC count")
	ui.attachment_button.button_pressed = false
	check("已隐藏" in panel.get_node("HangarStatus").text,"hidden AC guidance")
	ui.attachment_button.button_pressed = true
	check("已隐藏" not in panel.get_node("HangarStatus").text,"restore AC visibility")
	ac.get_child(0).button_pressed = false
	check(ac_slots(ui.building_nodes[id]).is_empty(),"disabled AC")
	ui.undo_redo.undo()
	check(ac_slots(ui.building_nodes[id])==original,"undo preserves sampled slots")
	panel.get_node("air_conditioner_basic").get_child(2).value = 0
	check(ac_slots(ui.building_nodes[id]).is_empty(),"zero AC density")
	ui.undo_redo.undo()
	panel.get_node("air_conditioner_basic").get_child(2).value = 100
	var full := ac_slots(ui.building_nodes[id])
	check(full.size()>original.size() and original.all(func(slot): return full.has(slot)),"100 percent includes sampled AC slots")
	var windows := {}
	for node in ui.building_nodes[id].get_node("StandardComponents").get_children():
		if node.visible and node.get_meta("component_id")==&"window_basic" and node.has_meta("slot_id"):
			windows[node.get_meta("slot_id")] = true
	check(full.all(func(slot): return windows.has(slot) and int(str(slot).split("_")[2])>0),"AC only on upper automatic windows")
	check(Doc.save(ui.plan,ui.catalog,path)=="","save hangar AC")
	var read := Doc.read(ui.catalog,path)
	check(read.error=="","read hangar AC")
	if read.error=="":
		var built := PCGBuildingGenerator.new().build_plan(read.plan,ui.catalog)
		check(built.errors.is_empty() and ac_slots(built.root.get_node("Building_"+str(id)))==full,"reopen preserves hangar AC slots")
		if built.root: built.root.free()
	ui.undo_redo.undo()
	check(ac_slots(ui.building_nodes[id])==original,"restore 20 percent")
