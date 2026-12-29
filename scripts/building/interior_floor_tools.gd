extends VBoxContainer

const Routes = preload("res://scripts/building/interior_routes.gd")
const Editor = preload("res://scripts/building/interior_editor.gd")
var rooms := preload("res://scripts/building/room_tool.gd").new()
var wall_tools := Editor.WallTools.new()
var host
var view: PCGBuildingPlanEditor
var section: PCGBuildingFootprint
var level := 0
var mode := "stairs"
var layout := {}
var selector := OptionButton.new()
var program := OptionButton.new()
var hint := Label.new()
var clear_button: Button
var modes := {}
var start := Vector2.ZERO
var end := Vector2.ZERO
var dragging := false
var saved := {}
var materials := {}
var visibility := {}
var cut_shader := Shader.new()

func setup(workbench, editor: PCGBuildingPlanEditor):
	host = workbench
	view = editor
	hide()
	var top := HBoxContainer.new()
	add_child(top)
	top.add_child(selector)
	selector.size_flags_horizontal = SIZE_EXPAND_FILL
	selector.item_selected.connect(select_level)
	top.add_child(program)
	for item in Routes.USES.values():
		program.add_item(item)
	program.tooltip_text = "整栋或当前来源分区的用途"
	program.item_selected.connect(_use)
	_add(top,"恢复标准层",_reset)
	var row := HBoxContainer.new()
	add_child(row)
	for field in ["stairs","halls","walls","room"]:
		var label: String = {"stairs":"上行梯","halls":"通道","walls":"隔墙","room":"房间"}[field]
		modes[field] = _add(row,label,_mode.bind(field))
		modes[field].toggle_mode = true
	clear_button = _add(row,"清除此类",_clear)
	add_child(wall_tools)
	add_child(rooms)
	rooms.proposed.connect(_commit)
	rooms.picked.connect(func(): _mode(mode))
	rooms.feedback.connect(func(msg): _message(msg,true))
	wall_tools.changed.connect(func():
		rooms.cancel()
		if visible:
			_mode(mode)
			view.queue_redraw())
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size",13)
	add_child(hint)
	cut_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec4 tint : source_color;
uniform float cut;
varying float height;
void vertex() { height = (MODEL_MATRIX * vec4(VERTEX,1.0)).y; }
void fragment() {
	if (height>cut) { discard; }
	vec3 normal = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float light = 0.58 + 0.42 * max(dot(normal,normalize(vec3(-0.55,0.85,0.25))),0.0);
	ALBEDO = tint.rgb * light;
}
"""

func _add(row: Control,label: String,fn: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	b.pressed.connect(fn)
	row.add_child(b)
	return b

func enter():
	if visible:
		return
	var target: PCGBuildingFootprint = host._route_target()
	if not target or host.selected_ids.size()!=1:
		host.footprint_tab_button.set_pressed_no_signal(true)
		host.status_label.text = "请先在主体平面选中一栋建筑，融合建筑请点选来源分区。"
		return
	host._exit_interior_preview()
	host.floor_tab.set_pressed_no_signal(true)
	saved = {"pan":view._pan_offset,"zoom":view._zoom,"target":host.camera_target,
		"yaw":host.camera_yaw,"pitch":host.camera_pitch,"distance":host.camera_distance,
		"gizmos":host.gizmos.visible}
	view.floor_tools = self
	view.mouse_default_cursor_shape = Control.CURSOR_CROSS
	host.gizmos.hide()
	host.attachment_button.disabled = true
	host.tool_scroll.hide()
	host.plan_hint.hide()
	wall_tools.choose("draw")
	rooms.reset()
	show()
	level = 0
	mode = "stairs"
	refresh()
	view.fit_to_content()
	var bounds := FootprintGeometryOps.polygon_bounds(section.normalized_polygon())
	host.camera_pitch = 1.13
	host.camera_yaw = -.38
	host.camera_distance = maxf(6.,bounds.size.length()*1.48)
	host._update_camera()

func example():
	var next := host.plan.duplicate(true) as PCGBuildingPlan
	var studio := PCGBuildingFootprint.new()
	var serial := next.footprints.size()+1
	studio.id = &"Office_%d" % serial
	while next.get_footprint(studio.id):
		serial += 1
		studio.id = &"Office_%d" % serial
	var a := Vector2(ceilf(host._plan_bounds().end.x)+3,0)
	studio.polygon = PackedVector2Array([a,a+Vector2(12,0),a+Vector2(12,9),a+Vector2(0,9)])
	studio.floor_height = 3.
	studio.interior_design = {"use":"office","stairs":[2000,2000,8000,2000],"halls":[[1000,4500,11000,4500]],
		"levels":{"1":{"stairs":[9000,7000,3000,7000],"walls":[{"line":[0,3250,12000,3250],
			"doors":[{"at":4500,"kind":"open"},{"at":7750,"kind":"leaf"}]}]}}}
	next.footprints.append(studio)
	if next.site.has("road") and host._road_conflict(next):
		_message("示例位置与道路冲突，请调整道路后再试",true)
		return
	leave()
	if host._replace_plan(next,"添加三层办公楼示例"):
		host._select_footprint(studio.id)
		enter()
		select_level(1)
	else:
		host.footprint_tab_button.set_pressed_no_signal(true)

func leave():
	if not visible:
		return
	_restore()
	rooms.reset()
	dragging = false
	hide()
	view.floor_tools = null
	host.attachment_button.disabled = false
	host.tool_scroll.show()
	host.plan_hint.show()
	host.gizmos.visible = saved.gizmos
	host.camera_target = saved.target
	host.camera_yaw = saved.yaw
	host.camera_pitch = saved.pitch
	host.camera_distance = saved.distance
	host._update_camera()
	view._pan_offset = saved.pan
	view._zoom = saved.zoom
	view.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	view.queue_redraw()
	view.zoom_changed.emit(view._zoom)
	section = null

func select_level(index: int):
	level = index
	refresh()

func refresh():
	if not visible:
		return
	var previous := section
	section = host._route_target()
	if not section or not host.building_nodes.has(host.selected_id) or host.selected_ids.size()!=1:
		leave()
		host.footprint_tab_button.set_pressed_no_signal(true)
		return
	var solved := Routes.solve(section)
	if solved.error!="":
		_message(solved.error,true)
		return
	level = mini(level,section.floors-1)
	layout = solved.levels[level]
	var refocus := previous==null or previous.id!=section.id or rooms.level!=level
	rooms.bind_target(section,layout,level,view,view.world_to_screen)
	selector.clear()
	for i in section.floors:
		selector.add_item("%dF%s" % [i+1,"  •" if section.interior_design.get("levels",{}).has(str(i)) else ""])
	selector.select(level)
	program.select(Routes.USES.keys().find(section.interior_design.use))
	modes.stairs.disabled = level==section.floors-1 and not Routes.Roof.attic(section)
	_mode("halls" if modes.stairs.disabled and mode=="stairs" else mode)
	var bounds := FootprintGeometryOps.polygon_bounds(section.normalized_polygon())
	var y := section.ground_elevation + level*section.floor_height
	if refocus:
		host.camera_target = Vector3(bounds.get_center().x,y+.4,bounds.get_center().y)
		host._update_camera()
	_restore()
	for id in host.building_nodes:
		var node: Node3D = host.building_nodes[id]
		visibility[node] = node.visible
		node.visible = id==host.selected_id
	if host.skybridge_root:
		visibility[host.skybridge_root] = host.skybridge_root.visible
		host.skybridge_root.hide()
	_slice(host.building_nodes[host.selected_id],y+minf(1.,section.floor_height*.5),{})
	host.status_label.text = "%s  ·  %dF  /  标高 %.2f m    左键拖线 · 中键平移 · Ctrl/⌘ Z 撤销    ● 独立布局" % [section.id,level+1,y]
	view.queue_redraw()

func _slice(node: Node,cut: float,palette: Dictionary):
	if node.name==&"StandardComponents":
		visibility[node] = node.visible
		node.hide()
		return
	if node is MeshInstance3D and node.visible:
		var kind := String(node.get_meta("structure_kind",node.get_meta("wall_role","")))
		var color: Color = {"stair_flight":Color("edab61"),"floor_steps":Color("edab61"),
			"corridor":Color("35bda9"),"partition":Color("e0e7dc"),"door_leaf":Color("f19c49"),"door_trim":Color("33434b"),"interior":Color("c6d2d6"),
			"floor_slab":Color("647582"),"building_caps":Color("647582")}.get(kind,Color("9aabae"))
		if not layout.get("voids",[]).is_empty() and kind in ["floor_slab","building_caps"]:
			color = Color("94c3c7") if int(node.get_meta("floor",0))==level else Color("263c50")
		if not palette.has(color):
			var mat := ShaderMaterial.new()
			mat.shader = cut_shader
			mat.set_shader_parameter("cut",cut)
			mat.set_shader_parameter("tint",color)
			palette[color] = mat
		materials[node] = node.material_override
		node.material_override = palette[color]
	for child in node.get_children():
		_slice(child,cut,palette)

func _restore():
	for node in materials:
		if is_instance_valid(node):
			node.material_override = materials[node]
	for node in visibility:
		if is_instance_valid(node):
			node.visible = visibility[node]
	materials.clear()
	visibility.clear()

func _message(value: String,warning := false):
	hint.text = value
	hint.add_theme_color_override("font_color",Color("ffb27b" if warning else "96d6ce"))

func _mode(value: String):
	if mode!=value: rooms.cancel()
	mode = value
	rooms.visible = mode=="room"
	dragging = false
	for key in modes:
		modes[key].set_pressed_no_signal(key==mode)
	wall_tools.visible = mode=="walls"
	clear_button.text = {"stairs":"自动梯","halls":"清空通道","walls":"清空隔墙","room":"新建"}[mode]
	clear_button.visible = mode!="room" and (mode!="walls" or wall_tools.action=="draw")
	var use: String = section.interior_design.use
	var label: String = {"stairs":"梯宽 %.2f m · 直跑最短 %.2f m" % [Routes.STAIR[use],.21*ceili(section.floor_height/Routes.MAX_RISE)],
		"halls":"预留通道 %.2f m · 柱、墙、楼梯避让" % Routes.AISLE[use],"room":"默认本层 · 点选房间后拖边移墙","walls":wall_tools.HINTS[wall_tools.action]}[mode]
	var tip := "青色虚线为空洞，橙色实线为门扇。" if mode=="walls" else "紫色为下层梯洞，拖线只改本层。"
	if mode=="halls":
		tip = "蓝色仅标预留净宽，其他空地也可走"
	elif mode=="room":
		tip = "R 转向 · 拖圆点移门 · 自动朝向通道"
	_message(label+"\n"+(layout.warning if layout.warning!="" else tip),layout.warning!="")

func _use(index: int):
	var spec := section.interior_design.duplicate(true)
	spec.use = Routes.USES.keys()[index]
	_commit(spec)

func _reset():
	var spec := section.interior_design.duplicate(true)
	Routes.reset(spec,level)
	_commit(spec)

func _clear():
	var spec := section.interior_design.duplicate(true)
	Routes.edit(spec,level,mode,[])
	_commit(spec)

func _commit(spec: Dictionary):
	var candidate := section.duplicate(true) as PCGBuildingFootprint
	candidate.attic_ports = section.attic_ports
	candidate.interior_design = spec
	var solved := Routes.solve(candidate)
	if solved.error!="":
		program.select(Routes.USES.keys().find(section.interior_design.use))
		_message(solved.error,true)
		return
	var lost := Routes.lost_stair(Routes.solve(section),solved)
	if lost!="":
		_message(lost,true)
		program.select(Routes.USES.keys().find(section.interior_design.use))
		return
	if spec!=section.interior_design:
		host._submit_routes(section.id,spec)

func handle(event: InputEvent) -> bool:
	if mode=="walls" and wall_tools.action=="slide" and event is InputEventMouse:
		return rooms.drag_wall(event,view.screen_to_world(event.position),view._pixels_per_meter())
	if mode=="room" and event is InputEventMouse:
		return rooms.handle(event,view.screen_to_world(event.position),view._pixels_per_meter())
	if event is InputEventMouseMotion and dragging:
		end = view.screen_to_world(event.position)
		if mode!="halls":
			end = end.snapped(Vector2.ONE*.25)
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		var point := view.screen_to_world(event.position)
		if mode=="walls" and wall_tools.action!="draw":
			if event.pressed:
				var spec := section.interior_design.duplicate(true)
				var error := Routes.set_door(spec,level,layout.walls,point,wall_tools.action,
					clampf(9./view._pixels_per_meter(),.08,.55))
				if error!="":
					_message(error,true)
				else:
					_commit(spec)
			return true
		end = point if mode=="halls" else point.snapped(Vector2.ONE*.25)
		if event.pressed:
			dragging = true
			start = end
		elif dragging:
			dragging = false
			var spec := section.interior_design.duplicate(true)
			var coords := Routes.encode(section,start,end)
			if mode=="halls":
				var gesture := Routes.hall_gesture(section,start,end,.25)
				if not gesture.valid:
					_message(Routes.HALL_ERROR,true)
					view.queue_redraw()
					return true
				coords = gesture.coords
			Routes.edit(spec,level,mode,coords)
			_commit(spec)
	else:
		return false
	view.queue_redraw()
	return true

func paint():
	var poly := section.normalized_polygon()
	var shapes := [poly]
	shapes.append_array(FootprintGeometryOps.wall_rooms(poly,Routes.INSET))
	for shape in shapes:
		var path := PackedVector2Array()
		for point in shape:
			path.append(view.world_to_screen(point))
		view.draw_colored_polygon(path,Color("97adb9" if shape==poly else "203744de"))
		path.append(path[0])
		view.draw_polyline(path,Color("c8dfe3"),1.2,true)
	Editor.paint_routes(view,layout,view.world_to_screen,section.floor_height)
	if mode=="room":
		rooms.paint()
	elif mode=="walls" and wall_tools.action=="slide":
		rooms.paint_slide()
	elif dragging and mode=="walls":
		Editor.paint_wall_preview(view,section,start,end,view.world_to_screen)
	elif dragging and mode=="halls":
		Editor.paint_hall_preview(view,section,start,end,view.world_to_screen,.25)
	elif dragging:
		var a := view.world_to_screen(start)
		var b := view.world_to_screen(end)
		view.draw_line(a,b,Color.WHITE,3,true)
		view.draw_string(view.get_theme_default_font(),b+Vector2(4,-5),"%.2f m" % start.distance_to(end))
