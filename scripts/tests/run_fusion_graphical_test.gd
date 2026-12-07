extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var scene: PackedScene = load("res://scenes/building_workbench.tscn")
	var workbench := scene.instantiate()
	root.add_child(workbench)
	await process_frame
	await physics_frame
	workbench.plan.connectors.clear()
	workbench.plan.skybridges.clear()
	var low := PCGBuildingFootprint.new()
	low.id = &"fusion_low"
	low.polygon = PackedVector2Array([
		Vector2(-3.0, -2.0), Vector2(0.8, -2.0),
		Vector2(0.8, 2.0), Vector2(-3.0, 2.0),
	])
	low.floors = 3
	low.floor_height = 2.6
	low.seed = 31
	var high := PCGBuildingFootprint.new()
	high.id = &"fusion_high"
	high.polygon = PackedVector2Array([
		Vector2(-0.4, -2.0), Vector2(3.2, -2.0),
		Vector2(3.2, 2.0), Vector2(-0.4, 2.0),
	])
	high.floors = 6
	high.floor_height = 3.1
	high.seed = 47
	high.wall_color = Color("b98065")
	high.wall_material_id = &"building/wall/clay"
	workbench.plan.footprints.assign([low, high])
	workbench._sync_plan()
	workbench.selected_id = high.id
	workbench.selected_ids.assign([low.id, high.id])
	workbench._fuse_selected()
	await process_frame
	var fused: PCGBuildingFootprint = workbench.plan.get_footprint(high.id)
	var fused_node: Node3D = workbench.building_nodes[high.id]
	var valid := fused != null and fused.fused_sections.size() == 2
	valid = valid and fused.floors == 6 and workbench.floors_spin.min_value == 4.0
	valid = valid and int(fused_node.get_meta("floor_connection_count", 0)) > 0
	valid = valid and int(fused_node.get_meta("open_window_count", 0)) > 0 and not workbench.interior_button.disabled
	if not valid:
		push_error("FUSED_BUILDING_GRAPHICAL_RESULT: FAIL")
		quit(1)
		return
	workbench.camera_target = Vector3(0.0, 7.0, 0.0)
	workbench.camera_yaw = -0.72
	workbench.camera_pitch = 0.48
	workbench.camera_distance = 27.0
	workbench._update_camera()
	for index in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var output := "res://reports/release_verification/v0.16.3/fused_building_height_steps.png"
	DirAccess.make_dir_recursive_absolute(output.get_base_dir())
	var image := root.get_texture().get_image()
	var error := image.save_png(output)
	if error != OK:
		push_error("融合图形验收截图保存失败：%s" % error_string(error))
		quit(1)
		return
	workbench._toggle_interior_preview()
	for index in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var interior_output := "res://reports/release_verification/v0.16.3/fused_building_interior_side.png"
	var interior_image := root.get_texture().get_image()
	error = interior_image.save_png(interior_output)
	if error != OK:
		push_error("内部结构截图保存失败：%s" % error_string(error))
		quit(1)
		return
	workbench._exit_interior_preview()
	workbench._open_detail_window()
	for index in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var detail_output := "res://reports/release_verification/v0.16.3/fused_building_detail_editor.png"
	var detail_image: Image = workbench.detail_window.get_texture().get_image()
	error = detail_image.save_png(detail_output)
	if error != OK:
		push_error("独立融合编辑窗口截图保存失败：%s" % error_string(error))
		quit(1)
		return
	print("FUSED_BUILDING_GRAPHICAL_RESULT: PASS sections=2 floors=3/6 min=4 screenshots=%s,%s,%s" % [output, interior_output, detail_output])
	workbench.queue_free()
	await process_frame
	quit(0)
