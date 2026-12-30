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
var selector := OptionButton.new()
var local_type := OptionButton.new()
var local_title := Label.new()
var selected_zone := 0
var cuts := []
var styles := {}
var revision := ""
const Doc = preload("res://scripts/building/plan_document.gd")
var bounds := Rect2()
var factor := 1.
var origin := Vector2.ZERO
var start := Vector2.ZERO

func edit(owner_ui):
	ui = owner_ui
	revision = Doc.revision(ui.plan)
	host = ui.plan.get_footprint(ui.selected_id)
	if not host:
		ui.status_label.text = "请先选中建筑"
		queue_free()
		return
	target = ui._route_target()
	if not target: target = host.fused_sections[0]
	var r:Dictionary = target.roof
	cuts = r.get("cuts",[]).duplicate(true)
	styles = r.get("styles",{}).duplicate(true)
	if cuts.is_empty() and r.get("split","")=="manual":
		cuts.append([PI*.5 if r.get("horizontal",false) else 0.,r.get("cut",.5)])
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
	split.item_selected.connect(func(_index):
		styles.clear()
		select_zone(0)
		refresh())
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
	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation",10)
	stack.add_child(controls)
	selector.custom_minimum_size.x = 115
	controls.add_child(selector)
	list_cuts()
	selector.item_selected.connect(func(i): fields.cut.set_value_no_signal(cuts[i][1]))
	fields.cut.value_changed.connect(func(value):
		if selector.selected>=0:
			cuts[selector.selected][1] = value
			refresh())
	var remove := Button.new()
	remove.text = "移除选中分界"
	remove.pressed.connect(remove_cut)
	controls.add_child(remove)
	controls.add_child(local_title)
	local_type.add_item("跟随整体屋型")
	for name_text in Roof.LABELS.slice(1): local_type.add_item(name_text)
	local_type.item_selected.connect(func(i):
		if i==0: styles.erase(str(selected_zone))
		else: styles[str(selected_zone)] = {"type":Roof.TYPES[i]}
		refresh())
	controls.add_child(local_type)
	select_zone(0)
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.custom_minimum_size = Vector2(620,76)
	stack.add_child(notice)
	confirmed.connect(apply)
	visibility_changed.connect(func():
		if not visible: queue_free())
	ready_ui = true
	refresh()
	popup_centered_clamped(Vector2i(760,586))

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
	if split.selected==2 and not cuts.is_empty() and kind!=0: r.cuts = cuts.duplicate(true)
	if not styles.is_empty() and kind!=0: r.styles = styles.duplicate(true)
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
	var parts := Roof.zones(poly,r)
	for i in parts.size():
		var zone:PackedVector2Array = parts[i]
		var active := Roof.local_config(r,i)
		preview.draw_colored_polygon(tr*zone,Color("487983" if i==selected_zone else "284552"))
		if kind!=0:
			for patch in Roof.patches(zone,active):
				var line:PackedVector2Array = tr*patch.poly
				line.append(line[0])
				preview.draw_polyline(line,Color("6da59f"),1,true)
		var edge:PackedVector2Array = tr*zone
		edge.append(edge[0])
		preview.draw_polyline(edge,Color("83e8ca"),2,true)
		if parts.size()>1:
			var center:Vector2 = tr*Roof.BOUNDS.polygon_bounds(zone).get_center()
			preview.draw_string(ThemeDB.fallback_font,center-Vector2(30,-5),str(i+1)+" "+Roof.LABELS[Roof.TYPES.find(active.type)],HORIZONTAL_ALIGNMENT_CENTER,60,13,Color.WHITE)
	if not stair.is_empty():
		preview.draw_colored_polygon(tr*stair.zone,Color("fbbe65"))
		preview.draw_line(tr*stair.a,tr*stair.b,Color("7b501d"),2,true)
		preview.draw_circle(tr*stair.b,4,Color.WHITE)
	preview.draw_string(ThemeDB.fallback_font,Vector2(14,preview.size.y-12),"拖线拆区 · Shift 重画分界 · 点选区域改屋型",HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("9ab4c4"))

func list_cuts():
	selector.clear()
	for i in cuts.size():
		selector.add_item("分界 %d" % (i+1))
	if not cuts.is_empty():
		selector.select(cuts.size()-1)
		fields.cut.set_value_no_signal(cuts[-1][1])

# Keep existing local styles when splitting. On merge, prefer the style
# occupying the largest area of the new region. All changes are still a draft.
func redistribute(previous:Array,parts:Array):
	if styles.is_empty(): return
	var next := {}
	for i in parts.size():
		var best := 0.
		var owner := -1
		for j in previous.size():
			var area := 0.
			for overlap in Geometry2D.intersect_polygons(parts[i],previous[j]):
				area += absf(PCGBuildingFootprint.signed_area(overlap))
			if area>best:
				owner = j
				best = area
		if styles.has(str(owner)): next[str(i)] = styles[str(owner)].duplicate()
	styles = next

func remove_cut():
	if cuts.is_empty() or split.selected!=2: return
	var poly:PackedVector2Array = target.normalized_polygon()
	var previous := Roof.zones(poly,config())
	cuts.remove_at(selector.selected)
	list_cuts()
	if cuts.is_empty(): split.select(1)
	redistribute(previous,Roof.zones(poly,config()))
	select_zone(0)
	refresh()

func select_zone(index:int):
	selected_zone = index
	local_title.text = "区域 %d" % (index+1)
	local_type.select(Roof.TYPES.find(styles.get(str(index),{}).get("type","flat")))
	preview.queue_redraw()

func cut_input(event):
	if not event is InputEventMouseButton or event.button_index!=MOUSE_BUTTON_LEFT: return
	if event.pressed:
		start = event.position
		return
	var poly:PackedVector2Array = target.normalized_polygon()
	var point:Vector2 = (event.position-origin)/factor
	if start.distance_to(event.position)<=5:
		var parts := Roof.zones(poly,config())
		for index in parts.size():
			if Geometry2D.is_point_in_polygon(point,parts[index]):
				select_zone(index)
				break
		return
	var line := Roof.divider(poly,(start-origin)/factor,point)
	var next := cuts.duplicate(true)
	if event.shift_pressed and selector.selected>=0:
		next[selector.selected] = line
	elif next.size()<12:
		next.append(line)
	else:
		notice.text = "最多 12 条分界线"
		return
	var pieces := Roof.sliced(poly,next)
	if pieces.size()<=cuts.size()+1 and next.size()>cuts.size():
		notice.text = "分界未分开屋面，请调整位置"
		return
	var selection := selector.selected
	if next.size()>cuts.size(): redistribute(Roof.zones(poly,config()),pieces)
	cuts = next
	split.select(2)
	list_cuts()
	if event.shift_pressed and selection>=0:
		selector.select(selection)
		fields.cut.set_value_no_signal(line[1])
	select_zone(0)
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
	f.resolve_attic_ports(ui.plan.connectors_for_building(host.id),host if host.is_fused() else null)
	return " / ".join(f.validation_errors())

func refresh():
	if not ready_ui: return
	for i in choices.size():
		choices[i].button_pressed = kind==i
		choices[i].queue_redraw()
	preview.queue_redraw()
	space.disabled = kind==0
	selector.disabled = split.selected!=2 or cuts.is_empty()
	local_type.disabled = kind==0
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
	if Doc.revision(ui.plan)!=revision:
		notice.text = "原方案已变化，请重开屋顶预览"
		return
	var next = ui.plan.duplicate(true)
	var parent = next.get_footprint(host.id)
	for f in parent.fused_sections if parent.is_fused() else [parent]:
		if f.id!=target.id and not all_wings.button_pressed: continue
		var issue := change(f)
		if issue!="":
			notice.text = issue
			return
	var road_issue := preload("res://scripts/building/road_controller.gd").placement_error(next,parent,parent.normalized_polygon())
	if road_issue!="":
		notice.text = road_issue
		return
	if ui._replace_plan(next,"屋顶结构 · "+Roof.LABELS[kind]):
		hide()
	else:
		notice.text = ui.status_label.text
