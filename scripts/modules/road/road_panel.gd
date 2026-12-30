extends VBoxContainer

signal road_preview_requested(road: PCGGroundRoad,policy: String)
signal road_apply_requested(road: PCGGroundRoad,policy: String)
signal road_delete_requested(road_id: StringName)
signal edit_canceled

var kind_option := OptionButton.new()
var width_spin := SpinBox.new()
var height_spin := SpinBox.new()
var node_height_spin := SpinBox.new()
var road_list := OptionButton.new()
var policy := OptionButton.new()
var status := Label.new()
var start_button := Button.new()
var finish_button := Button.new()
var cancel_button := Button.new()
var delete_button := Button.new()
var apply_button := Button.new()
var road_node_tools := VBoxContainer.new()
var preview_button := Button.new()
var editor: RefCounted
var preview_result := {}
var selected_node := -1
var host_state := {}
var _drawing := false
var _refreshing := false

func setup(value: RefCounted,state := {},tools: VBoxContainer = null) -> void:
	if tools==null: tools = self
	editor = value
	host_state = state
	editor.preview_changed.connect(_on_draft_changed)
	editor.preview_canceled.connect(refresh)
	for pair in [["地面道路","ground"],["服务道路","service"],["步行道路","pedestrian"],["高架道路","elevated"]]:
		kind_option.add_item(pair[0])
		kind_option.set_item_metadata(kind_option.item_count-1,pair[1])
	kind_option.item_selected.connect(_on_kind_changed)
	add_child(kind_option)
	width_spin.min_value = 2.; width_spin.max_value = 32.; width_spin.step = .5; width_spin.value = 6.
	_spin_row("道路宽度（米）",width_spin,_on_width_changed)
	height_spin.min_value = -20.; height_spin.max_value = 200.; height_spin.step = .1
	_spin_row("新节点标高（米）",height_spin,func(_value): pass)
	for pair in [["保护已有建筑","protect"],["相交建筑退让","retreat"],["重排可移动建筑","replan"]]:
		policy.add_item(pair[0])
		policy.set_item_metadata(policy.item_count-1,pair[1])
	policy.item_selected.connect(func(_index): _preview())
	add_child(policy)
	_add_heading("节点属性",road_node_tools)
	node_height_spin.min_value = -20.; node_height_spin.max_value = 200.; node_height_spin.step = .1
	_spin_row("节点标高（米）",node_height_spin,_on_node_height_changed,road_node_tools)
	var delete_node := Button.new()
	delete_node.text = "删除选中节点"
	delete_node.pressed.connect(delete_selected_node)
	road_node_tools.add_child(delete_node)
	add_child(road_node_tools)
	start_button.text = "绘制道路"
	start_button.pressed.connect(_start)
	tools.add_child(start_button)
	finish_button.text = "完成绘制并预览"
	finish_button.pressed.connect(_finish)
	tools.add_child(finish_button)
	cancel_button.text = "取消编辑  Esc"
	cancel_button.pressed.connect(_cancel)
	tools.add_child(cancel_button)
	_add_heading("已有道路",tools)
	road_list.item_selected.connect(_on_road_selected)
	road_list.fit_to_longest_item = false
	tools.add_child(road_list)
	delete_button.text = "删除整条道路"
	delete_button.pressed.connect(_delete_road)
	tools.add_child(delete_button)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color",Color("9fc4ce"))
	add_child(status)
	preview_button.text = "预览道路影响"
	preview_button.pressed.connect(_preview)
	add_child(preview_button)
	apply_button.text = "应用道路"
	apply_button.pressed.connect(_apply)
	add_child(apply_button)
	if host_state.has("roads"): show_roads(host_state.roads)
	refresh()

func show_roads(roads: Array) -> void:
	_refreshing = true
	road_list.clear()
	road_list.add_item("选择已有道路")
	for road in roads:
		var kind := String(road.kind)
		for i in kind_option.item_count:
			if kind_option.get_item_metadata(i)==road.kind:
				kind = kind_option.get_item_text(i)
				break
		road_list.add_item("%s · %s · %.1fm" % [road.id,kind,road.width])
		road_list.set_item_metadata(road_list.item_count-1,road)
	var current: PCGGroundRoad = editor.current()
	if current!=null:
		for index in roads.size():
			if roads[index].id==current.id:
				road_list.select(index+1)
				break
	_refreshing = false
	refresh()

func show_preview(result: Dictionary) -> void:
	preview_result = result.duplicate(true)
	var conflicts: Array = result.get("conflicts",[])
	var moves: Dictionary = result.get("moves",{})
	status.text = "预览：%d 栋退让 / 重排 · %d 项冲突" % [moves.size(),conflicts.size()]
	if not conflicts.is_empty():
		status.text += "\n%s：%s" % [conflicts[0].building,conflicts[0].reason]
	elif moves.is_empty():
		status.text += " 道路不占压建筑。"
	refresh()

func refresh(_unused: Variant = null) -> void:
	if _refreshing: return
	_refreshing = true
	var current: PCGGroundRoad = editor.current()
	start_button.disabled = current!=null or _drawing
	finish_button.visible = _drawing
	cancel_button.visible = current!=null or _drawing
	road_list.disabled = current!=null or _drawing
	delete_button.visible = current!=null and not _drawing and not editor.is_new()
	apply_button.disabled = _drawing or current==null or not preview_result.get("ok",true) or not preview_result.has("moves") or not preview_result.has("conflicts") or not preview_result.conflicts.is_empty()
	apply_button.text = "更新道路" if current!=null and not editor.is_new() else "创建道路"
	cancel_button.text = "结束编辑  Esc" if current!=null and not editor.is_new() else "取消编辑  Esc"
	road_node_tools.visible = selected_node>=0
	if current!=null:
		width_spin.set_value_no_signal(current.width)
		for index in kind_option.item_count:
			if kind_option.get_item_metadata(index)==current.kind:
				kind_option.select(index)
				break
		if selected_node>=0 and selected_node<current.points.size():
			node_height_spin.set_value_no_signal(current.point_height(selected_node))
	_refreshing = false

func _on_draft_changed(_road: PCGGroundRoad) -> void:
	preview_result = {}
	refresh()

func select_node(index: int) -> void:
	selected_node = index
	refresh()

func is_drawing() -> bool:
	return _drawing

func reset() -> void:
	_drawing = false
	selected_node = -1
	preview_result.clear()
	if editor.current()!=null: editor.cancel()
	if road_list.item_count>0: road_list.select(0)
	status.text = ""
	refresh()

func _start() -> void:
	var road := PCGGroundRoad.new()
	road.id = StringName(host_state.get("next_road_id","road_1"))
	road.points = PackedVector2Array()
	road.heights = PackedFloat32Array()
	road.width = width_spin.value
	road.kind = kind_option.get_item_metadata(maxi(0,kind_option.selected))
	road.elevation = height_spin.value
	editor.start_new(road)
	_drawing = true
	preview_result = {}
	status.text = "在主视图点击放置至少两个道路节点。"
	refresh()

func _finish() -> void:
	if not editor.finish().ok:
		status.text = editor.finish().error
		return
	_drawing = false
	_preview()

func _preview() -> void:
	if not _drawing and editor.current()!=null:
		road_preview_requested.emit(editor.current(),policy.get_item_metadata(maxi(0,policy.selected)))

func _apply() -> void:
	if editor.current()!=null:
		road_apply_requested.emit(editor.current(),policy.get_item_metadata(maxi(0,policy.selected)))

func _cancel() -> void:
	reset()
	edit_canceled.emit()

func _delete_road() -> void:
	if editor.current()!=null:
		road_delete_requested.emit(editor.current().id)

func _on_road_selected(index: int) -> void:
	if _refreshing: return
	if index<=0:
		_cancel()
		return
	_drawing = false
	selected_node = -1
	var saved: PCGGroundRoad = road_list.get_item_metadata(index)
	height_spin.set_value_no_signal(saved.elevation)
	editor.edit_existing(saved)
	preview_result = {}
	_preview()

func _on_width_changed(value: float) -> void:
	if _refreshing or editor.current()==null: return
	editor.set_width(value)
	preview_result = {}
	_preview()

func _on_kind_changed(index: int) -> void:
	if _refreshing: return
	var kind: String = kind_option.get_item_metadata(index)
	if kind=="elevated" and height_spin.value<1.:
		height_spin.value = 6.
	var current: PCGGroundRoad = editor.current()
	if current==null: return
	if kind=="elevated":
		current.ensure_heights()
		if Array(current.heights).all(func(h): return h<1.):
			for i in current.points.size(): editor.set_node_height(i,height_spin.value)
	editor.set_kind(kind)
	_preview()

func _on_node_height_changed(value: float) -> void:
	if _refreshing or editor.current()==null or selected_node<0: return
	editor.set_node_height(selected_node,value)
	_preview()

func delete_selected_node() -> void:
	if editor.current()!=null and selected_node>=0:
		var error: String = editor.delete_node(selected_node)
		if error!="":
			status.text = error
			return
		selected_node = -1
		_preview()

func _spin_row(label_text: String,spin: SpinBox,callback: Callable,parent: VBoxContainer = self) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = label_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	spin.value_changed.connect(callback)
	row.add_child(spin)
	parent.add_child(row)

func _add_heading(text: String,parent: VBoxContainer) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size",19)
	parent.add_child(label)
