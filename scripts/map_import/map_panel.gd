extends ConfirmationDialog
const Source = preload("res://scripts/map_import/map_source.gd")
const Doc = preload("res://scripts/building/plan_document.gd")
const RoadImport = preload("res://scripts/map_import/road_import.gd")
var photo := preload("res://scripts/map_import/map_image.gd").new()
var region := preload("res://scripts/map_import/map_range.gd").new()
var raw = {}
var src := Source.new()
var ui
var revision := ""
var result := {}
var import_mode := OptionButton.new()
var policy := OptionButton.new()
var compact := CheckBox.new()
var sample_confirmed := false
var sample := OptionButton.new()
var preview := Control.new()
var notice := Label.new()
var issues := RichTextLabel.new()
var sidebar := VBoxContainer.new()
var bounds := Rect2()
var factor := 1.
var offset := Vector2.ZERO
var pan := Vector2.ZERO
var zoom := 1.
var filename := Label.new()
var overlay := Control.new()
var road_candidates: Array = []
var road_issues := PackedStringArray()

var land_only := false

func open(editor,entry := ""):
	ui = editor
	title = "导入地图   /   建筑岛预览"
	dialog_hide_on_ok = false
	transient = true
	exclusive = true
	get_cancel_button().text = "取消"
	get_ok_button().text = "应用到顶视图"
	get_ok_button().disabled = true
	land_only = entry in ["growth","reserved","policy"]
	if land_only:
		confirmed.connect(save_ranges)
	else:
		confirmed.connect(apply)
	close_requested.connect(hide)
	visibility_changed.connect(func():
		if not visible:
			overlay.queue_free()
			queue_free())
	var layout := HBoxContainer.new()
	add_child(layout)
	layout.add_theme_constant_override("separation",16)
	layout.add_child(preview)
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview.clip_contents = true
	overlay.clip_contents = true
	preview.draw.connect(_draw_map.bind(preview))
	preview.gui_input.connect(_input_map)
	sidebar.custom_minimum_size.x = 275
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 305
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	sidebar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(sidebar)
	sidebar.add_theme_constant_override("separation",9)
	var query := preload("res://scripts/map_import/map_query.gd").new()
	button("在线查询  ·  坐标与范围  ▾",func(): query.visible = not query.visible)
	sidebar.add_child(query)
	query.setup(self)
	query.visible = entry=="query"
	button("本地地图 / 图片 …",pick)
	sidebar.add_child(photo)
	photo.setup(self)
	if FileAccess.file_exists(photo.DRAFT):
		button("继续上次图片草稿",photo.restore)
	button("试用工业街区示例",func():
		import_mode.select(1)
		load_data(JSON.parse_string(FileAccess.get_file_as_string("res://assets/map_samples/factory.geojson")),"示例 · 机库 / 办公 / 车间 / 住宅"))
	button("试用六类屋顶示例",func():
		import_mode.select(1)
		load_data(JSON.parse_string(FileAccess.get_file_as_string("res://assets/map_samples/roofs.geojson")),"示例 · 六类屋面与阁楼"))
	button("试用三维道路与高架示例",func():
		import_mode.select(1)
		load_data(JSON.parse_string(FileAccess.get_file_as_string("res://assets/map_samples/roads.geojson")),"示例 · 地面道路 / 高架 / 建筑"))
	filename.text = "支持 WGS84 经纬度与本地米制样例"
	filename.clip_text = true
	sidebar.add_child(filename)
	region.setup(self)
	issues.custom_minimum_size.y = 94
	for t in ["追加到当前方案","替换当前方案","增量更新 · 保护手改"]:
		import_mode.add_item(t)
	sidebar.add_child(import_mode)
	import_mode.item_selected.connect(func(_i): refresh())
	for t in ["住宅街区","办公街区","工业车间","仓储区"]:
		sample.add_item("缺失参数按 · "+t+" 补全")
	sidebar.add_child(sample)
	sample.item_selected.connect(func(_i):
		sample_confirmed = true
		grow(false))
	for title_text in ["建议后逐栋确认","仅指定生长区","自动补全未知区"]:
		policy.add_item(title_text)
	policy.select(clampi(ui.plan.map_data.get("policy",0),0,2))
	sidebar.add_child(policy)
	policy.item_selected.connect(func(_i): grow(false))
	notice.add_theme_color_override("font_color",Color("8ee9d0"))
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	compact.button_pressed = src.prefer_single_storey
	compact.tooltip_text = "只影响未提供层数、檐高或总高且自动梯无解的新楼。关闭后保留样本推算的层数。"
	compact.hide()
	sidebar.add_child(compact)
	compact.toggled.connect(func(enabled):
		src.prefer_single_storey = enabled
		refresh())
	sidebar.add_child(notice)
	button("预估资产变化",preview_demand)
	button("仅保存生长区、禁建区与策略",save_ranges)
	issues.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sidebar.add_child(issues)
	button("全部选中",func(): select_all(true))
	button("全部排除",func(): select_all(false))
	button("适配视图",fit)
	ui.plan_editor.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(_draw_map.bind(overlay))
	revision = Doc.revision(ui.plan)
	if land_only:
		_setup_land(entry)
	popup_centered_clamped(Vector2i(950,610))
	if entry in ["local","road"]:
		pick.call_deferred(entry=="road")

func _setup_land(entry: String):
	title = "用地规划  /  当前方案"
	for child in sidebar.get_children():
		child.visible = child in [region.tool,policy,notice]
	for index in 5:
		region.tool.set_item_disabled(index,true)
	region.tool.select(6 if entry=="reserved" else 5)
	var label := Label.new()
	label.text = "补全策略"
	sidebar.add_child(label)
	sidebar.move_child(label,policy.get_index())
	notice.text = "左键拖框新增范围，右键平移，滚轮缩放。绿色为生长区，红色为禁建区。仅保存约束，已有建筑保持原位。"
	button("清除本次新增范围",func():
		src.zones.clear()
		src.manual_zones.clear()
		src.excluded.clear()
		region.areas.clear()
		region.clear_trace())
	button("适配视图",fit)
	get_ok_button().text = "保存用地与策略"
	get_ok_button().disabled = false
	for road in ui.plan.ground_roads:
		region.roads.append(road.points)
	fit()
	if entry=="policy":
		policy.grab_focus.call_deferred()

func button(label:String,cb:Callable):
	var b := Button.new()
	b.text = label
	sidebar.add_child(b)
	b.pressed.connect(cb)

func pick(roads_only := false):
	var picker := FileDialog.new()
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.filters = PackedStringArray(["*.geojson,*.json,*.jpg,*.jpeg,*.png,*.webp ; 地图或图片"])
	if roads_only:
		picker.filters = PackedStringArray(["*.geojson,*.json ; 道路与建筑"])
	add_child(picker)
	picker.file_selected.connect(func(path):
		if path.get_extension().to_lower() in ["geojson","json"]:
			load_data(JSON.parse_string(FileAccess.get_file_as_string(path)),path.get_file())
		else:
			photo.load_photo(path))
	picker.visibility_changed.connect(func():
		if not picker.visible: picker.queue_free())
	picker.popup_centered_ratio(.8)

func load_data(data,tag:String,from_photo:=false):
	if not from_photo:
		photo.reset()
	if not is_instance_valid(ui):
		return
	sample_confirmed = false
	raw = data
	filename.text = tag
	var issue := src.parse(data,ui.plan.map_data.get("origin",[]),tag)
	var imported := RoadImport.read(data,src,tag)
	road_candidates = imported.roads
	road_issues = imported.issues
	region.reset(data)
	for road in road_candidates:
		region.roads.append(road.points.duplicate())
		src.road_bands.append_array(Geometry2D.offset_polyline(road.points,maxf(road.width*.5,1.),Geometry2D.JOIN_ROUND,Geometry2D.END_ROUND))
	src.populate(ui.plan,sample.selected,policy.selected,false)
	for row in src.rows:
		if row.get("estimate",false): continue
		row.label = str(row.props.get("name",row.key)).left(18)
	fit()
	if issue!="" and not (issue=="未找到建筑多边形" and not road_candidates.is_empty()):
		compact.hide()
		result.clear()
		notice.text = issue
		issues.text = ""
		get_ok_button().disabled = true
		return
	refresh()

func grow(manual:bool):
	if land_only:
		preview.queue_redraw()
		return
	src.populate(ui.plan,sample.selected,policy.selected,manual)
	refresh()

func fit():
	zoom = 1.
	pan = Vector2.ZERO
	var points := PackedVector2Array()
	if photo.texture:
		var dim := Vector2(photo.source.get_size())
		points.append_array(photo.transform*PackedVector2Array([Vector2.ZERO,dim,Vector2(dim.x,0),Vector2(0,dim.y)]))
	for row in src.rows:
		points.append_array(row.poly)
	for road in road_candidates:
		points.append_array(road.points)
	for zone in src.zones+Source.rings(ui.plan.map_data,"growth"):
		points.append_array(zone)
	if land_only:
		for building in ui.plan.footprints:
			points.append_array(building.normalized_polygon())
		for road in region.roads:
			points.append_array(road)
		for zone in src.excluded+Source.rings(ui.plan.map_data,"reserved"):
			points.append_array(zone)
		if points.is_empty():
			points.append_array(PackedVector2Array([Vector2(-50,-50),Vector2(50,50)]))
	bounds = Rect2()
	if points.size():
		bounds = Rect2(points[0],Vector2.ZERO)
		for p in points:
			bounds = bounds.expand(p)
	preview.queue_redraw()
	overlay.queue_redraw()

func select_all(value:bool):
	for row in src.rows:
		row.selected = value
	refresh()

func refresh():
	result = src.prepare(ui.plan,import_mode.selected!=1,sample.selected,import_mode.selected==2)
	result.plan = RoadImport.merge(result.plan,road_candidates,import_mode.selected==1)
	result.plan.map_data.policy = policy.selected
	compact.visible = not result.compact.is_empty()
	compact.text = "无梯位时按单层估算 · %d 栋" % result.compact.size()
	notice.text = "新增 %d · 更新 %d · 道路 %d 条 · 提示 %d\n确认后共 %d 栋" % [result.added,result.updated,road_candidates.size(),result.issues.size(),result.plan.footprints.size()]
	var all_issues: Array = result.issues.duplicate()
	all_issues.append_array(road_issues)
	issues.text = ("道路将生成正式三维对象；未知高架标高需在主视调整。\n" if not road_candidates.is_empty() else "")+"点击建筑选取或排除，滚轮缩放，右键平移。连续圈选可合并，Shift 排除。\n\n"+"\n".join(all_issues)
	get_ok_button().disabled = result.added+result.updated==0 and road_candidates.is_empty()
	preview.queue_redraw()
	overlay.queue_redraw()

func save_ranges():
	if Doc.revision(ui.plan)!=revision:
		notice.text = "原方案已变化，请重新打开预览"
		return
	var next = ui.plan.duplicate(true)
	if next.map_data.is_empty():
		next.map_data = {"version":1,"origin":src.origin,"pending":[],"sources":{}}
	next.map_data.policy = policy.selected
	src.store_ranges(next.map_data)
	if ui._replace_plan(next,"保存生成约束"): hide()
	else: notice.text = ui.status_label.text

func preview_demand():
	if result.is_empty() or result.added+result.updated==0 or Doc.revision(ui.plan)!=revision:
		notice.text = "请先选中待导入建筑，并确认当前方案未变化"
		return
	var next:PCGBuildingPlan = result.plan.duplicate(true)
	var issue := Doc.validate(next,ui.catalog)
	if issue!="":
		notice.text = issue
		return
	var neighbors:Dictionary = ui._neighbors(next)
	var roots := {}
	var temporary := []
	for f in next.footprints:
		var cached:Node3D = ui.building_nodes.get(f.id)
		if ui._can_reuse(cached,f,next,neighbors[f.id]):
			roots[f.id] = cached
			continue
		var built:Dictionary = ui.generator.build_building(f,next.seed_for(f),ui.catalog,neighbors[f.id],
			next.facade_exclusions_for(f.id),next,next.connectors_for_building(f.id))
		if not built.errors.is_empty():
			notice.text = " / ".join(built.errors)
			break
		roots[f.id] = built.root
		temporary.append(built.root)
	if roots.size()==next.footprints.size():
		var before:Dictionary = ui.assets.forecast(ui.plan,ui.building_nodes,ui.catalog)
		var after:Dictionary = ui.assets.forecast(next,roots,ui.catalog)
		if before.error=="" and after.error=="":
			var area := 0.
			for n in after.procedural.area_m2.values(): area += n
			var changed := {}
			for row in before.requirements:
				changed[row.key] = [row.title,-row.slots.size()]
			for row in after.requirements:
				if not changed.has(row.key): changed[row.key] = [row.title,0]
				changed[row.key][1] += row.slots.size()
			var delta := PackedStringArray()
			for item in changed.values():
				if item[1]!=0: delta.append("%s  %+d" % item)
			notice.text = "构件 %d → %d · 规格 %d → %d\n屋面 %.1f m² · 阁楼板 %d" % [before.instances,after.instances,before.requirements.size(),after.requirements.size(),area,after.procedural.attic_slabs]
			issues.text = "按规格比较 · 未创建任务\n"+"\n".join(delta)+"\n"+"\n".join(result.issues)
		else:
			notice.text = before.error+after.error
	for node in temporary: node.free()

func needs_sample() -> bool:
	for row in src.rows:
		if row.selected and not row.get("estimate",false):
			var p:Dictionary = row.props
			if src.number(p.get("num_floors",p.get("levels",p.get("building:levels",0))))<=0 and src.number(p.get("height",0))<=0 and src.number(p.get("eave_height",0))<=0:
				return true
	return false

func apply():
	if not sample_confirmed and needs_sample():
		var prompt := ConfirmationDialog.new()
		prompt.title = "部分建筑缺少高度，采用哪类街区？"
		prompt.ok_button_text = "更新预览"
		prompt.get_cancel_button().text = "返回"
		var options := OptionButton.new()
		for i in sample.item_count:
			options.add_item(sample.get_item_text(i))
		options.select(sample.selected)
		prompt.add_child(options)
		prompt.confirmed.connect(func():
			sample_confirmed = true
			sample.select(options.selected)
			grow(false))
		prompt.visibility_changed.connect(func():
			if not prompt.visible: prompt.queue_free())
		add_child(prompt)
		prompt.popup_centered(Vector2i(410,120))
		return
	commit_preview()

func commit_preview():
	if result.is_empty() or result.added+result.updated==0 and road_candidates.is_empty():
		return
	if Doc.revision(ui.plan)!=revision:
		notice.text = "方案已变化，请重新打开导入预览"
		return
	if ui._replace_plan(result.plan,"地图导入 · "+import_mode.get_item_text(import_mode.selected)):
		hide()
	else:
		notice.text = ui.status_label.text

func _draw_map(canvas:Control):
	if canvas==overlay and src.rows.is_empty():
		return
	var size2 := canvas.size
	canvas.draw_rect(Rect2(Vector2.ZERO,size2),Color("13242c"))
	if not land_only and src.rows.is_empty() and src.zones.is_empty() and road_candidates.is_empty() and not photo.texture:
		canvas.draw_string(ThemeDB.fallback_font,Vector2(30,60),"选择地图文件，预览建筑轮廓",HORIZONTAL_ALIGNMENT_LEFT,-1,17,Color("b3c9d2"))
		return
	var k := maxf(.001,minf((size2.x-48)/maxf(bounds.size.x,1),(size2.y-70)/maxf(bounds.size.y,1)))
	if canvas==preview:
		k *= zoom
	var o := size2*.5-bounds.get_center()*k
	if canvas==preview:
		o += pan
		offset = o
		factor = k
	photo.draw(canvas,Transform2D(Vector2(k,0),Vector2(0,k),o))
	var tf := Transform2D(Vector2(k,0),Vector2(0,k),o)
	if land_only:
		for building in ui.plan.footprints:
			var outline: PackedVector2Array = tf*building.normalized_polygon()
			if outline.size()<3: continue
			outline.append(outline[0])
			canvas.draw_polyline(outline,Color("88b0c0"),1.5,true)
	for zone in src.zones+Source.rings(ui.plan.map_data,"growth"):
		canvas.draw_colored_polygon(tf*zone,Color("529c772f"))
	for zone in src.excluded+Source.rings(ui.plan.map_data,"reserved"):
		canvas.draw_colored_polygon(tf*zone,Color("d763484a"))
	for row in src.rows:
		var poly := PackedVector2Array()
		for p in row.poly:
			poly.append(o+p*k)
		var f = src.footprint(row,sample.selected)
		var valid:bool = f!=null and f.validation_errors().is_empty() and (f.is_fused() or src.shell_fits(f))
		var tone := Color("6adeca") if row.selected else Color("71818c")
		var inferred:bool = result.get("compact",{}).has(row.key)
		if row.get("estimate",false) or inferred:
			tone = Color("ffbb69") if row.selected else Color("b09163")
		if not valid:
			tone = Color("ffb070")
		canvas.draw_colored_polygon(poly,Color(tone,.37 if row.selected else .1))
		for ring in row.holes:
			var yard := PackedVector2Array()
			for p in ring:
				yard.append(o+p*k)
			canvas.draw_colored_polygon(yard,Color("13242c"))
		poly.append(poly[0])
		canvas.draw_polyline(poly,tone,1.6,true)
		if canvas==preview:
			var rect := Rect2(poly[0],Vector2.ZERO)
			for v in poly:
				rect = rect.expand(v)
			if inferred:
				canvas.draw_circle(rect.get_center(),3.,tone)
			if rect.size.x>82 and rect.size.y>40:
				var caption:String = ("  %dF" % f.floors if valid else " 待核对") if row.selected else " 排除"
				if inferred: caption = "  估 %dF" % result.compact[row.key]
				canvas.draw_string(ThemeDB.fallback_font,rect.position+Vector2(8,23),row.label+caption,HORIZONTAL_ALIGNMENT_LEFT,rect.size.x-12,15,Color.WHITE)
	if canvas==preview: photo.draw_handles(canvas,tf)
	region.draw(canvas,Transform2D(Vector2(k,0),Vector2(0,k),o))
	canvas.draw_string(ThemeDB.fallback_font,Vector2(14,24),"N ↑   ·   %.1f × %.1f m" % [bounds.size.x,bounds.size.y],HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("bcdbda"))

func _input_map(event:InputEvent):
	if photo.input(event) or region.input(event):
		return
	if event is InputEventMouseMotion and event.button_mask&MOUSE_BUTTON_MASK_RIGHT:
		pan += event.relative
		preview.queue_redraw()
	if not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		var z := clampf(zoom*(1.2 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1/1.2),.2,100)
		var anchor:Vector2 = event.position-preview.size*.5
		pan = anchor-(anchor-pan)*z/zoom
		zoom = z
		preview.queue_redraw()
	elif event.button_index==MOUSE_BUTTON_LEFT:
		for i in range(src.rows.size()-1,-1,-1):
			var row:Dictionary = src.rows[i]
			if Geometry2D.is_point_in_polygon((event.position-offset)/factor,row.poly):
				row.selected = not row.selected
				refresh()
				return
