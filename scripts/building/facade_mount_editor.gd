extends Control

const Mount = preload("res://scripts/building/facade_mount.gd")
var host
var owner_id := &""
var section_id := &""
var selected := -1
var fields := VBoxContainer.new()
var width_m := SpinBox.new()
var height_m := SpinBox.new()
var window_row := HBoxContainer.new()
var floor_no := SpinBox.new()
var sill_m := SpinBox.new()
var gallery_m := SpinBox.new()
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
	fields.add_child(window_row)
	for spin in [floor_no,sill_m]:
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		window_row.add_child(spin)
	floor_no.prefix = "楼层"
	floor_no.suffix = "F"
	floor_no.min_value = 1
	floor_no.max_value = 64
	floor_no.value_changed.connect(func(n): _update_item({"level":int(n)-1}))
	sill_m.prefix = "窗台"
	sill_m.suffix = "m"
	sill_m.min_value = .02
	sill_m.max_value = 24.
	sill_m.step = .01
	sill_m.value_changed.connect(func(n): _update_item({"sill":roundi(n*1000.)}))
	fields.add_child(gallery_m)
	gallery_m.prefix = "沿墙回廊宽"
	gallery_m.suffix = "m"
	gallery_m.min_value = 1.2
	gallery_m.max_value = 20.
	gallery_m.step = .05
	gallery_m.tooltip_text = "同一分区共用回廊宽度。跨层大门自动腾空中央和门前。"
	gallery_m.value_changed.connect(_gallery)
	row = HBoxContainer.new()
	fields.add_child(row)
	opened.text = "开启机库门"
	row.add_child(opened)
	opened.toggled.connect(_toggle)
	host._button(row,"移除",remove_selected)
	host._button(row,"完成",clear)
	clear()

func add_example():
	if host._pending_road(): return
	var next := host.plan.duplicate(true) as PCGBuildingPlan
	var f := PCGBuildingFootprint.new()
	var serial := next.footprints.size()+1
	f.id = &"Hangar_%d" % serial
	while next.get_footprint(f.id):
		serial += 1
		f.id = &"Hangar_%d" % serial
	var a := Vector2(ceilf(host._plan_bounds().end.x)+3,0)
	f.polygon = PackedVector2Array([a,a+Vector2(18,0),a+Vector2(18,12),a+Vector2(0,12)])
	f.floors = 4
	f.floor_height = 3.2
	f.roof = {"type":"arch","rise":3.,"space":"closed"}
	f.interior_design.use = "warehouse"
	f.mounts = [
		{"kind":"hangar_door_basic","edge":2,"at":9000,"width":10000,"height":8600,"sill":20,"opened":true,"gallery_mm":2800},
		{"kind":"window_basic","edge":2,"at":16000,"width":950,"height":1200,"sill":850,"level":3,"opened":false}]
	next.footprints.append(f)
	if next.site.has("road") and host._road_conflict(next):
		host.status_label.text = "示例位置与道路冲突，请调整道路后再试"
		return
	if not host._replace_plan(next,"添加四层机库示例"): return
	host._set_editor_mode(PCGBuildingPlanEditor.InteractionMode.FOOTPRINT,"已追加机库 · 拉门顶调高度，点「室内」逐层查看 · ⌘/Ctrl+Z 撤销")
	host._select_footprint(f.id)
	var placed := _target()
	if not placed: return
	host.camera_yaw = .19
	host.camera_pitch = .11
	host.camera_distance = 33.
	host.camera_target = Vector3(a.x+9,placed.ground_elevation+6.5,9)
	host._update_camera()
	_select(placed,0)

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
	window_row.visible = m.kind=="window_basic"
	floor_no.set_value_no_signal(m.get("level",0)+1)
	sill_m.set_value_no_signal(m.sill*.001)
	opened.visible = m.kind=="hangar_door_basic"
	gallery_m.visible = opened.visible and Mount.Hangar.active(f)
	gallery_m.set_value_no_signal(Mount.Hangar.width_mm(f)*.001)
	opened.set_pressed_no_signal(m.opened)
	if window_row.visible:
		message.text = "窗 · 拖中心跨层移动，窗台从所在层地面起算"
	elif gallery_m.visible:
		var last := ceili(((m.height+m.sill)*.001+.15-.0001)/f.floor_height)
		message.text = "门洞 1–%dF · 中央挑空至屋顶" % last if last>1 else "中央挑空至屋顶 · 回廊在门前让位"
	else:
		message.text = "拖左右调宽，拖顶部调高，拖中心平移"
	queue_redraw()

func _select(f:PCGBuildingFootprint,i:int):
	host._start_mount_edit()
	clear()
	owner_id = host.selected_id
	section_id = f.id
	selected = i
	show()
	refresh()

func arm(kind:String):
	host._start_mount_edit()
	clear()
	var f := _target()
	if not f:
		message.text = "请在主体平面选中建筑或融合来源分区"
		return
	owner_id = host.selected_id
	section_id = f.id
	pending = kind
	show()
	message.text = {"window_basic":"拖到任意楼层 · Esc 取消","hangar_door_basic":"门从地面起，可拉高跨层 · Esc 取消","door_basic":"拖到首层外墙 · Esc 取消"}[kind]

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

func _window_position(f:PCGBuildingFootprint,y:float,h:float) -> Dictionary:
	var level := clampi(floori(y/f.floor_height),0,f.floors-1)
	var local := y-level*f.floor_height
	var sill := clampf(local-h*.5,.02,maxf(.02,f.floor_height-h-.15))
	return {"level":level,"sill":roundi(sill*1000.)}

func _proposal(f:PCGBuildingFootprint,pos:Vector2) -> Dictionary:
	var hit := _ray(f,pos)
	if hit.is_empty(): return {}
	var size:Vector3 = host.catalog.get_definition(pending).size
	var ceiling := f.floor_height*(f.floors if pending=="hangar_door_basic" else 1)
	var w := floori(minf(size.x,hit.length-2*Mount.MARGIN)*100.+.0001)*10
	var h := floori(minf(size.y,ceiling-.17)*100.+.0001)*10
	if w<600 or h<600: return {}
	var at := clampf(hit.along,Mount.MARGIN+w*.0005,hit.length-Mount.MARGIN-w*.0005)
	var item := {"edge":hit.edge,"at":roundi(at*1000.),"width":w,"height":h,"sill":20,"kind":pending,"opened":false}
	if pending=="window_basic":
		item.merge(_window_position(f,hit.y,h*.001),true)
	if pending=="hangar_door_basic" and Mount.Hangar.active(f):
		item.gallery_mm = Mount.Hangar.width_mm(f)
	return item

func _gallery(value:float):
	var f := _target()
	if not f: return
	var list := f.mounts.duplicate(true)
	for m in list:
		if m.kind=="hangar_door_basic": m.gallery_mm = roundi(value*1000.)
	_submit(f,list)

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
	host.status_label.text = "已更新门窗、楼板和碰撞 · ⌘/Ctrl+Z 撤销"
	host._last_param_snapshot = host._footprint_snapshot(host.plan.get_footprint(owner_id))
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
	var tf := Mount.transform_for(f.normalized_polygon(),m,f.ground_elevation,f.floor_height)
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
	var label := "%.2f × %.2f m" % [m.width*.001,m.height*.001]
	if m.kind=="window_basic": label = "%dF   " % (m.get("level",0)+1)+label
	var pos := pts[6]+Vector2(-83,-36)
	draw_rect(Rect2(pos,Vector2(166,24)),Color("11232c"))
	draw_string(ThemeDB.fallback_font,pos+Vector2(6,17),label,HORIZONTAL_ALIGNMENT_CENTER,154,14,color)

func _outside(pos:Vector2) -> bool:
	return host._over_ui(pos)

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
				if drag=="height": value.height = maxi(600,roundi((hit.y-Mount.bottom(original,f.floor_height))*100.)*10)
				if drag=="move":
					value.at = roundi(hit.along*100.)*10
					if original.kind=="window_basic":
						value.merge(_window_position(f,hit.y,original.height*.001))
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
			var slot := Mount.hole(f.mounts[i],f.floor_height)
			if hit.edge==slot.edge_index and hit.along>=slot.s0 and hit.along<=slot.s1 and hit.y>=slot.y0 and hit.y<=slot.y1:
				_select(f,i)
				return true
	return false
