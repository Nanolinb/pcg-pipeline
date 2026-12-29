extends Control

const Mount = preload("res://scripts/building/facade_mount.gd")
var host
var owner_id := &""
var section_id := &""
var selected := -1
var fields := VBoxContainer.new()
var width_m := SpinBox.new()
var height_m := SpinBox.new()
var opened := CheckButton.new()
var library := {}
var pending := ""
var drag := ""
var candidate := {}
var original := {}
var before := {}
var message := Label.new()
var last_camera := Transform3D.IDENTITY

func setup(workbench,canvas:CanvasLayer,panel:VBoxContainer):
	host = workbench
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host._add_heading(panel,"手动附着  ·  门窗")
	var row := HBoxContainer.new()
	panel.add_child(row)
	for kind in Mount.TYPES:
		var button := Button.new()
		button.text = Mount.TYPES[kind]
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.tooltip_text = "拖到当前建筑的外墙，或点击后在墙上放置"
		button.button_down.connect(arm.bind(kind))
		row.add_child(button)
		library[kind] = button
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.add_theme_font_size_override("font_size",13)
	message.add_theme_color_override("font_color",Color("95dbce"))
	panel.add_child(message)
	panel.add_child(fields)
	var dims := HBoxContainer.new()
	fields.add_child(dims)
	for spin in [width_m,height_m]:
		spin.min_value = .6
		spin.max_value = 1000
		spin.step = .01
		spin.prefix = "宽" if spin==width_m else "高"
		spin.suffix = "m"
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dims.add_child(spin)
		spin.value_changed.connect(_dimension.bind(spin))
	row = HBoxContainer.new()
	fields.add_child(row)
	opened.text = "开启机库门"
	row.add_child(opened)
	opened.toggled.connect(_toggle)
	host._button(row,"移除",remove_selected)
	host._button(row,"完成",clear)
	clear()

func _target() -> PCGBuildingFootprint:
	if host.selected_ids.size()!=1 or host.floor_tools.visible: return null
	return host._route_target()

func _process(_delta):
	if not visible: return
	var f := _target()
	if not f or owner_id!=host.selected_id or section_id!=f.id or selected>=f.mounts.size():
		clear()
		return
	if last_camera!=host.camera.global_transform:
		last_camera = host.camera.global_transform
		queue_redraw()

func clear():
	visible = false
	fields.hide()
	selected = -1
	drag = ""
	pending = ""
	candidate = {}
	before = {}
	message.text = "拖到主视图外墙 · 点击已装门窗可修改"

func refresh():
	var f := _target()
	if not f or owner_id!=host.selected_id or f.id!=section_id or selected<0 or selected>=f.mounts.size():
		if pending=="": clear()
		return
	var m:Dictionary = f.mounts[selected]
	fields.show()
	width_m.set_value_no_signal(m.width*.001)
	height_m.set_value_no_signal(m.height*.001)
	opened.visible = m.kind=="hangar_door_basic"
	opened.set_pressed_no_signal(m.opened)
	message.text = "%s   ·   拖左右调宽，拖顶部调高，拖中间平移" % Mount.TYPES[m.kind]
	queue_redraw()

func _select(f:PCGBuildingFootprint,i:int):
	clear()
	owner_id = host.selected_id
	section_id = f.id
	selected = i
	show()
	refresh()

func arm(kind:String):
	clear()
	var f := _target()
	if not f:
		message.text = "请在主体平面选中建筑或融合来源分区"
		return
	owner_id = host.selected_id
	section_id = f.id
	pending = kind
	show()
	message.text = "拖到首层外墙放置 %s · Esc 取消" % Mount.TYPES[kind]

func _ray(f:PCGBuildingFootprint,pos:Vector2,lock_edge:=-1) -> Dictionary:
	var camera:Camera3D = host.camera
	var p := f.normalized_polygon()
	var best := INF
	var result := {}
	var origin := camera.project_ray_origin(pos)
	var direction := camera.project_ray_normal(pos)
	for i in p.size():
		if lock_edge>=0 and i!=lock_edge: continue
		var vec := p[(i+1)%p.size()]-p[i]
		var normal := Vector3(vec.y,0,-vec.x).normalized()
		if normal.dot(direction)>=-.0001: continue
		var base := Vector3(p[i].x,f.ground_elevation,p[i].y)
		var pt = Plane(normal,base).intersects_ray(origin,direction)
		if pt==null: continue
		var dist := origin.distance_to(pt)
		if dist>=best: continue
		var local:Vector3 = pt-base
		var along := Vector2(local.x,local.z).dot(vec.normalized())
		if lock_edge<0 and (along<0 or along>vec.length() or local.y<0 or local.y>f.height()): continue
		result = {"edge":i,"length":vec.length(),"along":along,"y":local.y}
		best = dist
	return result

func _proposal(f:PCGBuildingFootprint,pos:Vector2) -> Dictionary:
	var hit := _ray(f,pos)
	if hit.is_empty(): return {}
	var size:Vector3 = host.catalog.get_definition(pending).size
	var sill := .02
	if pending=="window_basic":
		sill = clampf(hit.y-size.y*.5,.1,maxf(.1,f.floor_height-size.y-.15))
	var w := floori(minf(size.x,hit.length-2*Mount.MARGIN)*100.)*10
	var h := floori(minf(size.y,f.floor_height-sill-.15)*100.)*10
	if w<600 or h<600: return {}
	var at := clampf(hit.along,Mount.MARGIN+w*.0005,hit.length-Mount.MARGIN-w*.0005)
	return {"edge":hit.edge,"at":roundi(at*1000.),"width":w,"height":h,"sill":roundi(sill*1000.),"kind":pending,"opened":false}

func _submit(f:PCGBuildingFootprint,list:Array,history:=true) -> bool:
	if list==f.mounts: return true
	var snapshot:Dictionary = host._footprint_snapshot(host.plan.get_footprint(owner_id)) if history else {}
	var saved := f.mounts
	f.mounts = list
	var error := Mount.validate(f,f.normalized_polygon())
	if error!="" or not host._rebuild_building(owner_id):
		f.mounts = saved
		refresh()
		message.text = error if error!="" else host.status_label.text
		return false
	if history:
		host._register_footprint_action("编辑手动门窗",owner_id,snapshot,host._footprint_snapshot(host.plan.get_footprint(owner_id)))
	refresh()
	return true

func _update_item(changes:Dictionary,history:=true):
	var f := _target()
	if not f or selected<0 or selected>=f.mounts.size(): return
	var list := f.mounts.duplicate(true)
	list[selected].merge(changes,true)
	_submit(f,list,history)

func _toggle(value:bool):
	_update_item({"opened":value})

func _dimension(value:float,spin:SpinBox):
	var change := {}
	change["width" if spin==width_m else "height"] = roundi(value*1000.)
	_update_item(change)

func remove_selected():
	var f := _target()
	if not f or selected<0 or selected>=f.mounts.size(): return
	var list := f.mounts.duplicate(true)
	list.remove_at(selected)
	if _submit(f,list): clear()

func _points(f:PCGBuildingFootprint,m:Dictionary) -> PackedVector2Array:
	var tf := Mount.transform_for(f.normalized_polygon(),m,f.ground_elevation)
	var points := PackedVector2Array()
	for u in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1),Vector2(-1,0),Vector2(1,0),Vector2(0,1),Vector2.ZERO]:
		var pt := tf*Vector3(u.x*m.width*.0005,u.y*m.height*.0005,.025)
		if host.camera.is_position_behind(pt): return PackedVector2Array()
		points.append(host.camera.unproject_position(pt))
	return points

func _draw():
	var f := _target()
	if not f: return
	var m:Dictionary = f.mounts[selected] if selected>=0 and selected<f.mounts.size() else candidate
	if m.is_empty(): return
	var pts := _points(f,m)
	if pts.is_empty(): return
	var color := Color("6deacf")
	var box := pts.slice(0,4)
	if pending!="": draw_colored_polygon(box,Color("6deacf55"))
	box.append(pts[0])
	draw_polyline(box,color,2,true)
	if pending=="":
		for i in range(4,8):
			draw_circle(pts[i],8,Color("14232b"))
			draw_circle(pts[i],5,Color("ffbc61") if i==6 else color)
	var pos := pts[6]+Vector2(-66,-36)
	draw_rect(Rect2(pos,Vector2(132,24)),Color("11232c"))
	draw_string(ThemeDB.fallback_font,pos+Vector2(6,17),"%.2f × %.2f m" % [m.width*.001,m.height*.001],HORIZONTAL_ALIGNMENT_CENTER,120,14,color)

func _outside(pos:Vector2) -> bool:
	return pos.y<100 or pos.x<355 or host.right_panel.get_global_rect().has_point(pos)

func handle(event:InputEvent) -> bool:
	if event is InputEventKey and event.pressed and (event.keycode==KEY_ESCAPE or ((event.meta_pressed or event.ctrl_pressed) and event.keycode==KEY_Z and (drag!="" or pending!=""))):
		if drag!="":
			_update_item(original,false)
			drag = ""
			before = {}
			return true
		if visible:
			clear()
			return true
	if not event is InputEventMouse: return false
	if event is InputEventMouseButton and event.button_index!=MOUSE_BUTTON_LEFT: return false
	var f := _target()
	if not f: return false
	var pos:Vector2 = event.position
	if drag!="":
		if event is InputEventMouseButton and not event.pressed:
			var now:Dictionary = host._footprint_snapshot(host.plan.get_footprint(owner_id))
			if f.mounts[selected]!=original: host._register_footprint_action("拖动门窗",owner_id,before,now)
			before = {}
			drag = ""
		else:
			var hit := _ray(f,pos,original.edge)
			if not hit.is_empty():
				var value := {}
				if drag=="width": value.width = maxi(600,roundi(absf(hit.along-original.at*.001)*200.)*10)
				if drag=="height": value.height = maxi(600,roundi((hit.y-original.sill*.001)*100.)*10)
				if drag=="move": value.at = roundi(hit.along*100.)*10
				_update_item(value,false)
		return true
	if pending!="":
		if _outside(pos):
			candidate = {}
			queue_redraw()
			return false
		candidate = _proposal(f,pos)
		queue_redraw()
		if event is InputEventMouseButton and not event.pressed:
			if candidate.is_empty():
				message.text = "请落在选中建筑的外墙上，Esc 取消"
			else:
				var list := f.mounts.duplicate(true)
				list.append(candidate)
				if _submit(f,list): _select(f,list.size()-1)
		return true
	if _outside(pos) or not event is InputEventMouseButton or not event.pressed: return false
	if selected>=0 and selected<f.mounts.size():
		var pts := _points(f,f.mounts[selected])
		for i in range(4,pts.size()):
			if pos.distance_to(pts[i])<=12.:
				drag = ["width","width","height","move"][i-4]
				original = f.mounts[selected].duplicate(true)
				before = host._footprint_snapshot(host.plan.get_footprint(owner_id))
				return true
	if f.mounts.is_empty(): return false
	var hit := _ray(f,pos)
	if not hit.is_empty():
		for i in f.mounts.size():
			var slot := Mount.hole(f.mounts[i])
			if hit.edge==slot.edge_index and hit.along>=slot.s0 and hit.along<=slot.s1 and hit.y>=slot.y0 and hit.y<=slot.y1:
				_select(f,i)
				return true
	return false
