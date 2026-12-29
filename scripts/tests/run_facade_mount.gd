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
