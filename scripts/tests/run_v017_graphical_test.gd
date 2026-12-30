extends SceneTree

var failures: Array[String] = []
var ui
var output_dir := "user://road-pilot-v017-%d-%d" % [OS.get_process_id(),Time.get_ticks_usec()]

func _initialize():
	call_deferred("run")

func check(ok: bool,label: String):
	if not ok: failures.append(label)

func event_click(position: Vector2,button := MOUSE_BUTTON_LEFT,double := false):
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position=position; event.global_position=position; event.button_index=button
		event.pressed=pressed; event.double_click=double
		root.push_input(event,true)
		await process_frame

func run():
	if DisplayServer.get_name()=="headless":
		print("V017_GRAPHICAL: SKIP requires local renderer")
		quit(0)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_dir))
	root.size = Vector2i(1440,900)
	var plan := PCGBuildingPlan.new()
	var f := PCGBuildingFootprint.new()
	f.id=&"Hangar"; f.polygon=PackedVector2Array([Vector2.ZERO,Vector2(16,0),Vector2(16,10),Vector2(0,10)])
	f.floors=2; f.floor_height=4.5
	plan.footprints.append(f)
	ui=load("res://scenes/building_workbench.tscn").instantiate()
	ui.plan=plan
	root.add_child(ui)
	await process_frame
	await process_frame
	ui._select_footprint(f.id)
	ui.camera_target=Vector3(8,2.8,0); ui.camera_yaw=PI; ui.camera_pitch=.15; ui.camera_distance=24
	ui._update_camera()
	await process_frame
	ui._begin_attachment_placement("gate_industrial")
	var point: Vector2 = ui.camera.unproject_position(Vector3(8,2.5,-.03))
	await event_click(point)
	check(f.custom_attachments.size()==1,"real viewport click places industrial gate")
	if f.custom_attachments.is_empty():
		finish()
		return
	var id: String = f.custom_attachments[0].id
	var before: float = f.custom_attachments[0].width
	var grip := {}
	for item in ui.attachment_gizmos.grips:
		if item.kind=="width" and item.id==id: grip=item
	check(not grip.is_empty(),"width grip projected")
	if grip.is_empty():
		finish()
		return
	var start: Vector2 = ui.camera.unproject_position(grip.position)
	var press := InputEventMouseButton.new()
	press.position=start; press.global_position=start; press.button_index=MOUSE_BUTTON_LEFT; press.pressed=true
	root.push_input(press,true)
	await process_frame
	var motion := InputEventMouseMotion.new()
	motion.position=start+Vector2(70,0); motion.global_position=motion.position; motion.relative=Vector2(70,0)
	motion.button_mask=MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion,true)
	await process_frame
	var release := InputEventMouseButton.new()
	release.position=motion.position; release.global_position=motion.position; release.button_index=MOUSE_BUTTON_LEFT; release.pressed=false
	root.push_input(release,true)
	await process_frame
	check(not is_equal_approx(ui.plan.get_footprint(&"Hangar").custom_attachments[0].width,before),"real drag changes gate width")
	ui.undo_redo.undo()
	await process_frame
	f=ui.plan.get_footprint(&"Hangar")
	check(f.custom_attachments.size()==1 and is_equal_approx(f.custom_attachments[0].width,before),"drag is one undo action")
	ui.undo_redo.redo()
	await process_frame
	f=ui.plan.get_footprint(&"Hangar")
	var door: Dictionary = f.custom_attachments[0]
	var base: float = door.center_y-door.height*.5
	var initial_height: float = door.height
	for item in ui.attachment_gizmos.grips:
		if item.kind=="height" and item.id==id: grip=item
	start = ui.camera.unproject_position(grip.position)
	press.position=start
	press.global_position=start
	root.push_input(press,true)
	await process_frame
	motion.position=start-Vector2(0,48)
	motion.global_position=motion.position
	motion.relative=Vector2(0,-48)
	root.push_input(motion,true)
	await process_frame
	release.position=motion.position
	release.global_position=motion.position
	root.push_input(release,true)
	await process_frame
	check(door.height>initial_height and is_equal_approx(door.center_y-door.height*.5,base),"height grip lifts top only")
	ui.undo_redo.undo()
	await process_frame
	f=ui.plan.get_footprint(&"Hangar")
	check(is_equal_approx(f.custom_attachments[0].height,initial_height),"one undo restores door height")
	await capture("wall_attach")
	await event_click(ui.menu.buttons.roof.get_global_rect().get_center())
	check(ui.menu.pages.roof.visible and not ui.menu.pages.facade.visible,"one active tool category")
	await event_click(ui.menu.buttons.road.get_global_rect().get_center())
	check(ui.menu.pages.road.visible and ui.road_width_spin.is_visible_in_tree(),"road tools and inspector")
	ui.road_policy.select(1)
	ui._begin_road_drawing()
	for world in [Vector2(1,3),Vector2(3,3),Vector2(5,3)]:
		var screen: Vector2 = ui.plan_editor.global_position+ui.plan_editor.world_to_screen(world)
		await event_click(screen)
	var last: Vector2 = ui.plan_editor.global_position+ui.plan_editor.world_to_screen(Vector2(5,3))
	await event_click(last,MOUSE_BUTTON_RIGHT)
	check(ui.road_candidate!=null and ui.plan.ground_roads.is_empty(),"road right-click finishes preview without mutating plan")
	check(not ui.road_preview_result.ok and ui.road_apply.disabled and "附着" in ui.road_status.text,"protect hand-placed gate during retreat")
	ui._cancel_road()
	ui._begin_road_drawing()
	for world in [Vector2(1,-5),Vector2(3,-5),Vector2(5,-5)]:
		ui._append_road_draft_point(world,0.)
	ui._finish_road_drawing()
	ui._apply_road()
	await process_frame
	check(ui.plan.ground_roads.size()==1,"road preview applies")
	ui.undo_redo.undo()
	await process_frame
	check(ui.plan.ground_roads.is_empty(),"road application undo")
	ui.undo_redo.redo()
	await process_frame
	await capture("ground_road_and_groups")
	finish()

func capture(name: String):
	await process_frame
	await process_frame
	RenderingServer.force_draw(true)
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path(output_dir.path_join(name+".png"))
	var error := image.save_png(path)
	print("V017_CAPTURE ",path," error=",error," exists=",FileAccess.file_exists(path)," image=",image.get_size())
	check(error==OK and FileAccess.file_exists(path),"capture "+name+" error="+str(error))

func finish():
	if is_instance_valid(ui): ui.queue_free()
	print("V017_GRAPHICAL: %s failures=%s" % ["PASS" if failures.is_empty() else "FAIL",str(failures)])
	quit(0 if failures.is_empty() else 1)
