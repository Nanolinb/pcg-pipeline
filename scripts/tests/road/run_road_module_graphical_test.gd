extends SceneTree

# Graphical verification of the standalone demo scene. Saves screenshots ONLY
# under user://road-module-pilot/ (never reports/ or project directories).
# godot --path . -s scripts/tests/road/run_road_module_graphical_test.gd

const Solver = preload("res://scripts/modules/road/road_solver.gd")

var checks := 0
var failures := 0
var shot_dir := "user://road-module-pilot/run_%d_%d" % [OS.get_process_id(),Time.get_ticks_usec()]
var saved_paths: Array[String] = []
var demo: Node3D

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("ROAD_MODULE_GRAPHICAL_FAIL: ", label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	if DisplayServer.get_name() == "headless":
		print("ROAD_MODULE_GRAPHICAL: SKIP (headless)")
		quit(0)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(shot_dir))
	root.size = Vector2i(1440, 900)
	demo = load("res://scripts/modules/road/road_module_demo.tscn").instantiate()
	root.add_child(demo)
	await _frames(4)

	# 1. Draw road on empty-building scene via projected viewport clicks.
	demo.reset_empty_scene()
	demo.panel.start_button.pressed.emit()
	var panel = demo.panel
	check(panel.editor.current() != null and demo.plan.ground_roads.size() == 1, "draw button starts new draft without touching formal roads")
	_click_ground(Vector3(-24, 0, 8))
	_click_ground(Vector3(0, 0, 8))
	_click_ground(Vector3(24, 0, 8))
	check(demo.editor.current().points.size() == 3 and panel._drawing, "viewport projected clicks append draft points with heights")
	panel.finish_button.pressed.emit()
	await _frames(3)
	check(not panel._drawing and panel.preview_result.get("ok", false), "finish draw produces conflict-free preview")
	check(demo.plan.ground_roads.size() == 1 and demo.plan.footprints.is_empty(), "preview of new road mutates neither formal roads nor buildings")
	await _capture("01_draw_no_buildings.png")

	# 2. Apply via panel button and verify saved road stays selected for second edit.
	panel.apply_button.pressed.emit()
	await _frames(3)
	check(demo.plan.ground_roads.size() == 2 and demo.editor.current() != null
		and demo.editor.current().id == demo.plan.ground_roads[1].id, "apply commits new road and keeps it selected")
	panel.select_node(1)
	await _frames(3)
	check(panel.road_node_tools.visible and panel.apply_button.text == "更新道路"
		and panel.cancel_button.text == "结束编辑  Esc", "second edit shows node tools and v0.18.1 labels")
	await _capture("02_saved_road_second_edit.png")

	# Node drag edit on draft (move middle node) updates candidate width preview.
	var moved_before: Vector2 = demo.editor.current().points[1]
	var screen_node: Vector2 = demo.camera.unproject_position(Vector3(moved_before.x, demo.editor.current().point_height(1) + 0.3, moved_before.y))
	demo._handle_left_press(screen_node, false)
	await _frames(1)
	var target_screen: Vector2 = demo.camera.unproject_position(Vector3(moved_before.x, 0.0, moved_before.y + 4.0))
	var target_xz: Vector2 = demo._ray_plane(target_screen, demo.editor.current().point_height(1))
	var motion := InputEventMouseMotion.new()
	motion.position = target_screen
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	demo._unhandled_input(motion)
	await _frames(2)
	check(demo.editor.current().points[1].distance_to(target_xz) < 0.05, "node handle pick and drag moves draft node got=%s target=%s drag_idx=%s" % [demo.editor.current().points[1], target_xz, demo.get("_drag_index")])
	# Cancel via Escape key event restores committed road geometry.
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	demo._unhandled_input(esc)
	check(demo.editor.current() == null and demo.get("_drag_index")==-1, "Escape cancels active second edit and drag")
	# Direct list selection by saved road row (row 1 is main_road, row 2 is new road).
	panel.road_list.select(2)
	panel.road_list.item_selected.emit(2)
	check(demo.editor.current() != null and demo.editor.current().id == demo.plan.ground_roads[1].id, "road list selection loads saved road")

	# 3. Locked building conflict blocks apply and shows reason.
	demo.inspector_box.get_node("SampleBox/TwoBuildingSample").pressed.emit()
	await _frames(2)
	panel.road_list.select(1)
	panel.road_list.item_selected.emit(1)
	panel.policy.select(1)
	panel.width_spin.value = 12.0
	await _frames(3)
	var conflicts: Array = panel.preview_result.get("conflicts", [])
	check(demo.editor.current() != null and demo.editor.current().width == 12.0, "draft width updated to 12m after spin change")
	check(not panel.preview_result.get("ok", true) and conflicts.size() >= 1 and panel.apply_button.disabled,
		"locked building conflict disables apply button")
	check(panel.status.text.contains("地图来源已锁定"), "panel status displays protected lock reason")
	var formal_poly_before: PackedVector2Array = demo.plan.get_footprint(&"house_a").polygon.duplicate()
	await _capture("03_locked_building_conflict.png")

	# 4. Clean two-building retreat preview (ghost targets, apply enabled) and host commit.
	demo.inspector_box.get_node("SampleBox/UnlockedSample").pressed.emit()
	await _frames(2)
	panel.road_list.select(1)
	panel.road_list.item_selected.emit(1)
	var formal_poly_a: PackedVector2Array = demo.plan.get_footprint(&"house_a").polygon.duplicate()
	panel.width_spin.value = 12.0
	await _frames(3)
	var moves: Dictionary = panel.preview_result.get("moves", {})
	check(panel.preview_result.get("ok", false) and moves.size() == 2 and not panel.apply_button.disabled,
		"width 12 retreat proposes 2 moves and enables 更新道路")
	check(panel.status.text.contains("2 栋退让 / 重排"), "status label shows 2 building retreats like v0.18.1")
	check(demo.plan.get_footprint(&"house_a").polygon == formal_poly_a, "retreat preview does not mutate formal footprints")
	await _capture("04_two_building_retreat_preview.png")

	var rev_before: String = _doc_revision(demo.plan)
	var apply_ok: bool = demo.apply_current()
	await _frames(3)
	check(apply_ok and demo.plan.ground_roads.size() == 1 and demo.plan.ground_roads[0].width == 12.0, "apply commits widened road")
	check(_doc_revision(demo.plan) != rev_before, "commit advances plan revision")
	var clean_after := true
	for f in demo.plan.footprints:
		if Solver.intersects_polygon(f.normalized_polygon(), demo.plan.ground_roads[0], f.ground_elevation + f.height()):
			clean_after = false
	check(clean_after, "after commit no building intersects widened road")

	# Undo / redo / delete / undo delete without restoring historical building positions.
	demo.undo()
	await _frames(2)
	check(demo.plan.ground_roads[0].width == 6.0, "undo restores pre-commit road width 6")
	demo.redo()
	await _frames(2)
	check(demo.plan.ground_roads[0].width == 12.0, "redo restores committed road width 12")
	var moved_pos_after: PackedVector2Array = demo.plan.get_footprint(&"house_a").polygon.duplicate()
	var del_id: StringName = demo.plan.ground_roads[0].id
	demo.panel.road_delete_requested.emit(del_id)
	await _frames(2)
	check(demo.plan.ground_roads.is_empty() and demo.plan.get_footprint(&"house_a").polygon == moved_pos_after,
		"delete road removes road only and never reverts historical retreats")
	demo.undo()
	await _frames(2)
	check(demo.plan.ground_roads.size() == 1, "undo restores deleted road")

	var log_text := "ROAD_MODULE_GRAPHICAL: %s checks=%d failed=%d\nscreenshots:\n%s\n" % [
		"PASS" if failures == 0 else "FAIL", checks, failures, "\n".join(saved_paths)]
	var f := FileAccess.open(shot_dir.path_join("graphical_test_log.txt"), FileAccess.WRITE)
	if f != null:
		f.store_string(log_text)
		f.close()
	print(log_text.strip_edges())
	demo.queue_free()
	await _frames(2)
	quit(0 if failures == 0 else 1)

func _doc_revision(plan: PCGBuildingPlan) -> String:
	return preload("res://scripts/building/plan_document.gd").revision(plan)

func _click_ground(world_pos: Vector3) -> void:
	var sp: Vector2 = demo.camera.unproject_position(world_pos)
	demo._handle_left_press(sp, false)

func _frames(n: int) -> void:
	for i in n:
		await process_frame
	await RenderingServer.frame_post_draw

func _capture(file_name: String) -> void:
	await _frames(2)
	var image := root.get_texture().get_image()
	var path := shot_dir.path_join(file_name)
	var err := image.save_png(ProjectSettings.globalize_path(path))
	check(err == OK and FileAccess.file_exists(path), "screenshot saved: " + path)
	saved_paths.append(ProjectSettings.globalize_path(path))
