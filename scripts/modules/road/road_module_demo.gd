extends Node3D

# Standalone ROAD-PILOT-01 demo scene. Runs without building_workbench:
# godot --path . res://scripts/modules/road/road_module_demo.tscn
# All formal edits go through RoadModule/RoadHost with undo snapshots.

const RoadEditorScript = preload("res://scripts/modules/road/road_editor.gd")
const PanelScript = preload("res://scripts/modules/road/road_panel.gd")
const RoadModule = preload("res://scripts/modules/road/road_module.gd")

var plan: PCGBuildingPlan = PCGBuildingPlan.new()
var bridge: RefCounted
var editor: RefCounted
var panel: VBoxContainer
var camera: Camera3D
var roads_root: Node3D
var buildings_root: Node3D
var preview_root: Node3D
var handles_root: Node3D
var status_bar: Label

var current_preview: Dictionary = {}
var undo_stack: Array = []
var redo_stack: Array = []
var _drag_index := -1
var _pan_drag := false
var _preview_queued := false
var _materials := {}

func _ready() -> void:
	_build_environment()
	_build_ui()
	bridge = RoadModule.new()
	editor = RoadEditorScript.new()
	editor.preview_changed.connect(func(_r): _queue_preview())
	editor.preview_canceled.connect(func(): _queue_preview())
	panel = PanelScript.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_box.add_child(panel)
	panel.setup(editor, {"roads": plan.ground_roads, "next_road_id": String(RoadModule.next_road_id(plan.ground_roads))})
	RoadModule.apply_v0181_focus(panel)
	panel.road_preview_requested.connect(_on_preview_requested)
	panel.road_apply_requested.connect(_on_apply_requested)
	panel.road_delete_requested.connect(_on_delete_requested)
	panel.edit_canceled.connect(_on_edit_canceled)
	inspector_box.get_node("SampleBox/UnlockedSample").pressed.connect(func(): load_two_building_sample(false))
	inspector_box.get_node("SampleBox/TwoBuildingSample").pressed.connect(func(): load_two_building_sample(true))
	inspector_box.get_node("SampleBox/EmptySceneSample").pressed.connect(reset_empty_scene)
	inspector_box.get_node("SampleBox/UndoButton").pressed.connect(undo)
	inspector_box.get_node("SampleBox/RedoButton").pressed.connect(redo)
	reset_empty_scene()

func _build_environment() -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("b8ccd4")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e1ecf0")
	env.ambient_light_energy = 0.75
	env_node.environment = env
	add_child(env_node)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	sun.light_energy = 1.0
	add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(160, 160)
	ground.mesh = plane
	ground.material_override = _mat("ground", Color("6f8278"))
	add_child(ground)
	for i in range(-70, 71, 10):
		for spec in [[Vector3(140, .04, .12), Vector3(0, .02, i)], [Vector3(.12, .04, 140), Vector3(i, .02, 0)]]:
			var line := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = spec[0]
			line.mesh = box
			line.position = spec[1]
			line.material_override = _mat("grid", Color("82958a"))
			add_child(line)
	camera = Camera3D.new()
	camera.fov = 52.0
	add_child(camera)
	camera.look_at_from_position(Vector3(0, 56, 46), Vector3.ZERO, Vector3.UP)
	camera.current = true
	roads_root = Node3D.new()
	buildings_root = Node3D.new()
	preview_root = Node3D.new()
	handles_root = Node3D.new()
	add_child(roads_root)
	add_child(buildings_root)
	add_child(preview_root)
	add_child(handles_root)

var inspector_box: VBoxContainer

func _build_ui() -> void:
	if get_node_or_null("UILayer") != null:
		return
	var layer := CanvasLayer.new()
	layer.name = "UILayer"
	add_child(layer)
	var panel_box := PanelContainer.new()
	panel_box.name = "InspectorPanel"
	panel_box.position = Vector2(14, 12)
	panel_box.custom_minimum_size = Vector2(340, 0)
	layer.add_child(panel_box)
	inspector_box = VBoxContainer.new()
	inspector_box.name = "InspectorBox"
	inspector_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_box.add_theme_constant_override("separation", 6)
	panel_box.add_child(inspector_box)
	var title := Label.new()
	title.text = "道路模块独立演示（ROAD-PILOT-01）"
	title.add_theme_font_size_override("font_size", 19)
	inspector_box.add_child(title)
	var sample_box := VBoxContainer.new()
	sample_box.name = "SampleBox"
	sample_box.add_theme_constant_override("separation", 4)
	inspector_box.add_child(sample_box)
	for spec in [["UnlockedSample", "样例 · 双楼退让"], ["TwoBuildingSample", "样例 · 加一栋锁定楼"], ["EmptySceneSample", "样例：无建筑自由绘路"],
			["UndoButton", "撤销"], ["RedoButton", "重做"]]:
		var b := Button.new()
		b.name = spec[0]
		b.text = spec[1]
		b.focus_mode = Control.FOCUS_NONE
		sample_box.add_child(b)
	var info_box := PanelContainer.new()
	info_box.name = "InfoPanel"
	info_box.position = Vector2(370, 12)
	info_box.custom_minimum_size = Vector2(760, 0)
	info_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(info_box)
	var info_vbox := VBoxContainer.new()
	info_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_box.add_child(info_vbox)
	var hint := Label.new()
	hint.text = "左键落点 / 点选已有道路与节点手柄 · 拖动节点手柄改线 · 双击或右键完成绘制 · Esc 取消 · 滚轮缩放"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_vbox.add_child(hint)
	status_bar = Label.new()
	status_bar.name = "DemoStatus"
	status_bar.text = "独立模式：预览不写正式方案，应用后经 RoadHost 提交并记录撤销。"
	status_bar.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_vbox.add_child(status_bar)

func reset_empty_scene() -> void:
	plan = PCGBuildingPlan.new()
	plan.ground_roads.append(_demo_road(&"main_road", [Vector2(-28, -14), Vector2(28, -14)], 6.0))
	_after_plan_reset()

func load_two_building_sample(with_locked: bool = true) -> void:
	plan = PCGBuildingPlan.new()
	plan.ground_roads.append(_demo_road(&"main_road", [Vector2(-30, 0), Vector2(30, 0)], 6.0))
	var a := PCGBuildingFootprint.new()
	a.id = &"house_a"
	a.polygon = PackedVector2Array([Vector2(-12, 4.2), Vector2(-4, 4.2), Vector2(-4, 10.2), Vector2(-12, 10.2)])
	a.floors = 2
	var b := PCGBuildingFootprint.new()
	b.id = &"house_b"
	b.polygon = PackedVector2Array([Vector2(5, -10.2), Vector2(13, -10.2), Vector2(13, -4.2), Vector2(5, -4.2)])
	b.floors = 3
	var locked := PCGBuildingFootprint.new()
	locked.id = &"house_locked"
	locked.polygon = PackedVector2Array([Vector2(16, 4.4), Vector2(24, 4.4), Vector2(24, 10.4), Vector2(16, 10.4)])
	locked.floors = 2
	plan.footprints.append(a)
	plan.footprints.append(b)
	if with_locked:
		plan.footprints.append(locked)
	plan.map_data = {} if not with_locked else {"sources": {"house_locked": {"locks": ["position"]}}}
	_after_plan_reset()

func _after_plan_reset() -> void:
	undo_stack.clear()
	redo_stack.clear()
	plan = plan.duplicate(true)
	if panel != null:
		panel._cancel()
		_sync_panel_roads()
	current_preview.clear()
	_sync_roads_visual()
	redraw_visuals()
	status_bar.text = "独立模式：预览不写正式方案，应用后经 RoadHost 提交并记录撤销。"

func _demo_road(id: StringName, pts: Array, width: float) -> PCGGroundRoad:
	var r := PCGGroundRoad.new()
	r.id = id
	for p in pts:
		r.points.append(p)
	r.width = width
	r.ensure_heights()
	return r

func _sync_panel_roads() -> void:
	if panel == null:
		return
	panel.host_state["roads"] = plan.ground_roads
	panel.host_state["next_road_id"] = String(RoadModule.next_road_id(plan.ground_roads))
	panel.show_roads(plan.ground_roads)

func _queue_preview() -> void:
	if _preview_queued or panel == null:
		return
	_preview_queued = true
	call_deferred("_flush_preview")

func _flush_preview() -> void:
	_preview_queued = false
	rebuild_preview()

func rebuild_preview() -> Dictionary:
	if panel == null or editor == null:
		return {}
	var cand: PCGGroundRoad = editor.current()
	if cand == null:
		current_preview = {}
		panel.preview_result = {}
		redraw_visuals()
		return current_preview
	if panel._drawing and cand.points.size() < 2:
		current_preview = {"ok": false, "moves": {}, "moved": [], "conflicts": []}
		panel.preview_result = current_preview.duplicate(true)
		panel.status.text = "逐点绘制中：至少需要 2 个节点，双击或右键完成，Esc 取消。"
		panel.refresh()
		redraw_visuals()
		return current_preview
	var policy := String(panel.policy.get_item_metadata(maxi(0, panel.policy.selected)))
	current_preview = RoadModule.preview_plan(plan, cand, policy)
	panel.show_preview(current_preview)
	redraw_visuals()
	return current_preview

func apply_current() -> bool:
	var cand: PCGGroundRoad = editor.current()
	if cand == null:
		return false
	if not current_preview.get("ok", false) or not current_preview.get("plan") is PCGBuildingPlan:
		panel.status.text = "道路仍有冲突，未修改方案；请改线、调宽、调整标高或更换策略。"
		return false
	var policy := String(panel.policy.get_item_metadata(maxi(0,panel.policy.selected)))
	var applied_id: StringName = cand.id
	var submit := func(next_plan: PCGBuildingPlan) -> bool:
		undo_stack.append(plan.duplicate(true))
		redo_stack.clear()
		plan = next_plan.duplicate(true)
		return true
	var error: String = bridge.commit_plan(plan, current_preview, cand, policy, submit)
	if error != "":
		panel.status.text = error
		return false
	var stored := _formal_road(applied_id)
	if stored != null:
		editor.edit_existing(stored)
	panel._drawing = false
	_sync_panel_roads()
	rebuild_preview()
	panel.status.text = "道路已保存；当前选中可继续编辑、删除或结束编辑。"
	status_bar.text = "已提交道路 %s，撤销栈 %d 步。" % [applied_id, undo_stack.size()]
	redraw_visuals()
	return true

func _on_preview_requested(_road: PCGGroundRoad, _policy: String) -> void:
	rebuild_preview()

func _on_apply_requested(_road: PCGGroundRoad, _policy: String) -> void:
	apply_current()

func _on_delete_requested(road_id: StringName) -> void:
	for i in plan.ground_roads.size():
		if plan.ground_roads[i].id == road_id:
			undo_stack.append(plan.duplicate(true))
			redo_stack.clear()
			var next := plan.duplicate(true) as PCGBuildingPlan
			next.ground_roads.remove_at(i)
			plan = next
			_drag_index = -1
			panel.reset()
			current_preview.clear()
			_sync_panel_roads()
			panel.status.text = "已删除道路（历史退让楼位不自动还原）。"
			_sync_roads_visual()
			redraw_visuals()
			return

func _on_edit_canceled() -> void:
	_drag_index = -1
	_pan_drag = false
	current_preview.clear()
	redraw_visuals()

func undo() -> void:
	if undo_stack.is_empty():
		return
	redo_stack.append(plan.duplicate(true))
	plan = (undo_stack.pop_back() as PCGBuildingPlan).duplicate(true)
	_after_history_change()

func redo() -> void:
	if redo_stack.is_empty():
		return
	undo_stack.append(plan.duplicate(true))
	plan = (redo_stack.pop_back() as PCGBuildingPlan).duplicate(true)
	_after_history_change()

func _after_history_change() -> void:
	panel._cancel()
	_sync_panel_roads()
	current_preview.clear()
	_sync_roads_visual()
	redraw_visuals()

func _formal_road(id: StringName) -> PCGGroundRoad:
	for r in plan.ground_roads:
		if r.id == id:
			return r
	return null

func _sync_roads_visual() -> void:
	for c in roads_root.get_children():
		roads_root.remove_child(c)
		c.free()
	for road in plan.ground_roads:
		var color := Color("536872") if road.kind == "elevated" else Color("46545b")
		_add_road_visual(roads_root, road, _mat("road_" + color.to_html(), color))

func redraw_visuals() -> void:
	if preview_root == null:
		return
	for c in preview_root.get_children():
		preview_root.remove_child(c)
		c.free()
	for c in buildings_root.get_children():
		buildings_root.remove_child(c)
		c.free()
	for c in handles_root.get_children():
		handles_root.remove_child(c)
		c.free()
	_sync_roads_visual()
	# Which formal plan to show building positions from: preview plan if valid.
	var display_plan: PCGBuildingPlan = plan
	var moved_ids := {}
	if current_preview.get("plan") is PCGBuildingPlan and not current_preview.get("moved", []).is_empty():
		display_plan = current_preview.plan
		for id in current_preview.moved:
			moved_ids[id] = true
	var conflict_ids := {}
	for conflict in current_preview.get("conflicts", []):
		if conflict is Dictionary:
			conflict_ids[conflict.get("building", &"")] = true
	for f in display_plan.footprints:
		if moved_ids.has(f.id):
			_add_box(buildings_root, f, _mat("b_target", Color("7fd18b")))
		else:
			_add_box(buildings_root, f, _mat("b_norm", Color("c7a984")))
	for id in moved_ids:
		var orig := plan.get_footprint(id)
		if orig != null:
			_add_footprint_slab(buildings_root, orig, _mat("b_orig", Color(0.45, 0.78, 0.95, 0.6)))
	for id in conflict_ids:
		var f := display_plan.get_footprint(id)
		if f != null:
			_add_box(preview_root, f, _mat("b_conf", Color(0.9, 0.28, 0.24, 0.55)), true)
	var cand: PCGGroundRoad = editor.current() if editor != null else null
	if cand != null and cand.points.size() >= 2 and cand.validation_errors().is_empty():
		_add_road_visual(preview_root, cand, _mat("cand_road", Color(0.95, 0.66, 0.18, 1.0)))
		for i in cand.points.size():
			var handle := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(1.3, 0.5, 1.3) if i != panel.selected_node else Vector3(1.9, 0.7, 1.9)
			handle.mesh = box
			handle.position = Vector3(cand.points[i].x, cand.point_height(i) + 0.3, cand.points[i].y)
			handle.material_override = _mat("h_sel" if i == panel.selected_node else "h_norm",
				Color("ffdf4d") if i == panel.selected_node else Color("4de3ff"))
			handles_root.add_child(handle)

func _add_footprint_slab(parent: Node3D, f: PCGBuildingFootprint, material: Material) -> void:
	if f.polygon.size() < 3:
		return
	var bounds := FootprintGeometryOps.polygon_bounds(f.normalized_polygon())
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(maxf(0.5, bounds.size.x), 0.3, maxf(0.5, bounds.size.y))
	mi.mesh = box
	mi.position = Vector3(bounds.get_center().x, f.ground_elevation + 0.16, bounds.get_center().y)
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)

func _add_road_visual(parent: Node3D, road: PCGGroundRoad, material: Material) -> void:
	for i in road.points.size() - 1:
		var p0 := road.points[i]
		var p1 := road.points[i + 1]
		var length := p0.distance_to(p1)
		if length < 0.01:
			continue
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(length, 0.12, road.width)
		mi.mesh = box
		mi.position = Vector3((p0.x + p1.x) * .5, (road.point_height(i) + road.point_height(i + 1)) * .5 + 0.05, (p0.y + p1.y) * .5)
		mi.rotation.y = -atan2(p1.y - p0.y, p1.x - p0.x)
		mi.material_override = material
		parent.add_child(mi)

func _add_box(parent: Node3D, f: PCGBuildingFootprint, material: Material, translucent := false) -> void:
	if f.polygon.size() < 3:
		return
	var bounds := FootprintGeometryOps.polygon_bounds(f.normalized_polygon())
	var h := f.height()
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(maxf(0.5, bounds.size.x), h, maxf(0.5, bounds.size.y))
	mi.mesh = box
	mi.position = Vector3(bounds.get_center().x, f.ground_elevation + h * .5, bounds.get_center().y)
	mi.material_override = material
	if translucent:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)

func _mat(key: String, color: Color) -> StandardMaterial3D:
	if _materials.has(key):
		return _materials[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.85
	if color.a < 0.99:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_materials[key] = m
	return m

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			camera.position.y = maxf(18.0, camera.position.y * 0.88)
			camera.position.z = maxf(14.0, camera.position.z * 0.88)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			camera.position.y = minf(140.0, camera.position.y * 1.12)
			camera.position.z = minf(120.0, camera.position.z * 1.12)
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			_pan_drag = event.pressed
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if panel._drawing:
				panel._finish()
				redraw_visuals()
				get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_handle_left_press(event.position, event.double_click)
			else:
				_drag_index = -1
	elif event is InputEventMouseMotion:
		if _pan_drag:
			camera.position -= event.relative * 0.06
		elif _drag_index >= 0 and editor.current() != null and _drag_index < editor.current().points.size() and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			var p = _ray_plane(event.position, editor.current().point_height(_drag_index))
			if p != null:
				editor.move_node(_drag_index, p)
				rebuild_preview()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE and editor.current() != null:
			panel._cancel()
			get_viewport().set_input_as_handled()
		elif event.ctrl_pressed and event.keycode == KEY_Z:
			if event.shift_pressed:
				redo()
			else:
				undo()

func _handle_left_press(screen_pos: Vector2, double_click: bool) -> void:
	if panel._drawing:
		var h: float = panel.height_spin.value
		var p = _ray_plane(screen_pos, h)
		if p != null:
			editor.add_node(p, h)
			if double_click and editor.current().points.size() >= 2:
				panel._finish()
			else:
				rebuild_preview()
		return
	var cand: PCGGroundRoad = editor.current()
	if cand != null:
		var best := -1
		var best_dist := 20.0
		for i in cand.points.size():
			var d := screen_pos.distance_to(camera.unproject_position(Vector3(cand.points[i].x, cand.point_height(i) + 0.3, cand.points[i].y)))
			if d < best_dist:
				best_dist = d
				best = i
		if best >= 0:
			_drag_index = best
			panel.select_node(best)
			redraw_visuals()
			return
	# Select a saved road by clicking near it on ground plane.
	var gp = _ray_plane(screen_pos, 0.0)
	if gp == null:
		return
	for i in plan.ground_roads.size():
		var road: PCGGroundRoad = plan.ground_roads[i]
		for s in road.points.size() - 1:
			var closest := Geometry2D.get_closest_point_to_segment(gp, road.points[s], road.points[s + 1])
			if gp.distance_to(closest) <= road.width * .5 + 1.0:
				panel.road_list.select(i + 1)
				panel._on_road_selected(i + 1)
				return

func _ray_plane(screen_pos: Vector2, y: float) -> Variant:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var hit: Variant = Plane(Vector3.UP, y).intersects_ray(origin, dir)
	if hit is Vector3:
		var v: Vector3 = hit
		return Vector2(v.x, v.z)
	return null
