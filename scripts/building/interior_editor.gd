extends ConfirmationDialog

const Routes = preload("res://scripts/building/interior_routes.gd")
signal submitted(section_id: StringName, spec: Dictionary)

var section: PCGBuildingFootprint
var canvas := Control.new()
var note := Label.new()
var draw_mode := "stairs"
var start := Vector2.ZERO
var end := Vector2.ZERO
var drawing := false
var status := Label.new()
var stairs_button: Button
var hall_button: Button
var wall_button: Button
var template_mode := false
var room_button: Button
var erase_button: Button
var rooms := preload("res://scripts/building/room_tool.gd").new()
var wall_tools := WallTools.new()
var program := OptionButton.new()
var history := []
var future := []
var undo_button: Button
var redo_button: Button
var focus := Vector2.ZERO
var zoom := 1.0
var solution := {}

func _button(row: HBoxContainer,label: String,fn: Callable) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.pressed.connect(fn)
	btn.custom_minimum_size.y = 35
	row.add_child(btn)
	return btn

func _ready():
	ok_button_text = "应用布局"
	cancel_button_text = "取消"
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation",10)
	add_child(layout)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",9)
	layout.add_child(row)
	for value in Routes.USES.values():
		program.add_item(value)
	row.add_child(program)
	program.item_selected.connect(_change_use)
	stairs_button = _button(row,"楼梯  ↗",_mode.bind("stairs"))
	hall_button = _button(row,"通道  ＋",_mode.bind("halls"))
	wall_button = _button(row,"隔墙",_mode.bind("walls"))
	room_button = _button(row,"框选房间",_mode.bind("room"))
	if template_mode:
		erase_button = _button(row,"擦除",_mode.bind("erase"))
	undo_button = _button(row,"撤销",_undo)
	redo_button = _button(row,"重做",_redo)
	undo_button.tooltip_text = "⌘/Ctrl + Z"
	redo_button.tooltip_text = "⌘/Ctrl + Shift + Z"
	_button(row,"恢复自动梯",_auto)
	_button(row,"清空通道",_clear)
	_button(row,"清空隔墙",_clear_walls)
	layout.add_child(wall_tools)
	layout.add_child(rooms)
	rooms.proposed.connect(_apply)
	rooms.picked.connect(func(): _refresh(solution))
	rooms.feedback.connect(func(msg):
		status.text = msg
		status.add_theme_color_override("font_color",Color("ffb27b")))
	wall_tools.changed.connect(func():
		rooms.cancel()
		drawing = false
		if section:
			_refresh())
	layout.add_child(note)
	canvas.custom_minimum_size = Vector2(650,345)
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.mouse_default_cursor_shape = Control.CURSOR_CROSS
	canvas.clip_contents = true
	canvas.draw.connect(_draw_map)
	canvas.gui_input.connect(_drag)
	layout.add_child(canvas)
	layout.add_child(status)
	confirmed.connect(_submit)
	_mode("stairs")

func edit(footprint: PCGBuildingFootprint):
	section = footprint.duplicate(true)
	section.attic_ports = footprint.attic_ports
	rooms.reset()
	title = "室内布局   /   %s   ·   %d 层   ·   层高 %.2f m" % [section.id,section.floors,section.floor_height]
	history.clear()
	future.clear()
	wall_tools.choose("draw")
	drawing = false
	_refresh()
	popup_centered(Vector2i(840,560))

func _mode(value: String):
	draw_mode = value
	stairs_button.disabled = draw_mode=="stairs"
	hall_button.disabled = draw_mode=="halls"
	wall_button.disabled = draw_mode=="walls"
	room_button.disabled = draw_mode=="room"
	rooms.visible = room_button.disabled
	rooms.cancel()
	if template_mode:
		erase_button.disabled = draw_mode=="erase"
	wall_tools.visible = wall_button.disabled
	drawing = false
	if section:
		_refresh()

# This window edits a private copy. Applying the layout creates one
# workbench command. No shortcut inside the dialog may undo the parent.
func _input(event: InputEvent):
	if visible and draw_mode=="room" and rooms.rotate_key(event):
		set_input_as_handled()
		return
	if visible and event is InputEventKey and event.pressed and not event.echo \
			and event.keycode==KEY_Z and (event.meta_pressed or event.ctrl_pressed):
		history_shortcut(event.shift_pressed)
		set_input_as_handled()

func history_shortcut(redo: bool):
	if redo:
		_redo()
	else:
		_undo()

func _change_use(index: int):
	var spec := section.interior_design.duplicate(true)
	spec.use = Routes.USES.keys()[index]
	_apply(spec)

func _undo():
	_restore(history,future)

func _redo():
	_restore(future,history)

func _restore(source: Array,dest: Array):
	if rooms.pressed:
		rooms.cancel()
		return
	if drawing:
		drawing = false
		canvas.queue_redraw()
		return
	if not source.is_empty():
		dest.append(section.interior_design)
		section.interior_design = source.pop_back()
		_refresh()

func _auto():
	var spec := section.interior_design.duplicate(true)
	spec.stairs = []
	_apply(spec)

func _clear():
	var spec := section.interior_design.duplicate(true)
	spec.halls = []
	_apply(spec)

func _clear_walls():
	var spec := section.interior_design.duplicate(true)
	spec.erase("walls")
	_apply(spec)

func _submit():
	if solution.error=="":
		submitted.emit(section.id,section.interior_design.duplicate(true))

func _refresh(solved := {}):
	var spec := section.interior_design
	program.select(Routes.USES.keys().find(spec.use))
	solution = Routes.solve(section) if solved.is_empty() else solved
	if solution.error=="":
		rooms.bind_target(section,solution,-1,canvas,project)
	var auto := "自动" if spec.stairs.is_empty() else "手绘"
	note.text = "⌘/Ctrl+Z 撤销 · 加 Shift 重做   /   %s梯宽 %.2f m   /   通道宽 %.2f m   /   标准层 · 保留单层覆盖" % [auto,Routes.STAIR[spec.use],Routes.AISLE[spec.use]]
	status.text = "橙色为上行梯，青色为通道，浅色为隔墙。选隔墙可画墙和设置门洞。"
	if section.floors==1:
		status.text = "单层建筑只预留梯线，增加楼层后生成梯段。"
	if template_mode:
		note.text = "⌘/Ctrl+Z 撤销 · 加 Shift 重做   /   %s梯宽 %.2f m   /   通道宽 %.2f m   /   梯段应用时按目标层高复核" % [auto,Routes.STAIR[spec.use],Routes.AISLE[spec.use]]
		status.text = "拖动楼梯中心线，箭头指向上层。"
	if draw_mode=="room":
		status.text = "拖框新建 · 点房间选中 · 拖边移墙 · R 转向 · 拖圆点移门 · 自动优先朝向最近通道"
	if draw_mode=="erase":
		status.text = "点击隔墙、通道或楼梯的中心线，删除该段。"
	if draw_mode=="halls":
		status.text = "蓝色仅标预留净宽，其他空地也可走 · 柱、墙和楼梯避让 · 靠墙自动对齐"
	if draw_mode=="walls":
		status.text = wall_tools.HINTS[wall_tools.action]
	if solution.error!="" or solution.warning!="":
		status.text = solution.error+solution.warning
	status.add_theme_color_override("font_color",Color("ffb27b" if solution.error+solution.warning!="" else "78e3cc"))
	get_ok_button().disabled = solution.error!=""
	undo_button.disabled = history.is_empty()
	redo_button.disabled = future.is_empty()
	canvas.queue_redraw()

func project(p: Vector2) -> Vector2:
	return (p-focus)*zoom+canvas.size*.5

func _map_points(poly: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for p in poly:
		result.append(project(p))
	return result

func _draw_map():
	if not section:
		return
	var polygon := section.normalized_polygon()
	var bounds := Rect2(polygon[0],Vector2.ZERO)
	for pt in polygon:
		bounds = bounds.expand(pt)
	focus = bounds.get_center()
	zoom = minf((canvas.size.x-60)/bounds.size.x,(canvas.size.y-48)/bounds.size.y)
	canvas.draw_rect(Rect2(Vector2.ZERO,canvas.size),Color("101a24"))
	var pts := _map_points(polygon)
	canvas.draw_colored_polygon(pts,Color("293e50"))
	var pitch := maxf(1,ceilf(15/zoom))
	for i in range(-ceili(canvas.size.x*.5/(pitch*zoom)),ceili(canvas.size.x*.5/(pitch*zoom))+1):
		var x := canvas.size.x*.5+i*pitch*zoom
		canvas.draw_line(Vector2(x,0),Vector2(x,canvas.size.y),Color("ffffff13"))
	for i in range(-ceili(canvas.size.y*.5/(pitch*zoom)),ceili(canvas.size.y*.5/(pitch*zoom))+1):
		var y := canvas.size.y*.5+i*pitch*zoom
		canvas.draw_line(Vector2(0,y),Vector2(canvas.size.x,y),Color("ffffff13"))
	if draw_mode=="halls":
		for skin in FootprintGeometryOps.wall_rooms(polygon,Routes.INSET):
			var outline := _map_points(skin)
			outline.append(outline[0])
			canvas.draw_polyline(outline,Color("8fa9b7"),1.5,true)
	pts.append(pts[0])
	canvas.draw_polyline(pts,Color("aac1d2"),3,true)
	canvas.draw_string(ThemeDB.fallback_font,Vector2(14,22),"%.0f m / 格" % pitch,HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("c4d3dd"))
	paint_routes(canvas,solution,project,section.floor_height)
	if draw_mode=="room":
		rooms.paint()
	elif draw_mode=="walls" and wall_tools.action=="slide":
		rooms.paint_slide()
	elif drawing and draw_mode=="walls":
		paint_wall_preview(canvas,section,start,end,project)
	elif drawing and draw_mode=="halls":
		paint_hall_preview(canvas,section,start,end,project)
	elif drawing:
		var col := Color("ffc67b") if draw_mode=="stairs" else Color("72f2e2")
		canvas.draw_line(project(start),project(end),col,3,true)
		canvas.draw_string(ThemeDB.fallback_font,project(end)+Vector2(5,-6),"%.2f m" % start.distance_to(end),HORIZONTAL_ALIGNMENT_LEFT,-1,15,col)

func _drag(event):
	if draw_mode=="walls" and wall_tools.action=="slide" and event is InputEventMouse:
		if rooms.drag_wall(event,(event.position-canvas.size*.5)/zoom+focus,zoom): return
	if draw_mode=="room" and event is InputEventMouse:
		if rooms.handle(event,(event.position-canvas.size*.5)/zoom+focus,zoom):
			return
	if event is InputEventMouseMotion and drawing:
		end = (event.position-canvas.size*.5)/zoom+focus
		canvas.queue_redraw()
	if not event is InputEventMouseButton:
		return
	if event.button_index==MOUSE_BUTTON_RIGHT and event.pressed:
		_undo()
	if event.button_index!=MOUSE_BUTTON_LEFT:
		return
	var p: Vector2 = (event.position-canvas.size*.5)/zoom+focus
	if draw_mode=="erase":
		if event.pressed:
			_erase_at(p)
		return
	if draw_mode=="walls" and wall_tools.action!="draw":
		if event.pressed:
			var spec := section.interior_design.duplicate(true)
			var error := Routes.set_door(spec,-1,solution.walls,p,wall_tools.action,clampf(9./zoom,.08,.55))
			if error=="":
				_apply(spec)
			else:
				status.text = error
				status.add_theme_color_override("font_color",Color("ffb27b"))
		return
	if event.pressed:
		start = p
		end = p
		drawing = true
	elif drawing:
		drawing = false
		var spec := section.interior_design.duplicate(true)
		var coords := Routes.encode(section,start,p)
		if draw_mode=="halls":
			var gesture := Routes.hall_gesture(section,start,p)
			if not gesture.valid:
				status.text = Routes.HALL_ERROR
				status.add_theme_color_override("font_color",Color("ffb27b"))
				canvas.queue_redraw()
				return
			coords = gesture.coords
		Routes.edit(spec,-1,draw_mode,coords)
		_apply(spec)

func _erase_at(p: Vector2):
	var nearest := clampf(10./zoom,.12,.5)
	var field := ""
	var index := -1
	for key in ["walls","halls","stairs"]:
		var lines: Array = solution[key] if key!="stairs" else [solution.stair]
		for i in lines.size():
			if lines[i].is_empty():
				continue
			var distance := p.distance_to(Geometry2D.get_closest_point_to_segment(p,lines[i].a,lines[i].b))
			if distance<=nearest:
				nearest = distance
				field = key
				index = i
	if index>=0:
		var spec := section.interior_design.duplicate(true)
		if field=="stairs":
			spec.stairs = []
		else:
			spec[field].remove_at(index)
		_apply(spec)

func _apply(spec: Dictionary):
	var previous := section.interior_design
	section.interior_design = spec
	var solved := Routes.solve(section)
	if solved.error=="" and solved.warning!="" and solution.error=="":
		solved.error = Routes.lost_stair(solution,solved)
	if solved.error!="":
		section.interior_design = previous
		_refresh()
		status.text = solved.error
		status.add_theme_color_override("font_color",Color("ffb27b"))
		return
	if previous!=spec:
		history.append(previous)
		future.clear()
	_refresh(solved)

class WallTools extends HBoxContainer:
	signal changed
	var action := "draw"
	var buttons := {}
	const LABELS = {"draw":"画墙","slide":"平移","solid":"实墙","open":"空门洞","leaf":"带门扇"}
	const HINTS = {"slide":"拖墙平移，相连隔墙同步伸缩","draw":"拖线画墙，端点距内壁 0.32 m 内吸附",
		"solid":"点击已有门洞，补回实墙",
		"open":"点击墙面开 1 m 门洞，点门扇可拆除",
		"leaf":"点击墙面或空门洞，放置关闭的门扇"}

	func _init():
		var group := ButtonGroup.new()
		for key in LABELS:
			var button := Button.new()
			button.text = LABELS[key]
			button.tooltip_text = HINTS[key]
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.toggle_mode = true
			button.button_group = group
			button.add_theme_color_override("font_pressed_color",Color("7ce7d5"))
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(choose.bind(key))
			buttons[key] = button
			add_child(button)
		buttons.draw.button_pressed = true
		hide()

	func choose(key: String):
		action = key
		for value in buttons:
			buttons[value].set_pressed_no_signal(value==key)
		changed.emit()

static func paint_hall_preview(view: Control,f,a: Vector2,b: Vector2,project_point: Callable,grid := 0.):
	var gesture := Routes.hall_gesture(f,a,b,grid)
	var width: float = Routes.AISLE[f.interior_design.use]
	var route := Routes.line(f,gesture.coords,width)
	if route.a.is_equal_approx(route.b):
		return
	var path := PackedVector2Array()
	for corner in route.zone:
		path.append(project_point.call(corner))
	var color := Color("74f9d9") if gesture.valid else Color("ff936d")
	view.draw_colored_polygon(path,Color(color,.32))
	path.append(path[0])
	view.draw_polyline(path,color,2,true)
	var p: Vector2 = project_point.call(route.a)
	var q: Vector2 = project_point.call(route.b)
	view.draw_dashed_line(p,q,Color.WHITE,1.5,5.)
	var caption := "%.2f × %.2f m" % [route.a.distance_to(route.b),width]
	if gesture.snapped:
		caption += "  贴墙"
	var font := view.get_theme_default_font()
	var span := font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,13)
	var pos := ((p+q)*.5+Vector2(-span.x*.5,-6)).clamp(Vector2(7,21),view.size-Vector2(span.x+7,8))
	view.draw_rect(Rect2(pos-Vector2(4,15),span+Vector2(8,4)),Color("101a24e8"))
	view.draw_string(font,pos,caption,HORIZONTAL_ALIGNMENT_LEFT,-1,13,color)

static func paint_wall_preview(view: Control,f,a: Vector2,b: Vector2,project_point: Callable):
	var path := Routes.wall_path(f,a,b)
	if path.is_empty():
		view.draw_line(project_point.call(a),project_point.call(b),Color("ec9768"),2,true)
		return
	var start_point: Vector2 = project_point.call(path.a)
	var end_point: Vector2 = project_point.call(path.b)
	view.draw_line(start_point,end_point,Color.WHITE,3,true)
	for p in [start_point if path.left else null,end_point if path.right else null]:
		if p!=null:
			view.draw_circle(p,5,Color("74f9d9"))
			view.draw_circle(p,2,Color("203744"))
	view.draw_string(view.get_theme_default_font(),(start_point+end_point)*.5+Vector2(3,-6),
		"%.2f m" % path.a.distance_to(path.b),HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color.WHITE)

static func _paint_wall(view: Control,wall: Dictionary,project_point: Callable):
	for solid in wall.solid:
		var path := PackedVector2Array()
		for corner in solid:
			path.append(project_point.call(corner))
		view.draw_colored_polygon(path,Color("e2e9e4"))
		path.append(path[0])
		view.draw_polyline(path,Color("e2e9e4"),.8,true)
	for door in wall.doors:
		var a: Vector2 = project_point.call(door.a)
		var b: Vector2 = project_point.call(door.b)
		var normal := (b-a).normalized().orthogonal()
		var color := Color("f2a759") if door.kind=="leaf" else Color("7ce7d5")
		for p in [a,b]:
			view.draw_line(p-normal*4,p+normal*4,color,2,true)
		if door.kind=="leaf":
			view.draw_line(a,b,color,3,true)
			view.draw_circle(a.lerp(b,.8)+normal*2,2,Color.WHITE)
		else:
			view.draw_dashed_line(a,b,color,1.,3.)


static func paint_routes(view: Control,plan: Dictionary,project_point: Callable,height: float):
	var voids:Array = plan.get("voids",[])
	if not voids.is_empty():
		var outline:PackedVector2Array = voids[0]
		for i in range(1,voids.size()):
			var joined := Geometry2D.merge_polygons(outline,voids[i])
			if joined.size()==1: outline = joined[0]
		var pts := PackedVector2Array()
		for corner in outline: pts.append(project_point.call(corner))
		view.draw_colored_polygon(pts,Color("101c2afa"))
		var at := FootprintGeometryOps.polygon_bounds(pts).get_center()
		pts.append(pts[0])
		view.draw_polyline(pts,Color("e7ae68"),1.5,true)
		view.draw_string(view.get_theme_default_font(),at+Vector2(-26,5),"通高挑空",HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color("ffd499"))
	for field in ["halls","walls","stair","incoming"]:
		var routes: Array = plan[field] if plan[field] is Array else [plan[field]]
		for route in routes:
			if route.is_empty():
				continue
			if field=="walls":
				_paint_wall(view,route,project_point)
				continue
			var p := PackedVector2Array()
			for q in route.zone:
				p.append(project_point.call(q))
			var a: Vector2 = project_point.call(route.a)
			var b: Vector2 = project_point.call(route.b)
			match field:
				"incoming":
					p.append(p[0])
					view.draw_polyline(p,Color("cd9dff"),2,true)
				"halls":
					view.draw_colored_polygon(p,Color("35c7b390"))
					view.draw_line(a,b,Color("82ffe1"),2,true)
				"stair":
					view.draw_colored_polygon(p,Color("bf7640"))
					var folded: bool = route.get("folded",false)
					var n := ceili(height/Routes.MAX_RISE/(2 if folded else 1))
					var ratio: float = 1.-Routes.LANDING/route.a.distance_to(route.b) if folded else 1.
					for i in n+1:
						var t := float(i)/n*ratio
						view.draw_line(p[0].lerp(p[1],t),p[3].lerp(p[2],t),Color("f3bf85"),1,true)
					if folded:
						var side := (p[3]-p[0])*.25
						view.draw_polyline(PackedVector2Array([a-side,b-side,b+side]),Color.WHITE,2,true)
						var previous := a
						a = b+side
						b = previous+side
					view.draw_line(a,b,Color.WHITE,2,true)
					for angle in [-.5,.5]:
						view.draw_line(b,b+(a-b).normalized().rotated(angle)*10,Color.WHITE,2,true)
