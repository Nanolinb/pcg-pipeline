@tool
class_name PCGBuildingPlanEditor
extends Control

signal footprint_selected(id: StringName, additive: bool)
signal section_selected(id: StringName)
signal outline_selected(hit: Dictionary)
signal slide_error(message:String)
signal vertex_drag_started(id: StringName)
signal footprint_edited(id: StringName)
signal footprint_move_started(id: StringName)
signal footprint_moved(id: StringName, delta: Vector2)
signal footprint_move_finished(id: StringName)
signal vertex_drag_finished(id: StringName)
signal connector_placed(building_id: StringName, edge_index: int, edge_t: float)
signal connector_selected(connector_id: StringName)
signal connector_drag_started(connector_id: StringName)
signal connector_moved(connector_id: StringName, position: Vector3)
signal connector_move_finished(connector_id: StringName)
signal connector_remove_requested(connector_id: StringName)
signal bridge_node_selected(bridge_id: StringName, node_index: int)
signal bridge_node_moved(bridge_id: StringName, node_index: int, position: Vector3)
signal bridge_node_drag_finished(bridge_id: StringName)
signal bridge_node_insert_requested(bridge_id: StringName, position: Vector3)
signal bridge_node_remove_requested(bridge_id: StringName, node_index: int)
signal bridge_handle_moved(bridge_id: StringName, node_index: int, kind: StringName, offset: Vector3)
signal zoom_changed(value: float)

enum InteractionMode { FOOTPRINT, CONNECTOR, BRIDGE_NODE, BRIDGE_ADD, BRIDGE_REMOVE }

const Contour = preload("res://scripts/building/footprint_curve.gd")
var outline_focus := {}
var outline_bar: HBoxContainer
var insert_button: Button
var handles_button: Button
var remove_button: Button
var _hover := {}
var _outline_side := -1
var _pending_crossing := {}
var _moved_knot := false
const NODE_PICK_RADIUS := 12.0
const EDGE_PICK_RADIUS := 12.0

const Site = preload("res://scripts/district/site.gd")
var floor_tools
var plan: PCGBuildingPlan
var selected_id: StringName = &""
var selected_ids: Array[StringName] = []
var selected_section_id: StringName = &""
var _drag_section_id: StringName = &""
var _drag_intersection: Dictionary = {}
var interaction_mode: int = InteractionMode.FOOTPRINT
var selected_bridge_id: StringName = &""
var selected_connector_id: StringName = &""
var selected_node_index: int = -1
var _drag_id: StringName = &""
var _drag_vertex: int = -1
var _drag_bridge: StringName = &""
var _drag_node: int = -1
var _drag_handle: StringName = &""
var _drag_connector: StringName = &""
var _drag_building := false
var edge_selection := {}
var edge_drag := false
var edge_preview := {}
const Slide = preload("res://scripts/building/wall_slide.gd")
var _last_building_world := Vector2.ZERO
var _pan_offset := Vector2.ZERO
var _panning := false
var _last_pan_position := Vector2.ZERO
var _zoom := 1.0
var road_draft := PackedVector2Array()
var road_preview: PCGGroundRoad
var road_preview_outlines: Array = []
var road_preview_impacts: Array = []

func _init() -> void:
	custom_minimum_size = Vector2(300.0, 290.0)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_contents = true

func add_outline_tools(parent: Container):
	outline_bar = HBoxContainer.new()
	parent.add_child(outline_bar)
	insert_button = _tool("＋ 边上加点","点亮后单击外边线，也可直接双击边线加点")
	insert_button.toggle_mode = true
	insert_button.toggled.connect(func(_pressed): _hover = {}; queue_redraw())
	handles_button = _tool("贝塞尔手柄","选中一个轮廓节点，开启或收起它的两侧手柄")
	handles_button.toggle_mode = true
	handles_button.pressed.connect(_edit_knot.bind(false))
	remove_button = _tool("删点","移除当前节点，保留至少三个节点")
	remove_button.pressed.connect(_edit_knot.bind(true))
	mouse_exited.connect(func(): _hover = {}; queue_redraw())
	focus_knot({})

func _tool(label: String,hint: String) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.focus_mode = Control.FOCUS_NONE
	btn.tooltip_text = hint
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_color_override("font_pressed_color",Color("73e2cf"))
	outline_bar.add_child(btn)
	return btn

func _target(hit: Dictionary) -> PCGBuildingFootprint:
	if not plan or hit.is_empty():
		return null
	var f := plan.get_footprint(hit.id)
	if not f or not f.is_fused():
		return f if hit.get("section_id",&"")==&"" else null
	for section in f.fused_sections:
		if section.id==hit.get("section_id",&""):
			return section
	return null

func focus_knot(hit: Dictionary):
	var f := _target(hit)
	if f and (hit.index<0 or hit.index>=f.polygon.size()):
		f = null
	outline_focus = hit if f else {}
	if outline_bar:
		handles_button.disabled = not f
		handles_button.set_pressed_no_signal(f!=null and Contour.active(f,hit.index))
		remove_button.disabled = not f or f.polygon.size()<=3
	queue_redraw()

func _edit_knot(remove: bool):
	var hit := outline_focus
	var f := _target(hit)
	if not f or (remove and f.polygon.size()<=3):
		return
	vertex_drag_started.emit(hit.id)
	if remove:
		Contour.remove(f,hit.index)
	else:
		Contour.toggle(f,hit.index)
	footprint_edited.emit(hit.id)
	vertex_drag_finished.emit(hit.id)
	outline_selected.emit({} if remove else hit)

func _pick_outline(position: Vector2) -> Dictionary:
	var point := screen_to_world(position)
	var best := {}
	var distance := 9./_pixels_per_meter()
	for f in plan.footprints:
		if not f:
			continue
		var outline := f.normalized_polygon() if f.is_fused() else PackedVector2Array()
		for source in f.fused_sections if f.is_fused() else [f]:
			var indices := []
			var line := Contour.sample(source,indices)
			for i in line.size():
				var q := Geometry2D.get_closest_point_to_segment(point,line[i],line[(i+1)%line.size()])
				if point.distance_to(q)>distance:
					continue
				if f.is_fused() and not _on_outline(outline,q):
					continue
				distance = point.distance_to(q)
				best = {"id":f.id,"section_id":source.id if f.is_fused() else &"","index":indices[i],"point":q}
	return best

func _on_outline(poly: PackedVector2Array,p: Vector2) -> bool:
	for i in poly.size():
		if Geometry2D.get_closest_point_to_segment(p,poly[i],poly[(i+1)%poly.size()]).distance_to(p)<.001:
			return true
	return false

func _insert_knot(position: Vector2):
	edge_selection = {}
	var hit := _pick_outline(position)
	if hit.is_empty():
		return
	var f := _target(hit)
	var next: int = (hit.index+1)%f.polygon.size()
	var margin := maxf(.051,5./_pixels_per_meter())
	if minf(f.polygon[hit.index].distance_to(hit.point),f.polygon[next].distance_to(hit.point))<margin:
		return
	footprint_selected.emit(hit.id,false)
	vertex_drag_started.emit(hit.id)
	section_selected.emit(hit.section_id)
	var index := Contour.insert(f,hit.index,hit.point)
	if index>=0:
		footprint_edited.emit(hit.id)
	vertex_drag_finished.emit(hit.id)
	if index>=0:
		hit.index = index
		outline_selected.emit(hit)
		insert_button.set_pressed_no_signal(false)
	_hover = {}

func _handle_hit(position: Vector2) -> int:
	var f := _target(outline_focus)
	if f:
		var i: int = outline_focus.index
		if Contour.active(f,i):
			for side in 2:
				var tip := world_to_screen(f.polygon[i]+f.handles[2*i+side])
				if tip.distance_to(position)<=8. and tip.distance_to(position)<world_to_screen(f.polygon[i]).distance_to(position):
					return side
	return -1

func _draw_knots():
	if not outline_bar or interaction_mode!=InteractionMode.FOOTPRINT:
		return
	var f := _target(outline_focus)
	if f:
		var i: int = outline_focus.index
		var node := world_to_screen(f.polygon[i])
		if Contour.active(f,i):
			for side in 2:
				var tip := world_to_screen(f.polygon[i]+f.handles[2*i+side])
				draw_line(node,tip,Color("0d2735"),4,true)
				draw_line(node,tip,Color("79fbe9"),1.7,true)
				draw_circle(tip,6,Color("0d2735"))
				draw_circle(tip,4,Color("79fbe9"))
		draw_circle(node,8,Color("10272f"))
		draw_circle(node,6,Color("ffb35b"))
		draw_circle(node,2.5,Color.WHITE)
	if not _hover.is_empty():
		var q := world_to_screen(_hover.point)
		draw_circle(q,9,Color("17373e"))
		for axis in [Vector2.RIGHT,Vector2.DOWN]:
			draw_line(q-axis*5,q+axis*5,Color("85ffe2"),2,true)

func set_plan(value: PCGBuildingPlan) -> void:
	plan = value
	queue_redraw()

func select_footprint(id: StringName) -> void:
	selected_id = id
	selected_ids.assign([id] if not id.is_empty() else [])
	queue_redraw()

func set_selection(ids: Array[StringName], primary: StringName) -> void:
	if edge_selection.get("id",&"")!=primary: edge_selection = {}
	if not outline_focus.is_empty() and outline_focus.id!=primary:
		focus_knot({})
	selected_ids = ids.duplicate()
	selected_id = primary
	selected_section_id = &""
	queue_redraw()

func set_interaction_mode(mode: int) -> void:
	interaction_mode = mode
	if outline_bar:
		outline_bar.visible = mode==InteractionMode.FOOTPRINT
		insert_button.set_pressed_no_signal(false)
		_hover = {}
	if mode != InteractionMode.BRIDGE_NODE and mode != InteractionMode.BRIDGE_ADD \
			and mode != InteractionMode.BRIDGE_REMOVE:
		selected_bridge_id = &""
		selected_node_index = -1
	queue_redraw()

func world_to_screen(point: Vector2) -> Vector2:
	return size * 0.5 + _pan_offset + point * _pixels_per_meter()

func screen_to_world(point: Vector2) -> Vector2:
	return (point - size * 0.5 - _pan_offset) / _pixels_per_meter()

func zoom_at(position: Vector2, factor: float) -> void:
	var anchor := screen_to_world(position)
	_zoom = clampf(_zoom * factor, 0.01, 8.0)
	_pan_offset = position - size * 0.5 - anchor * _pixels_per_meter()
	queue_redraw()
	zoom_changed.emit(_zoom)

func fit_to_content() -> void:
	if plan == null:
		return
	var points := _street()
	for road in plan.ground_roads:
		if road!=null:
			points.append_array(road.points)
	for footprint in plan.footprints:
		if footprint != null:
			points.append_array(footprint.normalized_polygon())
	for connector in plan.connectors:
		if connector == null:
			continue
		var footprint := plan.get_footprint(connector.building_id)
		if footprint != null:
			var anchor: Vector3 = connector.anchor(footprint)["position"]
			points.append(Vector2(anchor.x, anchor.z))
	for bridge in plan.skybridges:
		if bridge == null:
			continue
		for point in bridge.node_positions():
			points.append(Vector2(point.x, point.z))
	if floor_tools:
		points = floor_tools.section.normalized_polygon()
	if points.is_empty():
		_zoom = 1.0
		_pan_offset = Vector2.ZERO
	else:
		var bounds := Rect2(points[0], Vector2.ZERO)
		for point in points:
			bounds = bounds.expand(point)
		var base := maxf(1.0, minf(size.x, size.y) / 14.0)
		var fit := minf(maxf(size.x - 36.0, 32.0) / maxf(bounds.size.x, 1.0),
			maxf(size.y - 36.0, 32.0) / maxf(bounds.size.y, 1.0))
		_zoom = clampf(fit / base, 0.01, 8.0)
		_pan_offset = -bounds.get_center() * _pixels_per_meter()
	queue_redraw()
	zoom_changed.emit(_zoom)

func _pixels_per_meter() -> float:
	return maxf(1.0, minf(size.x, size.y) / 14.0) * _zoom

func cancel_vertex_drag():
	edge_drag = false
	edge_preview = {}
	edge_selection = {}
	_drag_id = &""
	_drag_section_id = &""
	_pending_crossing = {}
	_drag_intersection.clear()
	_drag_vertex = -1
	_outline_side = -1
	focus_knot({})

func _gui_input(event: InputEvent) -> void:
	if plan == null:
		return
	if floor_tools and floor_tools.handle(event):
		accept_event()
		return
	if event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			zoom_at(event.position, 1.2 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2)
			accept_event()
			return
		if event.pressed:
			if event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
				_panning = true
				_last_pan_position = event.position
			elif event.button_index == MOUSE_BUTTON_LEFT:
				match interaction_mode:
					InteractionMode.CONNECTOR:
						_handle_connector_click(event.position)
					InteractionMode.BRIDGE_NODE:
						_handle_node_click(event.position)
					InteractionMode.BRIDGE_ADD:
						_handle_add_click(event.position)
					InteractionMode.BRIDGE_REMOVE:
						_handle_remove_click(event.position)
					_:
						if outline_bar and not event.shift_pressed and (event.double_click or insert_button.button_pressed):
							_insert_knot(event.position)
						else:
							_handle_footprint_click(event.position, event.shift_pressed)
				_last_pan_position = event.position
				queue_redraw()
		else:
			if event.button_index == MOUSE_BUTTON_LEFT:
				if _drag_vertex >= 0:
					if edge_drag:
						_slide_edge(event.position,true)
						edge_drag = false
						edge_preview = {}
						queue_redraw()
					if _drag_vertex>=0: vertex_drag_finished.emit(_drag_id)
					_drag_id = &""
					_drag_section_id = &""
					_drag_intersection.clear()
					_pending_crossing = {}
					_outline_side = -1
					_drag_vertex = -1
				if _drag_connector != &"":
					connector_move_finished.emit(_drag_connector)
					_drag_connector = &""
				if _drag_node >= 0:
					bridge_node_drag_finished.emit(_drag_bridge)
					_drag_bridge = &""
					_drag_node = -1
					_drag_handle = &""
				if _drag_building:
					footprint_move_finished.emit(_drag_id)
					_drag_building = false
					_drag_id = &""
			_panning = false
		accept_event()
	elif event is InputEventMouseMotion:
		# Focus changes can inject an unpressed hover between press and release.
		# Never apply that unrelated pointer position as a geometry edit.
		if (_drag_vertex>=0 or _drag_building) and not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			return
		if _drag_connector != &"":
			var point := screen_to_world(event.position)
			connector_moved.emit(_drag_connector,
				Vector3(snappedf(point.x, 0.25), 0.0, snappedf(point.y, 0.25)))
			queue_redraw()
		elif edge_drag:
			_slide_edge(event.position,false)
		elif _drag_vertex >= 0:
			if not _moved_knot and event.position.distance_to(_last_pan_position)<.5:
				return
			_moved_knot = true
			var footprint := plan.get_footprint(_drag_id)
			if footprint != null:
				var point := screen_to_world(event.position)
				point.x = snappedf(point.x, 0.25)
				point.y = snappedf(point.y, 0.25)
				if not _pending_crossing.is_empty():
					_begin_intersection_drag(_pending_crossing)
					_pending_crossing = {}
				if not _drag_intersection.is_empty():
					for participant in _drag_intersection["participants"]:
						participant["section"].polygon[participant["vertex_index"]] = point
				else:
					var target := footprint
					if not _drag_section_id.is_empty():
						for section in footprint.fused_sections:
							if section.id == _drag_section_id:
								target = section
								break
					if _outline_side>=0:
						var offset := screen_to_world(event.position)-target.polygon[_drag_vertex]
						if offset.length()>.05:
							target.handles[2*_drag_vertex+_outline_side] = offset
					else:
						target.polygon[_drag_vertex] = point
				footprint_edited.emit(_drag_id)
				queue_redraw()
		elif _drag_node >= 0:
			var bridge := plan.get_skybridge(_drag_bridge)
			if bridge != null:
				var point := screen_to_world(event.position)
				var snapped := Vector3(snappedf(point.x, 0.25), 0.0, snappedf(point.y, 0.25))
				if _drag_handle != &"":
					var node_pos: Vector3 = bridge.node_positions()[_drag_node]
					snapped.y = bridge.node_handle(_drag_node, _drag_handle).y
					bridge_handle_moved.emit(_drag_bridge, _drag_node, _drag_handle,
						snapped - Vector3(node_pos.x, 0.0, node_pos.z))
				else:
					snapped.y = bridge.node_positions()[_drag_node].y
					bridge_node_moved.emit(_drag_bridge, _drag_node, snapped)
				queue_redraw()
		elif _drag_building:
			var world := screen_to_world(event.position)
			var delta := (world - _last_building_world).snapped(Vector2.ONE * 0.25)
			if not delta.is_zero_approx():
				footprint_moved.emit(_drag_id, delta)
				_last_building_world += delta
				queue_redraw()
		elif _panning:
			_pan_offset += event.position - _last_pan_position
			_last_pan_position = event.position
			queue_redraw()
		elif outline_bar and interaction_mode==InteractionMode.FOOTPRINT:
			_hover = {}
			if insert_button.button_pressed or (_handle_hit(event.position)<0 and _pick_vertex(event.position).is_empty()):
				_hover = _pick_outline(event.position)
			queue_redraw()
		accept_event()

func _handle_footprint_click(position: Vector2, additive: bool = false) -> void:
	_hover = {}
	edge_selection = {}
	_moved_knot = false
	_outline_side = _handle_hit(position)
	var vertex_hit := outline_focus if _outline_side>=0 else _pick_vertex(position)
	if not vertex_hit.is_empty():
		selected_id = vertex_hit["id"]
		_drag_id = selected_id
		_drag_vertex = vertex_hit["index"]
		_drag_section_id = vertex_hit.get("section_id", &"")
		var crossing: bool = vertex_hit.get("kind", &"source") == &"intersection"
		if crossing:
			_pending_crossing = vertex_hit
		footprint_selected.emit(selected_id,false)
		vertex_drag_started.emit(selected_id)
		section_selected.emit(_drag_section_id)
		outline_selected.emit({} if crossing else vertex_hit)
	else:
		outline_selected.emit({})
		if outline_bar and not additive:
			var hit := _pick_outline(position)
			if not hit.is_empty() and world_to_screen(hit.point).distance_to(position)<=6.:
				edge_selection = hit
				_drag_id = hit.id
				_drag_vertex = hit.index
				edge_drag = true
				footprint_selected.emit(hit.id,false)
				vertex_drag_started.emit(hit.id)
				section_selected.emit(hit.section_id)
				return
		var footprint := _pick_footprint(screen_to_world(position))
		if footprint != null:
			selected_id = footprint.id
			_drag_id = selected_id
			_drag_building = true
			_last_building_world = screen_to_world(position)
			var section_id := _section_at_point(footprint, screen_to_world(position))
			footprint_selected.emit(selected_id, additive)
			section_selected.emit(section_id)
			footprint_move_started.emit(selected_id)
		else:
			_panning = true

func _slide_edge(position:Vector2,commit:bool):
	var f := _target(edge_selection)
	if not f: return
	var delta := screen_to_world(position)-screen_to_world(_last_pan_position)
	edge_preview = Slide.exterior(f,edge_selection.index,delta)
	queue_redraw()
	if not commit: return
	if edge_preview.error!="":
		slide_error.emit(edge_preview.error)
	elif edge_preview.target!=f:
		f.polygon = edge_preview.target.polygon
		f.interior_design = edge_preview.target.interior_design
		footprint_edited.emit(_drag_id)

func _paint_edge():
	if interaction_mode!=InteractionMode.FOOTPRINT: return
	var f := _target(edge_selection)
	if not f or edge_selection.index>=f.polygon.size(): return
	var target:PCGBuildingFootprint = edge_preview.get("target",f)
	var tint := Color("6cf2df" if edge_preview.get("error","")=="" else "ff8272")
	var indices := []
	var line := Contour.sample(target,indices)
	for i in line.size():
		var active:bool = indices[i]==edge_selection.index
		if active or edge_drag:
			draw_line(world_to_screen(line[i]),world_to_screen(line[(i+1)%line.size()]),tint,4. if active else 1.6,true)

func _section_at_point(footprint: PCGBuildingFootprint, point: Vector2) -> StringName:
	for section in footprint.fused_sections:
		if Geometry2D.is_point_in_polygon(point, section.normalized_polygon()):
			return section.id
	return &""

func _begin_intersection_drag(hit: Dictionary) -> void:
	_drag_intersection = {"participants": []}
	for participant in hit["participants"]:
		var section: PCGBuildingFootprint = participant["section"]
		var polygon := section.polygon.duplicate()
		var edge_index: int = participant["edge_index"]
		var next := (edge_index + 1) % polygon.size()
		var vertex_index := edge_index + 1
		if polygon[edge_index].distance_to(hit["point"]) < 0.0001:
			vertex_index = edge_index
		elif polygon[next].distance_to(hit["point"]) < 0.0001:
			vertex_index = next
		else:
			vertex_index = Contour.insert(section,edge_index,hit.point)
			if vertex_index<0:
				vertex_index = edge_index if polygon[edge_index].distance_to(hit.point)<.05 else next
		_drag_intersection["participants"].append({"section": section, "vertex_index": vertex_index})

func _handle_connector_click(position: Vector2) -> void:
	var connector_hit := _pick_connector(position)
	if not connector_hit.is_empty():
		selected_connector_id = connector_hit["id"]
		connector_selected.emit(selected_connector_id)
		queue_redraw()
		return
	selected_connector_id = &""
	var edge_hit := _pick_edge(position)
	if not edge_hit.is_empty():
		connector_placed.emit(edge_hit["id"], edge_hit["edge_index"], edge_hit["edge_t"])
	else:
		_panning = true

func _pick_connector(position: Vector2) -> Dictionary:
	for connector in plan.connectors:
		if connector == null:
			continue
		var footprint := plan.get_footprint(connector.building_id)
		if footprint == null:
			continue
		var polygon := footprint.normalized_polygon()
		if polygon.is_empty():
			continue
		var index := clampi(connector.edge_index, 0, polygon.size() - 1)
		var point := polygon[index].lerp(polygon[(index + 1) % polygon.size()], connector.edge_t)
		if world_to_screen(point).distance_to(position) <= NODE_PICK_RADIUS:
			return {"id": connector.id}
	return {}

func _handle_node_click(position: Vector2) -> void:
	var connector_hit := _pick_connector(position)
	if not connector_hit.is_empty():
		selected_connector_id = connector_hit["id"]
		_drag_connector = selected_connector_id
		connector_selected.emit(selected_connector_id)
		connector_drag_started.emit(selected_connector_id)
		queue_redraw()
		return
	var node_hit := _pick_bridge_node(position)
	if not node_hit.is_empty():
		selected_bridge_id = node_hit["bridge"]
		selected_node_index = node_hit["index"]
		_drag_bridge = selected_bridge_id
		_drag_node = selected_node_index
		_drag_handle = node_hit.get("handle", &"")
		bridge_node_selected.emit(selected_bridge_id, selected_node_index)
	else:
		_panning = true

func _handle_add_click(position: Vector2) -> void:
	var curve_hit := _pick_curve_point(position)
	if not curve_hit.is_empty():
		selected_bridge_id = curve_hit["bridge"]
		bridge_node_insert_requested.emit(curve_hit["bridge"], curve_hit["position"])
		queue_redraw()
	else:
		_panning = true

func _handle_remove_click(position: Vector2) -> void:
	var connector_hit := _pick_connector(position)
	if not connector_hit.is_empty():
		connector_remove_requested.emit(connector_hit["id"])
		queue_redraw()
		return
	var node_hit := _pick_bridge_node(position)
	if not node_hit.is_empty() and node_hit.get("handle", &"") == &"":
		selected_bridge_id = node_hit["bridge"]
		selected_node_index = node_hit["index"]
		bridge_node_remove_requested.emit(node_hit["bridge"], node_hit["index"])
		queue_redraw()
	else:
		_panning = true

# 距离点击位置最近的桥曲线采样点（用于增加节点）。
func _pick_curve_point(position: Vector2) -> Dictionary:
	var best := {}
	var best_distance := NODE_PICK_RADIUS + 3.0
	for bridge in plan.skybridges:
		if bridge == null:
			continue
		for point in bridge.sampled_path(8):
			var distance := world_to_screen(Vector2(point.x, point.z)).distance_to(position)
			if distance <= best_distance:
				best_distance = distance
				best = {"bridge": bridge.id, "position": point}
	return best

func _fused_intersections(footprint: PCGBuildingFootprint) -> Array:
	var result: Array = []
	var seen: Dictionary = {}
	for first_index in footprint.fused_sections.size():
		var first: PCGBuildingFootprint = footprint.fused_sections[first_index]
		for second_index in range(first_index + 1, footprint.fused_sections.size()):
			var second: PCGBuildingFootprint = footprint.fused_sections[second_index]
			var ia := []
			var ib := []
			var pa := Contour.sample(first,ia)
			var pb := Contour.sample(second,ib)
			for first_edge in pa.size():
				var a := pa[first_edge]
				var b := pa[(first_edge+1)%pa.size()]
				for second_edge in pb.size():
					var c := pb[second_edge]
					var d := pb[(second_edge+1)%pb.size()]
					var hit: Variant = Geometry2D.segment_intersects_segment(a, b, c, d)
					if hit == null:
						continue
					var point: Vector2 = hit
					var key := "%d:%d" % [roundi(point.x * 1000.0), roundi(point.y * 1000.0)]
					if seen.has(key):
						continue
					seen[key] = true
					result.append({
						"point": point,
						"participants": [
							{"section": first, "edge_index": ia[first_edge]},
							{"section": second, "edge_index": ib[second_edge]},
						],
					})
	return result

func _source_vertex_visible(footprint: PCGBuildingFootprint,point: Vector2,crossings: Variant = null) -> bool:
	if crossings==null:
		crossings = _fused_intersections(footprint)
	for intersection in crossings:
		if point.distance_to(intersection.point)<.001:
			return false
	return _on_outline(footprint.normalized_polygon(),point)

func _pick_vertex(position: Vector2) -> Dictionary:
	for footprint in plan.footprints:
		if footprint == null:
			continue
		if footprint.is_fused():
			var crossings := _fused_intersections(footprint)
			for intersection in crossings:
				if world_to_screen(intersection["point"]).distance_to(position) <= 12.0:
					return {"id": footprint.id, "kind": &"intersection", "index": 0,
						"point": intersection["point"], "participants": intersection["participants"]}
			for section in footprint.fused_sections:
				for index in section.polygon.size():
					if _source_vertex_visible(footprint,section.polygon[index],crossings) \
							and world_to_screen(section.polygon[index]).distance_to(position) <= 10.0:
						return {"id": footprint.id, "kind": &"source", "section_id": section.id, "index": index}
		else:
			for index in footprint.polygon.size():
				if world_to_screen(footprint.polygon[index]).distance_to(position) <= 10.0:
					return {"id": footprint.id, "kind": &"source", "section_id": &"", "index": index}
	return {}

func _pick_footprint(point: Vector2) -> PCGBuildingFootprint:
	for index in range(plan.footprints.size() - 1, -1, -1):
		var footprint := plan.footprints[index]
		if footprint != null and Geometry2D.is_point_in_polygon(point, footprint.normalized_polygon()):
			if footprint.is_fused() and _section_at_point(footprint,point)==&"":
				continue
			return footprint
	return null

func _pick_edge(position: Vector2) -> Dictionary:
	var best := {}
	var best_distance := EDGE_PICK_RADIUS
	for footprint in plan.footprints:
		if footprint == null:
			continue
		var polygon := footprint.normalized_polygon()
		if polygon.size() < 3:
			continue
		for edge_index in polygon.size():
			var a := polygon[edge_index]
			var b := polygon[(edge_index + 1) % polygon.size()]
			var closest := Geometry2D.get_closest_point_to_segment(screen_to_world(position), a, b)
			var distance := world_to_screen(closest).distance_to(position)
			if distance <= best_distance:
				var length := maxf(a.distance_to(b), 0.001)
				best_distance = distance
				best = {
					"id": footprint.id,
					"edge_index": edge_index,
					"edge_t": clampf(a.distance_to(closest) / length, 0.02, 0.98),
				}
	return best

# 手柄偏移：显式设置优先，否则按 tension 推导对称手柄（顶视图默认也可见可拖）。
func _handle_offset(bridge: PCGSkybridgeDefinition, index: int, kind: StringName) -> Vector3:
	if bridge.has_node_handle(index, kind):
		return bridge.node_handle(index, kind)
	var positions := bridge.node_positions()
	var previous: Vector3 = positions[max(index - 1, 0)]
	var next: Vector3 = positions[min(index + 1, positions.size() - 1)]
	var offset := (next - previous) * (bridge.node_tension(index) / 3.0)
	return offset if kind == &"out" else -offset

func _pick_bridge_node(position: Vector2) -> Dictionary:
	for bridge in plan.skybridges:
		if bridge == null:
			continue
		var positions := bridge.node_positions()
		for index in positions.size():
			var node_screen := world_to_screen(Vector2(positions[index].x, positions[index].z))
			# 手柄优先：命中手柄端点即拖手柄（含推导手柄），其次才选中节点本身。
			for kind in [&"in", &"out"]:
				var handle_pos: Vector3 = positions[index] + _handle_offset(bridge, index, kind)
				var handle_screen := world_to_screen(Vector2(handle_pos.x, handle_pos.z))
				if handle_screen.distance_to(position) <= NODE_PICK_RADIUS - 2.0:
					return {"bridge": bridge.id, "index": index, "handle": kind}
			if node_screen.distance_to(position) <= NODE_PICK_RADIUS:
				return {"bridge": bridge.id, "index": index, "handle": &""}
	return {}

func _street() -> PackedVector2Array:
	var path := PackedVector2Array()
	if not plan.site.is_empty() and plan.site.road.kind!="plan" and plan.terrain_slope.is_zero_approx():
		for i in Site.STEPS+1:
			path.append(Site.station(plan.site.road,float(i)/Site.STEPS))
	return path

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("14242b"))
	if plan == null:
		return
	var unit := _pixels_per_meter()
	var origin := size * 0.5 + _pan_offset
	var stride := unit*(10 if unit<4 else 1)
	for axis in [Vector2.RIGHT,Vector2.DOWN]:
		var start := -floori(origin.dot(axis)/stride)
		var extent := ceili(size.dot(axis)/stride)
		for grid in range(start,start+extent+1):
			var color := Color("2b4149") if grid % 5 != 0 else Color("39535d")
			var p: Vector2 = axis*(origin.dot(axis)+grid*stride)
			draw_line(p,p+axis.orthogonal().abs()*size,color,1.0)
	if floor_tools:
		floor_tools.paint()
		return
	for ground_road in plan.ground_roads:
		if ground_road==null or ground_road.points.size()<2:
			continue
		var points := PackedVector2Array()
		for point in ground_road.points:
			points.append(world_to_screen(point))
		draw_polyline(points,Color("3d4a50"),ground_road.width*unit)
		draw_polyline(points,Color("91aeb7"),1.2,true)
	if road_preview!=null and road_preview.points.size()>=2:
		var preview_points := PackedVector2Array()
		for point in road_preview.points:
			preview_points.append(world_to_screen(point))
		draw_polyline(preview_points,Color("efbd7a66"),road_preview.width*unit)
		draw_polyline(preview_points,Color("efbd7a"),2.,true)
	for outline in road_preview_outlines:
		var preview_outline := PackedVector2Array()
		for point in outline:
			preview_outline.append(world_to_screen(point))
		if not preview_outline.is_empty():
			preview_outline.append(preview_outline[0])
			draw_polyline(preview_outline,Color("70e1d1"),2.,true)
	if road_draft.size()>0:
		var draft := PackedVector2Array()
		for point in road_draft:
			draft.append(world_to_screen(point))
			draw_circle(world_to_screen(point),4.,Color("ffd166"))
		if draft.size()>1:
			draw_polyline(draft,Color("ffd166"),2.,true)
	var road := _street()
	if not road.is_empty():
		for i in road.size():
			road[i] = world_to_screen(road[i])
		draw_polyline(road,Color("465967"),plan.site.road.width*unit)
		draw_polyline(road,Color("efbd7a"),1.5)
	for footprint in plan.footprints:
		if footprint == null:
			continue
		var polygon := footprint.normalized_polygon()
		if polygon.size() < 3:
			continue
		var points := PackedVector2Array()
		for point in polygon:
			points.append(world_to_screen(point))
		var selected := selected_ids.has(footprint.id)
		var fill := footprint.wall_color.darkened(0.2 if selected else 0.45)
		fill.a = 0.9
		if not footprint.is_fused():
			draw_colored_polygon(points, fill)
		var outline := points.duplicate()
		outline.append(points[0])
		draw_polyline(outline, Color("f4c66a") if selected else footprint.wall_color.lightened(0.25), 2.5 if selected else 1.5, true)
		if footprint.is_fused():
			var crossings := _fused_intersections(footprint)
			for section in footprint.fused_sections:
				var section_points := PackedVector2Array()
				for point in section.normalized_polygon():
					section_points.append(world_to_screen(point))
				if section_points.is_empty():
					continue
				draw_colored_polygon(section_points,fill)
				var section_outline := section_points.duplicate()
				section_outline.append(section_points[0])
				var section_color := Color("8fe0d0") if section.id == selected_section_id else Color("9cb7bd")
				draw_polyline(section_outline, section_color, 1.5, true)
				for index in section.polygon.size():
					if _source_vertex_visible(footprint,section.polygon[index],crossings):
						draw_circle(world_to_screen(section.polygon[index]), 4.5 if section.id == selected_section_id else 3.5, section_color)
			for intersection in crossings:
				var screen := world_to_screen(intersection["point"])
				draw_circle(screen, 7.0, Color("ff7967"))
				draw_circle(screen, 3.5, Color("ffe2c7"))
		else:
			for point in footprint.polygon:
				draw_circle(world_to_screen(point), 5.0 if selected else 3.5, Color("ffe29a") if selected else Color("b9d5d8"))
		for section in footprint.fused_sections if footprint.is_fused() else [footprint]:
			for item in section.custom_attachments:
				var poly: PackedVector2Array = section.normalized_polygon()
				if item.edge<0 or item.edge>=poly.size():
					continue
				var a: Vector2 = poly[item.edge]
				var b: Vector2 = poly[(item.edge+1)%poly.size()]
				var tangent := (b-a).normalized()
				var outward := Vector2(tangent.y,-tangent.x)
				var center := a.lerp(b,float(item.u))
				var along := tangent*float(item.width)*.5
				var depth := outward*.12
				var strip := PackedVector2Array([center-along,center+along,center+along+depth,center-along+depth])
				for index in strip.size():
					strip[index] = world_to_screen(strip[index])
				draw_colored_polygon(strip,Color("efbd7a"))
	_draw_road_impacts()
	_draw_connectors()
	_draw_skybridges()
	_draw_knots()
	_paint_edge()

func _draw_road_impacts() -> void:
	for impact in road_preview_impacts:
		var from3: Vector3 = impact.get("from",Vector3.ZERO)
		var to3: Vector3 = impact.get("to",impact.get("from",Vector3.ZERO))
		var from_screen := world_to_screen(Vector2(from3.x,from3.z))
		var to_screen := world_to_screen(Vector2(to3.x,to3.z))
		var conflict: bool = impact.get("kind","move")=="conflict"
		var color := Color("ef9867") if conflict else Color("70e1d1")
		draw_circle(from_screen,5.5,color)
		if conflict:
			draw_line(from_screen+Vector2(-5,-5),from_screen+Vector2(5,5),color,2.,true)
			draw_line(from_screen+Vector2(-5,5),from_screen+Vector2(5,-5),color,2.,true)
		elif from_screen.distance_to(to_screen)>1.:
			draw_line(from_screen,to_screen,color,2.5,true)
			var direction := (to_screen-from_screen).normalized()
			var side := Vector2(-direction.y,direction.x)
			var arrow := PackedVector2Array([to_screen,to_screen-direction*11.+side*5.,to_screen-direction*11.-side*5.,to_screen])
			draw_colored_polygon(arrow,color)
			draw_circle(to_screen,5.,color)

func _draw_connectors() -> void:
	var font := get_theme_default_font()
	for connector in plan.connectors:
		if connector == null:
			continue
		var footprint := plan.get_footprint(connector.building_id)
		if footprint == null:
			continue
		var polygon := footprint.normalized_polygon()
		if polygon.is_empty():
			continue
		var index := clampi(connector.edge_index, 0, polygon.size() - 1)
		var point := polygon[index].lerp(polygon[(index + 1) % polygon.size()], connector.edge_t)
		var screen := world_to_screen(point)
		var is_selected := connector.id == selected_connector_id
		var radius := 9.0 if is_selected else 7.0
		var marker := PackedVector2Array([
			screen + Vector2(0, -radius), screen + Vector2(radius, 0),
			screen + Vector2(0, radius), screen + Vector2(-radius, 0)])
		draw_colored_polygon(marker, Color("ffd166") if is_selected else Color("6fd3c7"))
		draw_polyline(marker + PackedVector2Array([marker[0]]), Color("123c38"), 1.0)
		if interaction_mode==InteractionMode.FOOTPRINT:
			continue
		var label := "F%d" % connector.floor if size.x<460 else "F%d·%s" % [connector.floor,connector.id]
		draw_string(font, screen + Vector2(9, -6), label,
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, 11, Color("ffe3a3") if is_selected else Color("9fe8df"))

func _draw_skybridges() -> void:
	var font := get_theme_default_font()
	for bridge in plan.skybridges:
		if bridge == null:
			continue
		var selected := bridge.id == selected_bridge_id
		var color := Color("f4a66a") if selected else Color("8fb7c9")
		var path := bridge.sampled_path(8)
		if path.size() >= 2:
			var line := PackedVector2Array()
			for point in path:
				line.append(world_to_screen(Vector2(point.x, point.z)))
			draw_polyline(line, color.darkened(0.25), 4.5 if selected else 3.0, true)
			draw_polyline(line, color, 1.5 if selected else 1.0, true)
		if interaction_mode==InteractionMode.FOOTPRINT:
			continue
		var positions := bridge.node_positions()
		for index in positions.size():
			var screen := world_to_screen(Vector2(positions[index].x, positions[index].z))
			# 贝塞尔手柄：节点与手柄端点连线 + 端点小圆点（未显式设置时用推导手柄）。
			for kind in [&"in", &"out"]:
				var handle_pos: Vector3 = positions[index] + _handle_offset(bridge, index, kind)
				var handle_screen := world_to_screen(Vector2(handle_pos.x, handle_pos.z))
				var active := selected and index == selected_node_index
				draw_line(screen, handle_screen,
					Color("ffd166") if active else color.darkened(0.1), 1.5 if active else 1.0)
				draw_circle(handle_screen, 4.5 if active else 3.2,
					Color("ffe3a3") if active else Color("e8c47f"))
			var radius := 6.5 if selected and index == selected_node_index else 4.5
			var rect := Rect2(screen - Vector2(radius, radius), Vector2(radius * 2.0, radius * 2.0))
			draw_rect(rect, Color("ffd9a0") if selected and index == selected_node_index else color)
			draw_rect(rect, Color("1d2f37"), false, 1.0)
			draw_string(font, screen + Vector2(8, -8),
				"%.1fm" % positions[index].y, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 10,
				Color("cfe3ea"))
		if not positions.is_empty():
			var label_at := world_to_screen(Vector2(positions[0].x, positions[0].z))
			draw_string(font, label_at + Vector2(10, 14), String(bridge.id),
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, 11, color.lightened(0.3))
		if absf(bridge.auto_lift) > 0.001:
			var lift_at := world_to_screen(Vector2(positions[0].x, positions[0].z))
			draw_string(font, lift_at + Vector2(10, 26), "自动错开 %+0.2fm" % bridge.auto_lift,
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, 10, Color("e8c47f"))
