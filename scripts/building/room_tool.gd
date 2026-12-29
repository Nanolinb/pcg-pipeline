extends VBoxContainer
# Rooms are still ordinary wall strokes. Identify the closed rectangular groups
# emitted by the original rectangle tool, including rotated template copies.
const Routes = preload("res://scripts/building/interior_routes.gd")
const Slide = preload("res://scripts/building/wall_slide.gd")
var all_floors := Button.new()
var wall_index := -1
var sliding := false
var slide_preview := {}
var original := []
var resizing := false
const TYPES := ["open","leaf","solid"]
const SIDES := ["↑","→","↓","←"]
signal proposed(spec: Dictionary)
signal feedback(message: String)
signal picked
var section: PCGBuildingFootprint
var level := -1
var layout := {}
var directions := []
var entry := OptionButton.new()
var location := OptionButton.new()
var deselect := Button.new()
var facing := -1
var fraction := .5
var selected := {}
var pressed := false
var moving := false
var start := Vector2.ZERO
var end := Vector2.ZERO
var preview := {}
var view: Control
var projector: Callable
var tolerance := .18

func _init():
	var row := HBoxContainer.new()
	add_child(row)
	for i in range(-1,4):
		var btn := Button.new()
		btn.text = "自动" if i<0 else SIDES[i]
		btn.tooltip_text = "优先朝向最近的通道" if i<0 else "入口朝向 "+SIDES[i]
		btn.toggle_mode = true
		btn.size_flags_horizontal = SIZE_EXPAND_FILL
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(orient.bind(i))
		btn.add_theme_color_override("font_pressed_color",Color("72f2d7"))
		row.add_child(btn)
		directions.append(btn)
	var rotate := Button.new()
	rotate.text = "↻ R"
	rotate.tooltip_text = "顺时针转动入口 90°"
	rotate.focus_mode = Control.FOCUS_NONE
	rotate.pressed.connect(turn)
	row.add_child(rotate)
	row = HBoxContainer.new()
	add_child(row)
	for option in [entry,location]:
		option.size_flags_horizontal = SIZE_EXPAND_FILL
		option.focus_mode = Control.FOCUS_NONE
		row.add_child(option)
	for label in ["空门洞","带门扇","实墙"]:
		entry.add_item(label)
	for label in ["靠左","居中","靠右","自由拖动"]:
		location.add_item(label)
	location.select(1)
	location.tooltip_text = "从房内面向出口看左右。拖动圆点可沿墙调整。"
	entry.item_selected.connect(func(_i): _changed())
	location.item_selected.connect(func(index):
		if index==3: feedback.emit("拖动门洞圆点，移到目标墙面。")
		else: _changed())
	deselect.text = "新建"
	deselect.tooltip_text = "取消选中，继续框选新房间"
	deselect.focus_mode = Control.FOCUS_NONE
	deselect.pressed.connect(reset)
	deselect.pressed.connect(picked.emit)
	row.add_child(deselect)
	all_floors.text = "当前房间应用到全楼"
	all_floors.tooltip_text = "默认只改本层。将当前房间同步至标准层和各独立楼层，保留其他房间、通道和楼梯。"
	all_floors.focus_mode = Control.FOCUS_NONE
	all_floors.pressed.connect(_replicate)
	add_child(all_floors)
	hide()
	_buttons()

func _buttons():
	for i in directions.size():
		directions[i].set_pressed_no_signal(i==facing+1)
	location.disabled = entry.selected==2
	deselect.disabled = selected.is_empty()
	all_floors.visible = level>=0
	all_floors.disabled = selected.is_empty() or not section or section.floors<=1

func _replicate():
	if selected.is_empty() or level<0: return
	var result := Slide.replicate(section,level,selected.index,original)
	if result.error!="":
		feedback.emit(result.error)
	else:
		proposed.emit(result.spec)
		if section.interior_design==result.spec:
			original = Slide.lines(Routes.effective(section.interior_design,level).walls.slice(selected.index,selected.index+4)).duplicate(true)
			feedback.emit("房间已应用到全部 %d 层，可一次撤销。" % section.floors)

func reset():
	original = []
	selected = {}
	facing = -1
	fraction = .5
	entry.select(0)
	location.select(1)
	cancel()

func cancel():
	if moving and not selected.is_empty(): _select(selected)
	pressed = false
	sliding = false
	wall_index = -1
	slide_preview = {}
	moving = false
	preview = {}
	_buttons()
	if view: view.queue_redraw()

func bind_target(f:PCGBuildingFootprint,plan:Dictionary,index:int,canvas:Control,project:Callable):
	if section==null or f.id!=section.id or index!=level:
		reset()
	section = f
	layout = plan
	level = index
	view = canvas
	projector = project
	_buttons()
	if not selected.is_empty():
		var room := _existing(selected.index)
		if room.is_empty() or (not resizing and room.corners!=selected.corners):
			reset()
		else:
			_select(room)

func _existing(index:int) -> Dictionary:
	var walls:Array = Routes.effective(section.interior_design,level).walls
	if index<0 or index+4>walls.size() or index+4>layout.walls.size(): return {}
	var corners := PackedVector2Array()
	var guides := []
	var doors := []
	for i in 4:
		var item = walls[index+i]
		var route := Routes.line(section,item.line if item is Dictionary else item,Routes.PARTITION)
		guides.append(route)
		for door in layout.walls[index+i].doors:
			doors.append({"edge":i,"center":(door.a+door.b)*.5,"kind":door.kind})
	# A door-bearing stroke in a saved template may run in reverse.
	for i in 4:
		var prev:Dictionary = guides[i-1]
		var current:Dictionary = guides[i]
		var a:Vector2 = current.a
		if minf(a.distance_to(prev.a),a.distance_to(prev.b))>.003:
			a = current.b
			if minf(a.distance_to(prev.a),a.distance_to(prev.b))>.003: return {}
		corners.append(a)
	for i in 4:
		var line:Dictionary = guides[i]
		var other:Vector2 = line.b if corners[i]==line.a else line.a
		if other.distance_to(corners[(i+1)%4])>.003: return {}
	var winding := 1 if PCGBuildingFootprint.signed_area(corners)>0 else -1
	for i in 4:
		var u := (corners[i]-corners[i-1]).normalized()
		var v := (corners[(i+1)%4]-corners[i]).normalized()
		if winding*u.cross(v)<.99999: return {}
	return {"index":index,"corners":corners,"winding":winding,"doors":doors,"fallback":0}

func _pick(p:Vector2) -> Dictionary:
	for i in range(layout.walls.size()-4,-1,-1):
		var room := _existing(i)
		if room.is_empty(): continue
		if Geometry2D.is_point_in_polygon(p,room.corners): return room
		for i2 in 4:
			if Geometry2D.get_closest_point_to_segment(p,room.corners[i2-1],room.corners[i2]).distance_to(p)<=tolerance:
				return room
	return {}

func _select(room:Dictionary):
	if room.doors.size()>1:
		reset()
		feedback.emit("此房间已有多个门，请使用隔墙工具分别编辑。")
		return
	if selected.is_empty() or selected.index!=room.index:
		original = Slide.lines(Routes.effective(section.interior_design,level).walls.slice(room.index,room.index+4)).duplicate(true)
	selected = room
	if room.doors.is_empty():
		entry.select(2)
	else:
		var door:Dictionary = room.doors[0]
		entry.select(TYPES.find(door.kind))
		facing = _side(room,door.edge)
		var span := _span(room,door.edge)
		fraction = clampf(span.axis.dot(door.center-span.a)/span.length,0.,1.)
		var dist:float = span.length*fraction
		var margin := _margin(span.length)
		location.select(1 if absf(fraction-.5)<.0005 else (0 if absf(dist-margin)<.002 else (2 if absf(span.length-dist-margin)<.002 else 3)))
	_buttons()
	view.queue_redraw()

func _side(room:Dictionary,i:int) -> int:
	var axis:Vector2 = room.corners[1]-room.corners[0]
	return posmod(roundi((axis*room.winding).angle()/(PI*.5))+i*room.winding,4)

func _span(room:Dictionary,i:int) -> Dictionary:
	var a:Vector2 = room.corners[i]
	var b:Vector2 = room.corners[(i+1)%4]
	var axis := (b-a).normalized()
	var path := Routes.wall_path(section,a,b)
	if not path.is_empty():
		a = path.a
		b = path.b
	# Measure left to right as seen from the room, even for reverse strokes.
	return {"a":a if room.winding>0 else b,"b":b if room.winding>0 else a,
		"length":a.distance_to(b),"axis":axis*room.winding}

func _edge(room:Dictionary) -> int:
	if facing>=0: return posmod(room.winding*(facing-_side(room,0)),4)
	var best:int = room.fallback
	var distance := INF
	for i in 4:
		var a:Vector2 = room.corners[i]
		var b:Vector2 = room.corners[(i+1)%4]
		var mid := (a+b)*.5
		for hall in layout.halls:
			var q := Geometry2D.get_closest_point_to_segment(mid,hall.a,hall.b)
			if (q-mid).dot((b-a).orthogonal())*room.winding<=0.: continue
			var gap := mid.distance_squared_to(q)
			if gap<distance:
				distance = gap
				best = i
	return best

func _margin(length:float) -> float:
	return minf(length*.5,Routes.DOOR_WIDTH*.5+.25)

func _opening(room:Dictionary) -> Dictionary:
	var i := _edge(room)
	var span := _span(room,i)
	var min_gap := Routes.DOOR_WIDTH*.5+Routes.JAMB+.002
	var margin := _margin(span.length)
	var dist:float = [margin,span.length*.5,span.length-margin,clampf(fraction*span.length,min_gap,maxf(min_gap,span.length-min_gap))][location.selected]
	var center:Vector2 = span.a+span.axis*dist
	var offset:float = (center-room.corners[i]).dot(span.axis)*float(room.winding)
	if room.index>=0:
		var wall:Dictionary = layout.walls[room.index+i]
		offset = (center-wall.origin).dot(wall.axis)
	return {"edge":i,"axis":span.axis,"center":center,"kind":TYPES[entry.selected],"at":roundi(offset*1000)}

func orient(side:int):
	facing = side
	_changed()

func rotate_key(event:InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_R \
			and not (event.ctrl_pressed or event.meta_pressed or event.alt_pressed):
		turn()
		return true
	return false

func turn():
	var room := preview if pressed else selected
	var side := facing
	if not room.is_empty(): side = _side(room,_edge(room))
	orient((maxi(0,side)+1)%4)

func _changed():
	_buttons()
	if view: view.queue_redraw()
	if not pressed and not selected.is_empty(): _submit(selected)

func _submit(room:Dictionary):
	var spec := section.interior_design.duplicate(true)
	var walls:Array = Routes.effective(spec,level).walls.duplicate(true)
	var creating:bool = room.index<0
	var index:int = walls.size() if creating else room.index
	var door := _opening(room)
	for i in 4:
		var coords:Array
		if creating:
			coords = Routes.encode(section,room.corners[i],room.corners[(i+1)%4])
		else:
			var item = walls[index+i]
			coords = item.line if item is Dictionary else item
		var value:Variant = coords
		if door.kind!="solid" and door.edge==i:
			value = {"line":coords,"doors":[{"at":door.at,"kind":door.kind}]}
		if creating: walls.append(value)
		else: walls[index+i] = value
	if level<0:
		spec.walls = walls
	else:
		if not spec.has("levels"): spec.levels = {}
		if not spec.levels.has(str(level)): spec.levels[str(level)] = {}
		spec.levels[str(level)].walls = walls
	proposed.emit(spec)
	# Signal handlers synchronously accept or roll back the complete edit.
	var current := _existing(index)
	if not current.is_empty():
		_select(current)
	elif creating:
		selected = {}
		_buttons()
	view.queue_redraw()

func _box() -> Dictionary:
	var frame := Routes.frame(section)
	var a := (frame.affine_inverse()*start).snapped(Vector2.ONE*.1)
	var b := (frame.affine_inverse()*end).snapped(Vector2.ONE*.1)
	var r := Rect2(a,b-a).abs()
	if minf(r.size.x,r.size.y)<.01: return {}
	var corners := frame*PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])
	return {"index":-1,"winding":1,"corners":corners,"fallback":0 if a.y<b.y else 2,"size":r.size}

func _move_handle():
	var best := INF
	for i in 4:
		var span := _span(selected,i)
		var q := Geometry2D.get_closest_point_to_segment(end,span.a,span.b)
		if end.distance_squared_to(q)<best:
			best = end.distance_squared_to(q)
			facing = _side(selected,i)
			fraction = span.axis.dot(q-span.a)/span.length
	location.select(3)
	_buttons()

func pick_wall(p:Vector2,zoom:float) -> int:
	var best := clampf(6./zoom,.07,.35)
	var found := -1
	for i in layout.walls.size():
		var wall:Dictionary = layout.walls[i]
		var gap := Geometry2D.get_closest_point_to_segment(p,wall.a,wall.b).distance_to(p)
		if gap<=best:
			found = i
			best = gap
	return found

func drag_wall(event:InputEvent,p:Vector2,zoom:float) -> bool:
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
		wall_index = pick_wall(p,zoom)
		start = p
		pressed = wall_index>=0
		sliding = pressed
		slide_preview = {}
		if not pressed: feedback.emit("点选隔墙，再沿垂直方向拖动墙面。")
	elif sliding and (event is InputEventMouseMotion or (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT)):
		slide_preview = Slide.interior(section,level,wall_index,p-start,layout.walls)
		if event is InputEventMouseButton:
			sliding = false
			pressed = false
			if slide_preview.error!="":
				feedback.emit(slide_preview.error)
			elif slide_preview.spec!=section.interior_design:
				resizing = true
				proposed.emit(slide_preview.spec)
				resizing = false
			slide_preview = {}
	else:
		return false
	view.queue_redraw()
	return true

func paint_slide():
	if wall_index<0 or wall_index>=layout.walls.size(): return
	var walls:Array = slide_preview.get("walls",layout.walls)
	var color := Color("ffd870" if slide_preview.get("error","")=="" else "ff6868")
	for i in walls.size():
		var wall:Dictionary = walls[i]
		if i!=wall_index and wall==layout.walls[i]: continue
		view.draw_line(projector.call(wall.a),projector.call(wall.b),color,4 if i==wall_index else 2,true)
		for door in wall.doors:
			view.draw_line(projector.call(door.a),projector.call(door.b),Color("5affcb"),4,true)

func handle(event:InputEvent,p:Vector2,zoom:float) -> bool:
	if sliding: return drag_wall(event,p,zoom)
	if event is InputEventMouseMotion:
		if not pressed: return false
		end = p
		if moving: _move_handle()
		else: preview = _box()
		view.queue_redraw()
		return true
	if not event is InputEventMouseButton or event.button_index!=MOUSE_BUTTON_LEFT: return false
	if event.pressed:
		tolerance = clampf(10./zoom,.1,.55)
		start = p
		end = p
		pressed = true
		moving = not selected.is_empty() and not selected.doors.is_empty() and selected.doors[0].center.distance_to(p)<tolerance
		if not moving and not selected.is_empty():
			var i := pick_wall(p,zoom)
			if i>=selected.index and i<selected.index+4:
				return drag_wall(event,p,zoom)
		preview = selected if moving else {}
	elif pressed:
		end = p
		if moving:
			if start.distance_to(p)*zoom>2:
				_move_handle()
				_submit(selected)
		elif start.distance_to(p)*zoom<5:
			picked.emit()
			var room := _pick(p)
			if room.is_empty(): reset()
			else: _select(room)
		else:
			var room := _box()
			if room.is_empty() or minf(room.size.x,room.size.y)<1.5:
				feedback.emit("房间两边至少 1.5 m")
			else: _submit(room)
		cancel()
	view.queue_redraw()
	return true

func paint():
	if sliding:
		paint_slide()
		return
	var room := preview if pressed else selected
	if room.is_empty(): return
	var points := PackedVector2Array()
	for point in room.corners: points.append(projector.call(point))
	view.draw_colored_polygon(points,Color("82cfff20"))
	points.append(points[0])
	view.draw_polyline(points,Color("8acbff"),2.,true)
	var door := _opening(room)
	if door.kind!="solid":
		var center:Vector2 = projector.call(door.center)
		var along:Vector2 = projector.call(door.center+door.axis*.5)-center
		var out := along.normalized().orthogonal()
		var tint := Color("ffbb68" if door.kind=="leaf" else "6debd5")
		view.draw_line(center-along,center+along,tint,4.,true)
		view.draw_circle(center,7,Color("102333"))
		view.draw_circle(center,4,tint)
		var tip := center+out*20.
		view.draw_line(center+out*7.,tip,tint,2.,true)
		for sign_x in [-1,1]:
			view.draw_line(tip,tip-out.rotated(sign_x*.65)*7.,tint,2.,true)
	if room.has("size"):
		var pos:Vector2 = projector.call(end)
		view.draw_string(ThemeDB.fallback_font,pos+Vector2(5,-6),"%.1f × %.1f m" % [room.size.x,room.size.y],HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color.WHITE)
