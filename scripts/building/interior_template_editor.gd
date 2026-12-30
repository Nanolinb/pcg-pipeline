extends ConfirmationDialog

signal submitted(section_id: StringName,spec: Dictionary)
const Templates = preload("res://scripts/building/interior_templates.gd")
const Trace = preload("res://scripts/building/interior_template_trace.gd")
const Routes = preload("res://scripts/building/interior_routes.gd")
const RoomCheck = preload("res://scripts/building/interior_room_check.gd")
const Editor = preload("res://scripts/building/interior_editor.gd")

var library := OptionButton.new()
var draft_name := LineEdit.new()
var scope := OptionButton.new()
var rotation := OptionButton.new()
var tiling := CheckButton.new()
var canvas := Control.new()
var status := Label.new()
var count := Label.new()
var room_status := Label.new()
var repair_button := Button.new()
var audit_label := Label.new()
var omit_blind := CheckBox.new()
var keep_issues := CheckBox.new()
var dimensions := Label.new()
var picker := FileDialog.new()
var editor := Editor.new()
var width_m := SpinBox.new()
var depth_m := SpinBox.new()
var source: PCGBuildingFootprint
var data := {}
var result := {}
var items := []
var pin: Variant = null
var screen := Transform2D.IDENTITY
var current := -1
var library_path := Templates.LIBRARY

func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",7)
	parent.add_child(row)
	return row

func _label(parent: Control,value: String) -> Label:
	var label := Label.new()
	label.text = value
	parent.add_child(label)
	return label

func _button(row: Control,label: String,action: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.pressed.connect(action)
	row.add_child(button)
	return button

func _ready():
	title = "室内布局模板"
	ok_button_text = "应用到建筑"
	cancel_button_text = "关闭"
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation",9)
	add_child(layout)
	var row := _row(layout)
	_label(row,"模板库")
	library.custom_minimum_size.x = 190
	library.fit_to_longest_item = false
	row.add_child(library)
	library.item_selected.connect(_choose)
	draft_name.max_length = 48
	draft_name.placeholder_text = "给模板命名"
	draft_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(draft_name)
	_button(row,"编辑原型",_edit)
	_button(row,"存入模板库",_save)
	_button(row,"导出 JSON",_browse.bind(true))
	row = _row(layout)
	_label(row,"新建宽 / 深")
	for field in [width_m,depth_m]:
		field.min_value = 1.5
		field.max_value = 100.
		field.step = .01
		field.suffix = "m"
		row.add_child(field)
	width_m.value = 12
	depth_m.value = 9
	_button(row,"新建空白",_blank)
	_button(row,"提取当前层",_capture)
	_button(row,"导入平面图 / JSON",_browse.bind(false))
	_label(layout,"线稿按整图宽度换算进深   ·   黑色正交墙线   /   缺口 0.8–1.25 m 为门洞   /   青色通道   /   橙色楼梯").modulate = Color("b6cbd5")
	layout.add_child(HSeparator.new())
	row = _row(layout)
	row.add_child(scope)
	scope.item_selected.connect(_refresh)
	for value in ["自动朝向","0°","90°","180°","270°"]:
		rotation.add_item(value)
	row.add_child(rotation)
	rotation.item_selected.connect(_refresh)
	tiling.text = "复制外围并裁切"
	tiling.button_pressed = true
	tiling.toggled.connect(_refresh)
	row.add_child(tiling)
	_button(row,"自动定位",_reset)
	row.add_child(dimensions)
	dimensions.modulate = Color("92c8ff")
	canvas.custom_minimum_size = Vector2(790,255)
	canvas.clip_contents = true
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.mouse_default_cursor_shape = Control.CURSOR_CROSS
	canvas.draw.connect(_draw)
	canvas.gui_input.connect(_place)
	layout.add_child(canvas)
	count.add_theme_color_override("font_color",Color("85e2d2"))
	layout.add_child(count)
	var room_row := _row(layout)
	room_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room_status.clip_text = true
	room_row.add_child(room_status)
	repair_button.text = "自动补齐朝向通道的门洞"
	repair_button.tooltip_text = "只修改现有隔墙；每次补门后重新求解，失败自动回滚。"
	repair_button.pressed.connect(_repair_rooms)
	room_row.add_child(repair_button)
	row = _row(layout)
	omit_blind.text = "消除无门残间"
	omit_blind.tooltip_text = "只尝试省去外围副本中的实墙。保留完整核心、已有门洞和梯位。关闭可对比原始裁切。"
	omit_blind.button_pressed = true
	row.add_child(omit_blind)
	omit_blind.toggled.connect(_refresh)
	audit_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	audit_label.clip_text = true
	row.add_child(audit_label)
	keep_issues.text = "保留问题房间"
	row.add_child(keep_issues)
	keep_issues.toggled.connect(func(allow):
		get_ok_button().disabled = not allow or not source)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(775,44)
	layout.add_child(status)
	editor.template_mode = true
	add_child(editor)
	editor.submitted.connect(_edited)
	add_child(picker)
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.file_selected.connect(_file)
	confirmed.connect(_submit)

func open(f: PCGBuildingFootprint,level: int):
	source = f.duplicate(true) if f else null
	if source: source.attic_ports = f.attic_ports
	current = level
	title = "室内布局模板    /    "+(str(f.id) if f else "独立编辑")
	scope.clear()
	scope.add_item("标准层 · 保留单层覆盖")
	scope.add_item("全楼 · 清除单层覆盖")
	if source:
		for i in source.floors:
			scope.add_item("只替换 %dF" % (i+1))
		if current>=0:
			scope.select(current+2)
	_reload()
	var index := 0
	if source:
		for i in items.size():
			if items[i].layout.use==source.interior_design.use:
				index = i
				break
	_choose(index)
	popup_centered(Vector2i(925,mini(710,get_parent().get_window().size.y-50)))

func _reload():
	items = Templates.presets()
	library.clear()
	if DirAccess.dir_exists_absolute(library_path):
		for file in DirAccess.get_files_at(library_path):
			if file.ends_with(".json"):
				var item := Templates.read(library_path.path_join(file))
				if item.error=="":
					items.append(item.data)
	for item in items:
		library.add_item(item.name)

func _choose(index: int):
	library.select(index)
	_draft(items[index].duplicate(true),true)

func _draft(next: Dictionary,listed := false):
	data = next
	if not listed:
		library.select(-1)
		library.text = "自定义草稿"
	draft_name.text = data.name
	rotation.select(0)
	_reset()

func _reset():
	pin = null
	_refresh()

func _blank():
	var use: String = source.interior_design.use if source else "housing"
	_draft(Templates.make("自定义房间",roundi(width_m.value*1000),roundi(depth_m.value*1000),{"use":use,"walls":[],"stairs":[],"halls":[]}))
	_edit()

func _capture():
	if not source:
		_message("请先在平面图选中建筑",true)
		return
	var item := Templates.capture(source,current)
	if item.error!="":
		_message(item.error,true)
		return
	_draft(item.data)

func _edit():
	var prototype := Templates.module(data)
	editor.edit(prototype)
	editor.title = "编辑模板原型    /    "+draft_name.text+"    ·    不影响已应用的地图"
	editor.ok_button_text = "更新草稿"
	editor._mode("room")

func _edited(_id: StringName,spec: Dictionary):
	data.layout = spec.duplicate(true)
	data.name = draft_name.text
	_draft(data)

func _save():
	data.name = draft_name.text.strip_edges()
	var error := Templates.validate(data)
	if error=="" and DirAccess.make_dir_recursive_absolute(library_path)!=OK:
		error = "无法创建本地模板库"
	if error=="":
		var path := library_path.path_join(data.name+".json")
		if FileAccess.file_exists(path):
			error = "同名模板已存在，请换名另存"
		else:
			error = Templates.save(data,path)
	if error!="":
		_message(error,true)
		return
	_reload()
	library.select(items.find(data))
	_message("已存入本地模板库，其他地图可直接选用")

func _browse(exporting: bool):
	picker.file_mode = FileDialog.FILE_MODE_SAVE_FILE if exporting else FileDialog.FILE_MODE_OPEN_FILE
	picker.filters = PackedStringArray(["*.json ; 室内模板"]) if exporting else PackedStringArray(["*.json, *.png, *.jpg, *.jpeg ; 模板或平面图"])
	picker.title = "导出模板" if exporting else "导入模板或线稿   /   整图宽 %.2f m" % width_m.value
	picker.current_file = draft_name.text.validate_filename()+".json" if exporting else ""
	picker.popup_centered_clamped(Vector2i(775,520))

func _file(path: String):
	if picker.file_mode==FileDialog.FILE_MODE_SAVE_FILE:
		data.name = draft_name.text.strip_edges()
		var error := Templates.save(data,path if path.to_lower().ends_with(".json") else path+".json")
		_message("已导出，可在其他地图导入" if error=="" else error,error!="")
		return
	var item: Dictionary
	if path.get_extension().to_lower()=="json":
		item = Templates.read(path)
	else:
		var image := Image.load_from_file(path)
		item = Trace.trace(image,width_m.value,source.interior_design.use if source else "housing")
	if item.error!="":
		_message(item.error,true)
		return
	_draft(item.data)
	if path.get_extension().to_lower()!="json":
		depth_m.value = item.data.depth_mm*.001
		_message("已生成草稿，请在「编辑原型」核对墙线、门洞和梯向。"+status.text,result.error!="")

func _message(value: String,bad := false):
	status.text = value
	status.add_theme_color_override("font_color",Color("ffbd8f" if bad else "b8cddd"))

func _refresh(_value: Variant = null):
	var level := scope.selected-2 if scope.selected>=2 else -1
	var target := source
	if not target:
		target = Templates.module(data)
	elif scope.selected==1:
		target = source.duplicate(true)
		target.attic_ports = source.attic_ports
		target.interior_design.erase("levels")
	omit_blind.disabled = not tiling.button_pressed
	keep_issues.set_pressed_no_signal(false)
	keep_issues.hide()
	audit_label.text = ""
	audit_label.tooltip_text = ""
	result = Templates.fit(data,target,level,tiling.button_pressed,rotation.selected-1,pin,omit_blind.button_pressed)
	var empty: bool = data.layout.get("walls",[]).is_empty() and data.layout.halls.is_empty() and data.layout.stairs.is_empty()
	get_ok_button().disabled = result.error!="" or not source or empty
	repair_button.disabled = true
	room_status.text = "完成有效布局后检查房间门洞"
	room_status.tooltip_text = ""
	canvas.queue_redraw()
	var use: String = target.interior_design.use if level>=0 else data.layout.use
	dimensions.text = "%s · %.2f × %.2f m" % [Routes.USES[use],data.width_mm*.001,data.depth_mm*.001]
	count.text = "蓝框内为完整核心 · 点击平面指定中心"
	if empty:
		_message("空白模板，请先用「编辑原型」绘制房间、通道或楼梯。")
		return
	if result.error!="":
		_message(result.error,true)
		return
	_show_audit()
	var audit:Dictionary = result.access
	var stats:Dictionary = result.stats
	var note := "点击放置蓝框核心，右键复位。"
	if not source:
		note = "独立编辑模式，可存入模板库或导出分享。"
	elif level>=0:
		note += "仅替换 %dF 的墙、通道与梯线，沿用建筑用途。" % (level+1)
	elif scope.selected==1:
		note += "将替换用途和全部楼层，清除逐层修改。"
	else:
		note += "将替换用途和标准层，保留逐层修改。"
	if audit.issues:
		note = "检查红色房间，修改门位或通道后再应用。" + note
	elif audit.unmarked:
		note = "未标通道，无法判断朝向。" + note
	if stats.removed:
		note += "已省去 %d 段外围实墙。" % stats.removed
	if stats.kept:
		note += "已保留原梯线。"
	if stats.skipped:
		note += "为避让梯位或其他布局，跳过 %d 份外围。" % stats.skipped
	if stats.limit:
		note += "已达每层上限，外围未铺满。"
	_message(note+result.warning,audit.issues>0 or stats.limit or result.warning!="" or scope.selected==1)
	_refresh_rooms()

func _show_audit():
	keep_issues.set_pressed_no_signal(false)
	get_ok_button().disabled = not source
	var doors := 0
	for wall in result.plan.walls:
		doors += wall.doors.size()
	var stats: Dictionary = result.stats
	count.text = "隔墙 %d 段   /   门洞 %d 处   /   通道 %d 段   ·   外围 %d 份   ·   裁切 %d 段   ·   舍弃门洞 %d 处" % [
		result.plan.walls.size(),doors,result.plan.halls.size(),stats.copies,stats.cut,stats.omitted]
	var audit:Dictionary = result.access
	var floor_name := "%dF" % (audit.level+1) if audit.level>=0 else "标准层"
	audit_label.text = "%s  ·  正对通道 %d/%d   无门 %d   未朝通道 %d   受阻 %d" % [floor_name,audit.ok,audit.rooms.size(),audit.missing,audit.away,audit.blocked]
	if audit.unmarked:
		audit_label.text += "   无通道标注 %d" % audit.unmarked
	audit_label.tooltip_text = "封闭空间至少一处门洞正对通道且门前无遮挡。多层显示问题最多的一层。"
	if audit.affected.size():
		audit_label.tooltip_text += "\n需检查楼层  " + "、".join(audit.affected)
	audit_label.modulate = Color("ffb18f" if audit.issues or audit.unmarked else "84ecd0")
	keep_issues.visible = audit.issues>0 and source!=null
	if audit.issues: get_ok_button().disabled = true

func _refresh_rooms():
	if result.is_empty() or result.get("error","")!="" or not result.has("room_check"):
		return
	var check: Dictionary = result.room_check
	room_status.text = "房间 %d · 无门洞 %d · 门不朝通道 %d" % [check.rooms_total,check.missing_doors.size(),check.off_hall_doors.size()]
	if not check.messages.is_empty():
		room_status.text += " · "+check.messages[0]
	room_status.tooltip_text = room_status.text
	room_status.add_theme_color_override("font_color",Color("85e2d2") if check.ok else Color("ffbd8f"))
	repair_button.disabled = not source or check.repair_points.is_empty()
	repair_button.tooltip_text = "没有可安全补门的墙面，请手动调整布局。" if check.repair_points.is_empty() and not check.ok else "只修改现有隔墙；每次补门后重新求解，失败自动回滚。"

func _repair_rooms():
	if not source or result.is_empty() or result.get("error","")!="":
		return
	var level := scope.selected-2 if scope.selected>=2 else -1
	var preview := source.duplicate(true) as PCGBuildingFootprint
	if scope.selected==1:
		preview.interior_design.erase("levels")
	preview.interior_design = result.spec.duplicate(true)
	preview.attic_ports = source.attic_ports
	var repaired := RoomCheck.repair(preview,level)
	if repaired.get("repaired",0)<=0:
		_message("未找到可合法补门的位置，已保留当前预览；请手动调整墙线或通道。",true)
		return
	preview.interior_design = repaired.spec.duplicate(true)
	preview.attic_ports = source.attic_ports
	var solved := Routes.solve(preview)
	if solved.error!="" or solved.warning!="":
		_message("补门影响楼梯或布局，保留原预览。",true)
		return
	result.spec = repaired.spec
	result.access = Templates.Access.report(preview,solved,level)
	result.display = solved if result.access.level<0 else solved.levels[result.access.level]
	result.plan = solved if level<0 else solved.levels[level]
	result.room_check = repaired.room_check if level<0 else RoomCheck.inspect_plan(preview,solved.levels[level])
	result.warning = solved.warning
	_show_audit()
	canvas.queue_redraw()
	_refresh_rooms()
	_message("已补 %d 处门洞；仍需人工复核 %d 处无门、%d 处朝向问题。" % [repaired.repaired,result.room_check.missing_doors.size(),result.room_check.off_hall_doors.size()],not result.room_check.ok)

func _submit():
	if source and not get_ok_button().disabled:
		submitted.emit(source.id,result.spec.duplicate(true))

func _place(event: InputEvent):
	if event is InputEventMouseButton and event.pressed and source:
		if event.button_index==MOUSE_BUTTON_RIGHT:
			_reset()
		elif event.button_index==MOUSE_BUTTON_LEFT:
			pin = (screen*Routes.frame(source)).affine_inverse()*event.position
			_refresh()

func _project(point: Vector2) -> Vector2:
	return screen*point

func _draw():
	if data.is_empty():
		return
	var f := source if source else Templates.module(data)
	var poly := f.normalized_polygon()
	var bounds := FootprintGeometryOps.polygon_bounds(poly)
	var zoom := minf((canvas.size.x-54)/bounds.size.x,(canvas.size.y-52)/bounds.size.y)
	screen = Transform2D(0.,Vector2.ONE*zoom,0.,canvas.size*.5-bounds.get_center()*zoom)
	canvas.draw_rect(Rect2(Vector2.ZERO,canvas.size),Color("101a24"))
	var shape := screen*poly
	canvas.draw_colored_polygon(shape,Color("263846"))
	shape.append(shape[0])
	canvas.draw_polyline(shape,Color("aac1d2"),3,true)
	if result.error=="":
		var box: PackedVector2Array = screen*result.core
		canvas.draw_colored_polygon(box,Color("529bff20"))
		box.append(box[0])
		canvas.draw_polyline(box,Color("76b4ff"),2,true)
		var audit:Dictionary = result.access
		for room in audit.rooms:
			if room.state=="ok": continue
			for cell in room.cells:
				canvas.draw_colored_polygon(screen*cell,Color("f8ad5530" if room.state=="unmarked" else "ff535960"))
		Editor.paint_routes(canvas,result.display,_project,f.floor_height)
		for room in audit.rooms:
			for door in room.doors:
				var center:Vector2 = screen*door.center
				var tint := Color("89f4bc" if door.state=="ok" else "ffbb72")
				if door.state=="ok":
					canvas.draw_line(center,screen*door.end,tint,1.6,true)
				canvas.draw_circle(center,3,tint)
			if room.state!="ok":
				var at:Vector2 = screen*room.point
				var text:String = {"missing":"无门","away":"偏离","blocked":"受阻","unmarked":"待定"}[room.state]
				canvas.draw_rect(Rect2(at-Vector2(16,10),Vector2(32,20)),Color("532635"))
				canvas.draw_string(ThemeDB.fallback_font,at+Vector2(-13,5),text,HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color("ffe1c4"))
	elif pin!=null:
		canvas.draw_circle(screen*(Routes.frame(f)*pin),5,Color("ff996b"))
	canvas.draw_string(ThemeDB.fallback_font,Vector2(14,21),"蓝框  完整核心    /    橙色  上行梯、门扇    /    青色  通道、门洞",HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color("bdd6e5"))
