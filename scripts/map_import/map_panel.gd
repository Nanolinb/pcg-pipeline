extends ConfirmationDialog
const Source = preload("res://scripts/map_import/map_source.gd")
const Doc = preload("res://scripts/building/plan_document.gd")
var photo := preload("res://scripts/map_import/map_image.gd").new()
var region := preload("res://scripts/map_import/map_range.gd").new()
var raw = {}
var src := Source.new()
var ui
var revision := ""
var result := {}
var import_mode := OptionButton.new()
var policy := OptionButton.new()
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

func open(editor):
	ui = editor
	title = "导入地图   /   建筑岛预览"
	dialog_hide_on_ok = false
	transient = true
	exclusive = true
	get_cancel_button().text = "取消"
	get_ok_button().text = "应用到顶视图"
	get_ok_button().disabled = true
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
	query.hide()
	button("本地地图 / 图片 …",pick)
	sidebar.add_child(photo)
	photo.setup(self)
	if FileAccess.file_exists(photo.DRAFT):
		button("继续上次图片草稿",photo.restore)
	button("试用工业街区示例",func():
		import_mode.select(1)
		load_data(JSON.parse_string(FileAccess.get_file_as_string("res://assets/map_samples/factory.geojson")),"示例 · 机库 / 办公 / 车间 / 住宅"))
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
	sample.item_selected.connect(func(_i): grow(false))
	for title_text in ["建议后逐栋确认","仅指定生长区","自动补全未知区"]:
		policy.add_item(title_text)
	policy.select(clampi(ui.plan.map_data.get("policy",0),0,2))
	sidebar.add_child(policy)
	policy.item_selected.connect(func(_i): grow(false))
	notice.add_theme_color_override("font_color",Color("8ee9d0"))
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sidebar.add_child(notice)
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
	popup_centered_clamped(Vector2i(950,610))

func button(label:String,cb:Callable):
	var b := Button.new()
	b.text = label
	sidebar.add_child(b)
	b.pressed.connect(cb)

func pick():
	var picker := FileDialog.new()
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.filters = PackedStringArray(["*.geojson,*.json,*.jpg,*.jpeg,*.png,*.webp ; 地图或图片"])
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
	raw = data
	filename.text = tag
	var issue := src.parse(data,ui.plan.map_data.get("origin",[]),tag)
	region.reset(data)
	src.populate(ui.plan,sample.selected,policy.selected,false)
	for row in src.rows:
		if row.get("estimate",false): continue
		row.label = str(row.props.get("name",row.key)).left(18)
	fit()
	if issue!="":
		result.clear()
		notice.text = issue
		issues.text = ""
		get_ok_button().disabled = true
		return
	refresh()

func grow(manual:bool):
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
	result.plan.map_data.policy = policy.selected
	notice.text = "新增 %d · 更新 %d · 提示 %d\n确认后共 %d 栋" % [result.added,result.updated,result.issues.size(),result.plan.footprints.size()]
	issues.text = "点击建筑选取或排除，滚轮缩放，右键平移。连续圈选可合并，Shift 排除。\n\n"+"\n".join(result.issues)
	get_ok_button().disabled = result.added+result.updated==0
	preview.queue_redraw()
	overlay.queue_redraw()

func apply():
	if result.is_empty() or result.added+result.updated==0:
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
	if src.rows.is_empty():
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
	for row in src.rows:
		var poly := PackedVector2Array()
		for p in row.poly:
			poly.append(o+p*k)
		var f = src.footprint(row,sample.selected)
		var valid:bool = f!=null and f.validation_errors().is_empty()
		var tone := Color("6adeca") if row.selected else Color("71818c")
		if row.get("estimate",false):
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
			if rect.size.x>82 and rect.size.y>40:
				var caption:String = ("  %dF" % f.floors if valid else " 待核对") if row.selected else " 排除"
				canvas.draw_string(ThemeDB.fallback_font,rect.position+Vector2(8,23),row.label+caption,HORIZONTAL_ALIGNMENT_LEFT,rect.size.x-12,15,Color.WHITE)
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
