extends SceneTree

var ui
var failures: Array[String] = []
var output_dir := "user://road-pilot-mainview-%d-%d" % [OS.get_process_id(),Time.get_ticks_usec()]

func _initialize():
	call_deferred("run")

func check(value: bool,label: String):
	if not value: failures.append(label)

func click(position: Vector2,button := MOUSE_BUTTON_LEFT):
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position=position; event.global_position=position; event.button_index=button; event.pressed=pressed
		root.push_input(event,true)
		await process_frame

func run():
	if DisplayServer.get_name()=="headless": quit(0); return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_dir))
	root.size=Vector2i(1440,900)
	ui=load("res://scenes/building_workbench.tscn").instantiate()
	ui.plan=PCGBuildingPlan.new()
	root.add_child(ui)
	await process_frame
	await process_frame
	if ui.road_height_spin==null or ui.ground_road_tools==null:
		failures.append("workbench road controls did not initialize")
		finish()
		return
	ui.camera_target=Vector3(0,3,0); ui.camera_yaw=.6; ui.camera_pitch=.45; ui.camera_distance=35; ui._update_camera()
	ui.road_kind_option.select(3)
	ui.road_kind_option.item_selected.emit(3)
	ui._begin_road_drawing()
	for point in [Vector3(-10,6,0),Vector3(0,6,0),Vector3(10,6,5)]:
		await click(ui.camera.unproject_position(point))
	await click(ui.camera.unproject_position(Vector3(10,6,5)),MOUSE_BUTTON_RIGHT)
	check(ui.road_candidate!=null and ui.road_candidate.points.size()==3,"main viewport clicks create 3D road")
	if ui.road_candidate==null:
		finish()
		return
	check(ui.road_candidate.heights==PackedFloat32Array([6.,6.,6.]),"main viewport uses requested elevation")
	var before: float = ui.road_candidate.point_height(1)
	var grip := {}
	for item in ui.road_gizmos.grips:
		if item.kind=="height" and item.index==1: grip=item
	if not grip.is_empty():
		var start: Vector2 = ui.camera.unproject_position(grip.position)
		var down := InputEventMouseButton.new(); down.position=start; down.global_position=start; down.button_index=MOUSE_BUTTON_LEFT; down.pressed=true
		root.push_input(down,true); await process_frame
		var motion := InputEventMouseMotion.new(); motion.position=start+Vector2(0,-40); motion.global_position=motion.position; motion.relative=Vector2(0,-40); motion.button_mask=MOUSE_BUTTON_MASK_LEFT
		root.push_input(motion,true); await process_frame
		var up := InputEventMouseButton.new(); up.position=motion.position; up.global_position=motion.position; up.button_index=MOUSE_BUTTON_LEFT; up.pressed=false
		root.push_input(up,true); await process_frame
	check(ui.road_candidate.point_height(1)>before,"real vertical drag raises road node")
	await capture("road_mainview_preview")
	ui._apply_road()
	await process_frame
	check(ui.plan.ground_roads.size()==1 and ui.road_root.get_child_count()>=1,"3D road applies with rendered deck")
	ui.undo_redo.undo(); await process_frame
	check(ui.plan.ground_roads.is_empty(),"3D road undo")
	ui.undo_redo.redo(); await process_frame
	check(ui.plan.ground_roads.size()==1,"3D road redo")
	await capture("road_mainview_applied")
	finish()

func capture(name: String):
	await process_frame; await process_frame
	RenderingServer.force_draw(true)
	var path := ProjectSettings.globalize_path(output_dir.path_join(name+".png"))
	var error := root.get_texture().get_image().save_png(path)
	check(error==OK and FileAccess.file_exists(path),"capture "+name)

func finish():
	print("ROAD_WORKBENCH_GRAPHICAL: %s failures=%s" % ["PASS" if failures.is_empty() else "FAIL",str(failures)])
	quit(0 if failures.is_empty() else 1)
