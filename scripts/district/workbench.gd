extends Control

const Design = preload("res://scripts/district/level_design.gd")
const Build = preload("res://scripts/district/district_build.gd")
const Stage = preload("res://scripts/district/viewport.gd")
const FG = "e8eff4"
const MUTED = "a1b0bf"
const TEAL = "74e1cc"
const GOLD = "ffbc81"
const CARD = "202b37"
const BAR = "151e28"
var d := Design.new()
var build := Build.new()
var stage := Stage.new()
var selected := "A2"
var tab := 0
var sidebar := VBoxContainer.new()
var feedback := Label.new()
var stats := Label.new()
var scroll := ScrollContainer.new()
var toolbar := HBoxContainer.new()
var tabs := HBoxContainer.new()
var saved := ""
var controls := {}
var seed_input: SpinBox
var confirm := ConfirmationDialog.new()
var routes := preload("res://scripts/building/interior_editor.gd").new()
var offer := {}
var staged := false
var project_path := Design.PATH
var proposal_path := Design.OFFER
var batch_path := Design.BATCH
var task_dialog := ConfirmationDialog.new()

func _box(color: String, pad := 8, radius := 6) -> StyleBoxFlat:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(color)
	bg.set_corner_radius_all(radius)
	bg.content_margin_left = pad
	bg.content_margin_right = pad
	bg.content_margin_top = pad
	bg.content_margin_bottom = pad
	return bg

func _add(p: Node, c: Control, flex := false) -> Control:
	if flex:
		c.size_flags_horizontal = SIZE_EXPAND_FILL
	p.add_child(c)
	return c

func _row(p: Node, gap := 8) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation",gap)
	_add(p,r,true)
	return r

func _panel(p: Node, color: String, pad: int, radius := 0) -> PanelContainer:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel",_box(color,pad,radius))
	_add(p,box)
	return box

func _text(p: Node, value: String, px := 14, color := FG, flex := false) -> Label:
	var l := Label.new()
	l.text = value
	l.add_theme_font_size_override("font_size",px)
	l.add_theme_color_override("font_color",Color(color))
	_add(p,l,flex)
	return l

func _hint(p: Node, value: String):
	var l := _text(p,value,13,MUTED,true)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _btn(p: Node, title: String, action: Callable, active := false, flex := false) -> Button:
	var b := Button.new()
	b.text = title
	b.custom_minimum_size.y = 34
	b.focus_mode = FOCUS_NONE
	b.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size",14)
	b.add_theme_stylebox_override("normal",_box(TEAL if active else "2c3947",7))
	b.add_theme_stylebox_override("hover",_box("97f8df" if active else "3e5265",7))
	b.add_theme_stylebox_override("pressed",_box("588079",7))
	b.add_theme_stylebox_override("disabled",_box("23303b",7))
	for k in ["font_color","font_hover_color","font_pressed_color"]:
		b.add_theme_color_override(k,Color("112a2c" if active else FG))
	b.pressed.connect(action)
	_add(p,b,flex)
	controls[title] = b
	return b

func _clear(p: Node):
	for child in p.get_children():
		p.remove_child(child)
		child.queue_free()

func _ready():
	get_window().min_size = Vector2i(1000,660)
	get_window().title = "街区工坊    /    PCG Pipeline"
	var layout := VBoxContainer.new()
	add_child(layout)
	layout.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	layout.add_theme_constant_override("separation",0)
	_add(_panel(layout,BAR,13),toolbar,true)
	var center := _row(layout,0)
	center.size_flags_vertical = SIZE_EXPAND_FILL
	_add(center,stage,true)
	stage.picked.connect(choose)
	var pane := _panel(center,"19232e",16)
	pane.custom_minimum_size.x = 350
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",14)
	_add(pane,column,true)
	tabs.add_theme_constant_override("separation",4)
	_add(column,tabs,true)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_add(column,scroll,true)
	_add(scroll,sidebar,true)
	sidebar.add_theme_constant_override("separation",11)
	var foot := _row(_panel(layout,BAR,10),14)
	_add(foot,feedback,true)
	feedback.add_theme_font_size_override("font_size",14)
	feedback.clip_text = true
	_add(foot,stats)
	stats.add_theme_color_override("font_color",Color(TEAL))
	stats.add_theme_font_size_override("font_size",14)
	var dock := _panel(stage,"121d28ed",6,10)
	dock.set_anchors_preset(PRESET_CENTER_BOTTOM)
	dock.grow_horizontal = GROW_DIRECTION_BOTH
	dock.grow_vertical = GROW_DIRECTION_BEGIN
	dock.offset_bottom = -22
	dock.offset_top = -22
	var buttons := _row(dock,5)
	for item in [["全景  F","all"],["俯视  T","top"],["聚焦  G","focus"]]:
		_btn(buttons,item[0],stage.frame.bind(item[1]))
	_btn(buttons,"白盒 / 风格",toggle_white)
	_btn(buttons,"墙面 UV",toggle_uv)
	_btn(buttons,"室内剖视",toggle_cutaway)
	var hint := _panel(stage,"141f2bdf",9,6)
	hint.position = Vector2(16,16)
	_text(hint,"单击选楼    双击聚焦    右键环绕    中键平移    滚轮缩放",13)
	add_child(confirm)
	confirm.title = "审阅 AI 提案"
	confirm.ok_button_text = "应用整批修改"
	confirm.cancel_button_text = "取消"
	confirm.confirmed.connect(_apply_offer)
	add_child(task_dialog)
	task_dialog.title = "创建美术任务"
	task_dialog.ok_button_text = "写入任务库"
	task_dialog.cancel_button_text = "取消"
	task_dialog.confirmed.connect(_create_tasks)
	_setup_trace()
	add_child(routes)
	routes.submitted.connect(func(id,spec): act({"op":"interior","id":String(id),"spec":spec}))
	d.prepare = _prepare
	_refresh("选中建筑后可直接调整层数与开间。锁定可保留手工修改。")

func _note(message: String, error := false):
	feedback.text = message
	feedback.tooltip_text = message
	feedback.add_theme_color_override("font_color",Color(GOLD if error else MUTED))

func _prepare() -> String:
	var err := build.sync(d,stage.buildings)
	staged = err.is_empty()
	return err

func _refresh(message: String):
	var err := "" if staged else build.sync(d,stage.buildings)
	staged = false
	if err!="":
		_note(err,true)
		return
	if d.state.road.kind=="plan" and Design.LOTS.find(selected)>=d.state.road.islands.size():
		selected = "A1"
	stage.sync(d,build,selected)
	stats.text = "%d 栋    /    %d 实例    /    %d 种待制作" % [build.entries.size(),build.batch.instances,build.batch.drafts.size()]
	var warnings := PackedStringArray()
	for id in build.entries:
		var interior: Node = build.entries[id].root.get_node("InteriorStructure")
		warnings.append_array(interior.get_meta("route_warnings",PackedStringArray()))
	_note(message if warnings.is_empty() else " / ".join(warnings),not warnings.is_empty())
	_ui()

func _ui():
	_clear(toolbar)
	_clear(tabs)
	_clear(sidebar)
	_text(toolbar,"  ◈   街区工坊  ",20,TEAL)
	_text(toolbar,"PCG   /   01    " + ("已保存" if saved==d.digest(d.state) else "草稿"),13,MUTED,true)
	_btn(toolbar,"撤销",history.bind(false)).disabled = not d.history.undo_redo.has_undo()
	_btn(toolbar,"重做",history.bind(true)).disabled = not d.history.undo_redo.has_redo()
	_btn(toolbar,"读取",reopen)
	_btn(toolbar,"保存街区",save,true)
	_btn(toolbar,"审阅 AI 提案",review)
	_btn(toolbar,"建筑精修 ↗",detail)
	for i in 4:
		_btn(tabs,["街区编辑","道路图纸","样本边界","资产预测"][i],switch_tab.bind(i),tab==i,true)
	match tab:
		0: _editor()
		1: _roads()
		2: _limits()
		3: _assets()

func _spin(p: Node, lo: int, hi: int, value: int) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.value = value
	s.rounded = true
	s.custom_minimum_size = Vector2(72,34)
	s.get_line_edit().add_theme_stylebox_override("normal",_box("101923",7))
	s.get_line_edit().add_theme_font_size_override("font_size",15)
	_add(p,s,true)
	return s

func _editor():
	_text(sidebar,"街区生长",18)
	var row := _row(sidebar,5)
	for key in d.styles:
		_btn(row,d.styles[key].title,act.bind({"op":"style","style":key}),key==d.state.style,true)
	row = _row(sidebar)
	_text(row,"种子",14,MUTED)
	seed_input = _spin(row,0,999999,d.state.seed)
	_btn(row,"生长",grow.bind(false))
	_btn(row,"换一组",grow.bind(true),true)
	_hint(sidebar,"生长会重排未锁地块。换风格保留平面与开口。")
	_add(sidebar,HSeparator.new())
	row = _row(sidebar)
	_text(row,"地块选择",17,FG,true)
	var plan_mode: bool = d.state.road.kind=="plan"
	_text(row,"图纸定标" if plan_mode else "%s · 宽 %d m" % [Design.Site.NAMES[d.state.road.kind],d.state.road.width],13,MUTED)
	for index in 2:
		row = _row(sidebar,5)
		for col in 4:
			var key: String = Design.LOTS[index*4+col]
			var lot: Dictionary = d.state.lots[key]
			var title := key+(" 锁" if lot.locked else (" 空" if not lot.active else ""))
			var chip := _btn(row,title,choose.bind(key),key==selected,true)
			chip.disabled = plan_mode and index*4+col>=d.state.road.islands.size()
			chip.tooltip_text = "%s · %d 层 · %s" % [d.samples[lot.sample].title,lot.floors,d.styles[lot.style].title]
		if index==0 and d.state.road.kind in ["line","arc"]:
			var road := _text(sidebar,"起点    ────────    主街    ────────    目标",12,GOLD)
			road.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var b: Dictionary = d.state.lots[selected]
	var limits: Dictionary = d.state.limits[b.sample]
	row = _row(sidebar)
	_text(row,selected+"  /  "+d.samples[b.sample].title,18,TEAL,true)
	_btn(row,"解锁" if b.locked else "锁定",act.bind({"op":"lock","id":selected,"locked":not b.locked}),b.locked)
	row = _row(sidebar,5)
	for key in d.samples:
		_btn(row,d.samples[key].title,act.bind({"op":"sample","sample":key,"id":selected}),key==b.sample,true).disabled = b.locked or key==b.sample
	for pair in [["floors","楼层"," 层"],["bays","开间"," 格"],["setback","临街退距"," m"],["offset","横向平移"," m"]]:
		var field: String = pair[0]
		if plan_mode and field!="floors":
			continue
		var r: Array = limits.get(field,[0,3] if field=="setback" else [-1,1])
		row = _row(sidebar)
		_text(row,pair[1],14,FG,true)
		_text(row,"%s – %s" % r,13,MUTED)
		for delta in [-1,1]:
			var v: int = b[field]+delta
			var button := _btn(row," − " if delta<0 else " ＋ ",act.bind({"op":"edit","id":selected,"field":field,"value":v}))
			button.name = field+("_down" if delta<0 else "_up")
			button.disabled = b.locked or v<r[0] or v>r[1]
			if delta<0:
				var label := _text(row,str(b[field])+pair[2],15)
				label.custom_minimum_size.x = 46
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row = _row(sidebar)
	_btn(row,"局部再生",act.bind({"op":"reroll","id":selected}),false,true).disabled = b.locked or not b.active
	_btn(row,"留空地块" if b.active else "恢复建筑",act.bind({"op":"edit","id":selected,"field":"active","value":not b.active}),false,true).disabled = b.locked
	_btn(sidebar,"室内划线   /   "+Design.Routes.USES[b.interior.use]+" · 楼梯与通道",_routes,false,true).disabled = b.locked or not b.active
	var shape := d.polygon(d.state,selected)
	_hint(sidebar,"%s  ·  %.2f × %.2f m  ·  层高 3.2 m" % [d.styles[b.style].title,shape[0].distance_to(shape[1]),shape[1].distance_to(shape[2])])

func _limits():
	_text(sidebar,"样本的生长范围",18)
	_hint(sidebar,"每格开间 1.75 m。灰字为硬边界，策划可以收窄它。超出新范围的建筑会就近调整，锁定冲突时拒绝修改。")
	for key in d.samples:
		var card := VBoxContainer.new()
		_add(_panel(sidebar,CARD,10,8),card,true)
		card.add_theme_constant_override("separation",9)
		_text(card,d.samples[key].title,16,TEAL)
		for field in ["floors","bays"]:
			var hard: Array = d.samples[key][field]
			var r: Array = d.state.limits[key][field]
			var row := _row(card,5)
			_text(row,("楼层" if field=="floors" else "开间")+" %d–%d" % hard,13,MUTED,true)
			var low := _spin(row,hard[0],hard[1],r[0])
			var high := _spin(row,hard[0],hard[1],r[1])
			_btn(row,"应用",set_range.bind(key,field,low,high))
	_hint(sidebar,"每行独立应用。AI 可以请求换样本，但不能改动这里的边界或解除锁定。")

func _assets():
	var batch := build.batch
	_text(sidebar,"美术需求清单",18)
	var card := VBoxContainer.new()
	_add(_panel(sidebar,CARD,12,8),card,true)
	_text(card,"%d 实例   →   %d 种规格" % [batch.instances,batch.requirements.size()],19,TEAL)
	_text(card,"%d 待制作   ·   %d 已有任务或候选" % [batch.drafts.size(),batch.requirements.size()-batch.drafts.size()],14)
	_hint(sidebar,"统计建筑组件、直梯与派生墙板，按风格和接口尺寸归并。道路、楼板、通道和风格附加物未计入。候选需复核后才能绑定。")
	if not batch.notices.is_empty():
		_hint(sidebar,str(batch.notices))
	var row := _row(sidebar)
	_btn(row,"导出需求与 L0 草案",export_batch,true,true)
	_btn(row,"刷新库存",rescan)
	_btn(row,"打开保存目录",func(): OS.shell_open(OS.get_user_data_dir()),false,true)
	_btn(sidebar,"将缺项建为 L0 任务",_ask_tasks,false,true).disabled = batch.drafts.is_empty()
	for req in batch.requirements:
		card = VBoxContainer.new()
		_add(_panel(sidebar,CARD,9,7),card,true)
		row = _row(card)
		_text(row,req.title,14,FG,true)
		_text(row,"× %s" % req.slots.size(),15,TEAL)
		var status: String = {"missing":"待制作","existing":"已有任务","candidate":"候选待复核"}[req.status]
		_text(card,"%s    %d × %d × %d mm" % ([status]+req.mm),13,GOLD if req.status=="missing" else TEAL)
		_text(card,d.styles[req.style].title,12,MUTED).tooltip_text = "\n".join(req.slots.slice(0,10))

func switch_tab(index: int):
	tab = index
	scroll.scroll_vertical = 0
	_ui()

func choose(id: String):
	selected = id
	stage.sync(d,build,id)
	switch_tab(0)

func grow(increment: bool):
	act({"op":"grow","seed":(int(seed_input.value)+int(increment))%1000000})

func set_range(key: String, field: String, low: SpinBox, high: SpinBox):
	act({"op":"range","sample":key,"field":field,"low":int(low.value),"high":int(high.value)})

func act(command: Dictionary):
	var err := d.execute([command])
	if err!="":
		_note(err,true)
		return
	_refresh("已更新   ·   %s   /   %d 号种子" % [d.styles[d.state.style].title,d.state.seed])

func history(forward: bool):
	if forward:
		d.history.redo()
	else:
		d.history.undo()
	_refresh("已重做" if forward else "已撤销")

func toggle_cutaway():
	stage.cutaway = not stage.cutaway
	stage.sync(d,build,selected)
	if stage.cutaway:
		stage.frame("focus")
		stage.pitch = 1.03
		stage.target.y = 1.5
		stage.span = 22
		stage.update_camera()
	_note("剖视 · 显示梯段与上层楼板、通道" if stage.cutaway else "已退出剖视")

func toggle_uv():
	stage.cutaway = false
	stage.debug_uv = not stage.debug_uv
	stage.sync(d,build,selected)
	_note("UV 检查 · 每格 1 m，渐变显示立面局部 UV2" if stage.debug_uv else "已关闭 UV 检查")

func toggle_white():
	stage.debug_uv = false
	stage.cutaway = false
	stage.white = not stage.white
	stage.sync(d,build,selected)
	_note("白盒检查 · 功能与槽位保留" if stage.white else "风格预览 · 程序化示意")

func save():
	var err := d.save(project_path)
	if err=="":
		saved = d.digest(d.state)
		_ui()
	_note("已保存到 "+ProjectSettings.globalize_path(project_path) if err=="" else err,err!="")

func reopen():
	var err := d.reopen(project_path)
	if err!="":
		_note(err,true)
		return
	saved = d.digest(d.state)
	_refresh("已读取街区，可撤销")

func rescan():
	build.demand.scan()
	_refresh("已刷新本地任务和发布库")

func export_batch():
	var err := Build.Demand.export_batch(build.batch,batch_path)
	_note("已导出 district_demand.json，点击「打开保存目录」查看" if err=="" else err,err!="")

func _ask_tasks():
	task_dialog.dialog_text = "将在工程 assets/tasks 新建 %d 份草稿。不会覆盖已有任务。\n这项操作写入独立资产库，不随街区撤销。" % build.batch.drafts.size()
	task_dialog.popup_centered()

func _create_tasks():
	var result := build.demand.handoff(build.batch)
	rescan()
	_note("新增 %d 份任务，请在 L0 工作台查看" % result.count if result.error=="" else result.error,result.error!="")

func review():
	if not FileAccess.file_exists(proposal_path):
		_note("暂无待审方案。请先保存街区，再通过 MCP 提案。",true)
		return
	var p: Variant = JSON.parse_string(FileAccess.get_file_as_string(proposal_path))
	var result := d.proposal(p)
	if result.error!="":
		_note(result.error,true)
		return
	offer = p
	var lines := PackedStringArray(["方案涉及 %d 个地块 · 提交后可以整体撤销" % result.changed.size()])
	for k in ["seed","style","road","layers"]:
		if d.state[k]!=result.next[k]:
			lines.append(k+" → "+str(result.next[k]))
	for id in result.changed:
		var after: Dictionary = result.next.lots[id]
		var fields := PackedStringArray()
		for key in after:
			if after[key]!=d.state.lots[id][key]:
				if key=="interior":
					var spec: Dictionary = after[key]
					fields.append("室内 %s / %s楼梯 / %d 段通道" % [Design.Routes.USES[spec.use],"自动" if spec.stairs.is_empty() else "手绘",spec.halls.size()])
				else:
					fields.append("%s %s→%s" % [key,d.state.lots[id][key],after[key]])
		if fields.is_empty():
			fields.append("随道路重排")
		lines.append(id+"  "+"  ".join(fields))
	confirm.dialog_text = "\n".join(lines)
	confirm.popup_centered()

func _apply_offer():
	var r := d.proposal(offer,true)
	if r.error!="":
		_note(r.error,true)
	else:
		_refresh("已应用 AI 提案，可撤销")

func detail():
	var window := Window.new()
	window.title = "建筑精修 · 独立副本（不回写街区）"
	window.size = Vector2i(1280,800)
	window.close_requested.connect(window.queue_free)
	add_child(window)
	var editor = load("res://scenes/building_workbench.tscn").instantiate()
	editor.plan = d.plan()
	editor.initial_selection = selected
	window.own_world_3d = true
	window.add_child(editor)
	window.popup_centered()

func _unhandled_key_input(event):
	if not event.pressed or event.echo:
		return
	if event.is_command_or_control_pressed():
		match event.keycode:
			KEY_Z: history(event.shift_pressed)
			KEY_S: save()
	else:
		match event.keycode:
			KEY_F: stage.frame("all")
			KEY_T: stage.frame("top")
			KEY_G: stage.frame("focus")

func _exit_tree():
	d.history.dispose()

var trace := preload("res://scripts/district/plan_trace.gd").new()
var file_picker := FileDialog.new()
var trace_dialog := ConfirmationDialog.new()
var paper_width: SpinBox
var trace_status: Label

func _setup_trace():
	add_child(file_picker)
	file_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_picker.access = FileDialog.ACCESS_FILESYSTEM
	file_picker.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; 平面图"])
	file_picker.title = "选择顶视平面图"
	file_picker.file_selected.connect(open_trace)
	add_child(trace_dialog)
	trace_dialog.title = "图纸定标与建筑岛识别"
	trace_dialog.ok_button_text = "生成顶视建筑岛"
	trace_dialog.cancel_button_text = "取消"
	trace_dialog.dialog_hide_on_ok = false
	var content := VBoxContainer.new()
	trace_dialog.add_child(content)
	var row := _row(content)
	_text(row,"整张图宽度（米）")
	paper_width = _spin(row,10,125,68)
	_btn(row,"重新识别",trace.recognize)
	_btn(row,"清空选框",func():
		trace.boxes.clear()
		trace.changed.emit()
		trace.queue_redraw())
	_text(content,"左键拖框添加，右键点框删除。矩形每边 4.5–34 m，间距至少 1.1 m。",14)
	_add(content,trace,true)
	trace_status = _text(content,"",14,GOLD)
	trace.changed.connect(func():
		trace_status.text = "共 %d 个岛台（上限 8）。确认会替换当前布局，可撤销。" % trace.boxes.size()
		trace_dialog.get_ok_button().disabled = trace.boxes.is_empty() or trace.boxes.size()>8)
	trace_dialog.confirmed.connect(import_trace)

func open_trace(path: String):
	var err := trace.load_image(path)
	if err!="":
		_note(err,true)
		return
	trace_dialog.popup_centered(Vector2i(815,556))

func import_trace():
	var err := d.execute([{"op":"trace","islands":trace.islands(paper_width.value)}])
	if err!="":
		trace_status.text = err
		return
	trace_dialog.hide()
	selected = "A1"
	_refresh("已按图纸生成建筑岛，可继续调整样本和层数")
	stage.frame("top")

func _roads():
	var r: Dictionary = d.state.road
	_text(sidebar,"道路与建筑岛",18)
	var row := _row(sidebar)
	for kind in ["line","arc","ring"]:
		_btn(row,Design.Site.NAMES[kind],set_road.bind(kind),r.kind==kind,true)
	if r.kind!="plan":
		_road_step("length","环路周长" if r.kind=="ring" else "道路长度"," m",4,100 if r.kind=="ring" else 68,180 if r.kind=="ring" else 116)
		_road_step("width","车行宽度"," m",1,6,14)
		if r.kind=="arc":
			_road_step("bend","转角","°",5,10,70)
	_hint(sidebar,"道路变化会重排建筑。已锁地块若需移动，操作会被拒绝。")
	_btn(sidebar,"从平面图导入建筑岛…",func(): file_picker.popup_centered_ratio(.72),false,true)
	_hint(sidebar,"浅底深色实心矩形可自动提取。复杂底图可手工框选，按图宽定标。图纸模式保留矩形轮廓，替换道路布局。")
	if r.kind=="plan":
		return
	_add(sidebar,HSeparator.new())
	_text(sidebar,"高架连接",17)
	_layer("bridge","沿主路抬升 · 两端接地")
	if d.state.layers.bridge:
		_road_step("height","桥面高度"," m",1,4,7)
		_hint(sidebar,"桥宽为路宽减 2 m，显示桥面、引坡与支柱。仅供布局预览。")
	_add(sidebar,HSeparator.new())
	_text(sidebar,"路边设施",17)
	for pair in [["lights","照明路灯"],["trees","行道树与花池"],["bins","垃圾桶与路牌"],["stops","公交站亭"],["yard","后场与管线"]]:
		if pair[0]!="yard" or r.kind=="line":
			_layer(pair[0],pair[1])

func _layer(key: String, title: String):
	var row := _row(sidebar)
	_text(row,title,14,FG,true)
	var value: bool = d.state.layers[key]
	_btn(row," 已开启 " if value else " 已关闭 ",act.bind({"op":"layer","field":key,"value":not value}),value).name = key

func _road_step(field: String,title: String,unit: String,step: int,lo: int,hi: int):
	var row := _row(sidebar)
	var value: int = d.state.layers.height if field=="height" else d.state.road[field]
	_text(row,title,14,FG,true)
	_btn(row," − ",set_road.bind(d.state.road.kind,field,value-step)).disabled = value-step<lo
	_text(row,str(value)+unit,15,TEAL).custom_minimum_size.x = 56
	_btn(row," ＋ ",set_road.bind(d.state.road.kind,field,value+step)).disabled = value+step>hi

func set_road(kind: String,field := "",value := 0):
	if field=="height":
		act({"op":"layer","field":"height","value":value})
		return
	var r: Dictionary = d.state.road
	var length: int = r.length
	if kind=="ring" and r.kind!="ring":
		length = 124
	elif kind!="ring" and r.kind=="ring":
		length = 84
	if kind=="arc" and r.kind!="arc":
		length = maxi(88,length)
	var c := {"op":"road","kind":kind,"length":length,"width":r.width,"bend":r.bend}
	if field!="":
		c[field] = value
	act(c)

func _routes():
	routes.edit(d.footprint(selected,d.state.lots[selected]))
