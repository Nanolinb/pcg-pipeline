extends ConfirmationDialog

const Roof = preload("res://scripts/building/roof.gd")
var ui
var target
var host
var fields := {}
var kind := 0
var space := OptionButton.new()
var split := OptionButton.new()
var total := CheckBox.new()
var storey := CheckBox.new()
var group := CheckBox.new()
var all_wings := CheckBox.new()
var notice := Label.new()
var preview := Control.new()
var choices := []
var stair := {}
var horizontal := false
var ready_ui := false
var bounds := Rect2()
var factor := 1.
var origin := Vector2.ZERO
var start := Vector2.ZERO

func edit(owner_ui):
	ui = owner_ui
	host = ui.plan.get_footprint(ui.selected_id)
	if not host:
		ui.status_label.text = "请先选中建筑"
		queue_free()
		return
	target = ui._route_target()
	if not target: target = host.fused_sections[0]
	var r:Dictionary = target.roof
	title = "屋顶结构   /   "+String(host.id)
	get_cancel_button().text = "取消"
	ok_button_text = "应用屋顶"
	dialog_hide_on_ok = false
	ui.add_child(self)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",12)
	add_child(stack)
	var row := HBoxContainer.new()
	stack.add_child(row)
	kind = Roof.TYPES.find(r.get("type","flat"))
	for index in Roof.TYPES.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(104,80)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggle_mode = true
		b.pressed.connect(func():
			kind = index
			refresh())
		b.draw.connect(draw_icon.bind(b,index))
		row.add_child(b)
		choices.append(b)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation",18)
	stack.add_child(body)
	preview.custom_minimum_size = Vector2(342,244)
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview.draw.connect(draw_plan)
	preview.gui_input.connect(cut_input)
	body.add_child(preview)
	var grid := GridContainer.new()
	grid.columns = 2
	body.add_child(grid)
	for item in [["rise","起拱 / 脊高  m",3.,.1],["angle","坡向  °",0.,5.],["overhang","出檐  m",0.,.05],["bays","锯齿跨数",4.,1.],["cut","分界比例",.5,.01]]:
		var label := Label.new()
		label.text = item[1]
		grid.add_child(label)
		var box := SpinBox.new()
		box.custom_minimum_size.x = 144
		box.min_value = Roof.RANGES[item[0]][0]
		box.max_value = Roof.RANGES[item[0]][1]
		box.step = item[3]
		box.value = r.get(item[0],item[2])
		grid.add_child(box)
		fields[item[0]] = box
		box.value_changed.connect(func(_v): refresh())
	for text in ["按凹角分区","整片屋顶","手动划线"]:
		split.add_item(text)
	split.select(["auto","whole","manual"].find(r.get("split","auto")))
	horizontal = r.get("horizontal",false)
	split.item_selected.connect(func(_index): refresh())
	grid.add_child(split)
	for text in ["封闭顶板","顶层挑空","可进入阁楼"]:
		space.add_item(text)
	space.select(["closed","open","attic"].find(r.get("space",Roof.default_space(target))))
	grid.add_child(space)
	space.item_selected.connect(func(_i): refresh())
	for opt in [[storey,"锁定层高",r.is_empty() or r.has("storey")],[total,"锁定当前总高",r.has("total")],[all_wings,"应用整栋",ui._route_target()==null],[group,"同高合并",r.get("group",true)]]:
		opt[0].text = opt[1]
		opt[0].button_pressed = opt[2]
		grid.add_child(opt[0])
		opt[0].toggled.connect(func(_v): refresh())
	group.visible = host.is_fused()
	all_wings.visible = group.visible
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.custom_minimum_size = Vector2(620,76)
	stack.add_child(notice)
	confirmed.connect(apply)
	visibility_changed.connect(func():
		if not visible: queue_free())
	ready_ui = true
	refresh()
	popup_centered_clamped(Vector2i(730,520))

func draw_icon(b:Button,index:int):
	var points := PackedVector2Array()
	for i in 49:
		var t := float(i)/48
		var h := Roof.profile(Roof.TYPES[index],t)
		if index==0: h = 0.
		if index==3: h = minf(1.,minf(t,1.-t)*3.5)
		if index==4: h = fposmod(t*3.,1.)
		points.append(Vector2(b.size.x*.5-33+t*66,38-h*22))
	var color := Color("77edcc") if index==kind else Color("b8c9d4")
	b.draw_polyline(points,color,2.6,true)
	b.draw_string(ThemeDB.fallback_font,Vector2(0,65),Roof.LABELS[index],HORIZONTAL_ALIGNMENT_CENTER,b.size.x,16,color)

func config() -> Dictionary:
	var r := {"space":["closed","open","attic"][space.selected],"type":Roof.TYPES[kind],"group":group.button_pressed,"horizontal":horizontal,"split":["auto","whole","manual"][split.selected]}
	for key in fields:
		r[key] = fields[key].value
	return r

func draw_plan():
	var poly:PackedVector2Array = target.normalized_polygon()
	bounds = Roof.BOUNDS.polygon_bounds(poly)
	factor = minf((preview.size.x-44)/bounds.size.x,(preview.size.y-68)/bounds.size.y)
	origin = (preview.size-Vector2(0,24))*.5-bounds.get_center()*factor
	var tr := Transform2D(Vector2.RIGHT*factor,Vector2.DOWN*factor,origin)
	preview.draw_rect(Rect2(Vector2.ZERO,preview.size),Color("152631"))
	var r := config()
	for zone in Roof.zones(poly,r):
		preview.draw_colored_polygon(tr*zone,Color("365e67"))
		if kind!=0:
			for patch in Roof.patches(zone,r):
				var line:PackedVector2Array = tr*patch.poly
				line.append(line[0])
				preview.draw_polyline(line,Color("6da59f"),1,true)
		var edge:PackedVector2Array = tr*zone
		edge.append(edge[0])
		preview.draw_polyline(edge,Color("83e8ca"),2,true)
	if not stair.is_empty():
		preview.draw_colored_polygon(tr*stair.zone,Color("fbbe65"))
		preview.draw_line(tr*stair.a,tr*stair.b,Color("7b501d"),2,true)
		preview.draw_circle(tr*stair.b,4,Color.WHITE)
	preview.draw_string(ThemeDB.fallback_font,Vector2(14,preview.size.y-12),"拖一条横线或竖线划分屋面",HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("9ab4c4"))

func cut_input(event):
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if event.pressed:
			start = event.position
		elif start.distance_to(event.position)>5:
			var delta:Vector2 = (event.position-start).abs()
			horizontal = delta.x>delta.y
			var point:Vector2 = ((event.position+start)*.5-origin)/factor
			var ratio := (point-bounds.position)/bounds.size
			split.select(2)
			fields.cut.value = ratio.y if horizontal else ratio.x
			refresh()

func change(f) -> String:
	var before:float = f.height()+Roof.rise(f.roof)
	var r := config()
	if storey.button_pressed: r.storey = f.floor_height
	if total.button_pressed:
		r.total = before
		if not storey.button_pressed:
			f.floor_height = (before-Roof.rise(r))/f.floors
	f.roof = r
	return " / ".join(f.validation_errors())

func refresh():
	if not ready_ui: return
	for i in choices.size():
		choices[i].button_pressed = kind==i
		choices[i].queue_redraw()
	preview.queue_redraw()
	space.disabled = kind==0
	for key in fields:
		fields[key].editable = kind!=0 and (key!="bays" or kind==4) and (key!="cut" or split.selected==2)
	var draft = target.duplicate(true)
	var issue := change(draft)
	var n := Roof.zones(target.normalized_polygon(),config()).size()
	var info := "%d 层 × %.2f m   +   屋顶 %.2f m     总高 %.2f m     ·     %d 区" % [draft.floors,draft.floor_height,Roof.rise(draft.roof),draft.height()+Roof.rise(draft.roof),n]
	stair.clear()
	if Roof.attic(draft) and issue=="":
		stair = preload("res://scripts/building/interior_routes.gd").solve(draft).levels[-1].stair.duplicate(true)
		info += " · 橙色梯位净高 ≥ 2 m"
	if kind!=0: info += "\n坡顶暂停女儿墙、检修屋及晾晒架，原绑定保留。"
	if kind in [1,2,3,4]:
		var dim := Roof.BOUNDS.polygon_bounds(Roof.frame(draft.roof).affine_inverse()*Roof.zones(target.normalized_polygon(),draft.roof)[0]).size
		var run := float([0.,dim.x,dim.x*.5,minf(dim.x,dim.y)*.5,dim.x/fields.bays.value][kind])
		info += " 首区坡度 %.1f°" % rad_to_deg(atan2(fields.rise.value,run))
	if n>1 and fields.overhang.value>0: info += " 分区屋面收齐檐线。"
	notice.text = info if issue=="" else issue
	notice.modulate = Color("84dcc3") if issue=="" else Color("ffb386")
	get_ok_button().disabled = issue!=""

func apply():
	var next = ui.plan.duplicate(true)
	var parent = next.get_footprint(host.id)
	for f in parent.fused_sections if parent.is_fused() else [parent]:
		if f.id!=target.id and not all_wings.button_pressed: continue
		var issue := change(f)
		if issue!="":
			notice.text = issue
			return
	if ui._replace_plan(next,"屋顶结构 · "+Roof.LABELS[kind]):
		hide()
	else:
		notice.text = ui.status_label.text
