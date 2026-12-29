extends Window

const Doc = preload("res://scripts/building/plan_document.gd")
var editor
var batch: Dictionary
var table := Tree.new()
var scope := OptionButton.new()
var family := OptionButton.new()
var brief := LineEdit.new()
var generated := Label.new()
var summary := Label.new()
var info := Label.new()
var options := OptionButton.new()
var confirm := ConfirmationDialog.new()
var action: Callable
var selected := -1

func _button(parent: Control,title_text: String,callback: Callable) -> Button:
	var button := Button.new()
	button.text = title_text
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",8)
	parent.add_child(row)
	return row

func _ready():
	title = "建筑方案   /   资产需求与版本"
	min_size = Vector2i(860,530)
	size = Vector2i(990,660)
	exclusive = true
	transient = true
	close_requested.connect(queue_free)
	var box := VBoxContainer.new()
	add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT,Control.PRESET_MODE_MINSIZE,20)
	box.add_theme_constant_override("separation",12)
	var top := _row(box)
	top.add_child(summary)
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.add_theme_font_size_override("font_size",19)
	summary.add_theme_color_override("font_color",Color("89e0cc"))
	_button(top,"L0 任务",_production.bind(false))
	_button(top,"L1 验收",_production.bind(true))
	_button(top,"刷新库存",refresh)
	_button(top,"导出需求",_export)
	_button(top,"缺项转 L0 草案",_prepare_tasks)
	generated.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	generated.custom_minimum_size.y = 46
	generated.modulate = Color("adcad5")
	box.add_child(generated)
	var hint := Label.new()
	hint.text = "按楼栋和构件族填写美术要求。更具体的要求优先，已有版本保持固定。"
	box.add_child(hint)
	var line := _row(box)
	for opt in [scope,family]:
		line.add_child(opt)
		opt.item_selected.connect(func(_i): _update_brief())
	scope.add_item("全部楼栋")
	scope.set_item_metadata(0,"*")
	for f in editor.plan.footprints:
		scope.add_item(str(f.id))
		scope.set_item_metadata(scope.item_count-1,String(f.id))
	line.add_child(brief)
	brief.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brief.max_length = 240
	brief.placeholder_text = "输入概念特征、材质、套件和变体要求"
	_button(line,"记录要求",_set_brief)
	_button(line,"恢复继承",func(): brief.text = ""; _set_brief())
	box.add_child(table)
	table.columns = 6
	table.column_titles_visible = true
	table.hide_root = true
	table.select_mode = Tree.SELECT_ROW
	table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for i in 6:
		table.set_column_title(i,["构件族","规格 · mm","实例","美术要求","库存","已固定"][i])
		table.set_column_expand_ratio(i,[4,4,2,6,3,2][i])
	table.item_selected.connect(_select)
	var bottom := _row(box)
	bottom.add_child(options)
	options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(bottom,"预览批量回填",_prepare_binding.bind(false))
	_button(bottom,"恢复本组白盒",_prepare_binding.bind(true))
	box.add_child(info)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size.y = 52
	info.add_theme_color_override("font_color",Color("c3d3de"))
	add_child(confirm)
	confirm.confirmed.connect(func(): action.call())
	refresh()

func refresh():
	editor.assets.scan()
	for building in editor.building_nodes.values():
		editor.assets.display(editor.plan,building,editor.catalog)
	batch = editor.assets.forecast(editor.plan,editor.building_nodes,editor.catalog)
	table.clear()
	options.clear()
	selected = -1
	generated.text = ""
	if batch.error!="":
		summary.text = "统计待刷新"
		info.text = batch.error
		return
	summary.text = "%d 实例   /   %d 规格   /   %d 缺项" % [batch.instances,batch.requirements.size(),batch.drafts.size()]
	const Roof = preload("res://scripts/building/roof.gd")
	var t:Dictionary = batch.procedural
	var areas := PackedStringArray()
	for i in Roof.TYPES.size():
		if t.area_m2.has(Roof.TYPES[i]):
			areas.append("%s %.1f m²" % [Roof.LABELS[i],t.area_m2[Roof.TYPES[i]]])
	generated.text = "程序生成   屋面 %d 区（%s）  ·  楼板 %d 块（含阁楼 %d）  ·  跨翼楼梯 %d 段\n未计入构件需求   %s" % [t.zones,"，".join(areas),t.slabs,t.attic_slabs,t.cross_wing,"、".join(batch.excluded)]
	var root := table.create_item()
	var seen := {}
	var old: Variant = family.get_selected_metadata() if family.selected>=0 else "*"
	family.clear()
	family.add_item("全部构件")
	family.set_item_metadata(0,"*")
	if batch.unavailable or not batch.inactive.is_empty():
		generated.text += "\n保留绑定   资产缺失或规格不符 %d 处（显示白盒）  ·  当前无挂点 %d 处" % [batch.unavailable,batch.inactive.size()]
	generated.tooltip_text = "\n".join(batch.inactive)
	for i in batch.requirements.size():
		var r: Dictionary = batch.requirements[i]
		if not seen.has(r.family):
			seen[r.family] = true
			family.add_item(r.title)
			family.set_item_metadata(family.item_count-1,r.family)
			if r.family==old:
				family.select(family.item_count-1)
		var item := table.create_item(root)
		item.set_metadata(0,i)
		var state := "待制作" if r.task=="" else "有任务"
		if not r.options.is_empty():
			state = "%d 可回填" % r.options.size()
		if r.unavailable:
			state = "%d 处白盒" % r.unavailable
		var values := [r.title,"%d × %d × %d" % r.mm,str(r.slots.size()),r.brief,state,str(r.pinned)]
		for col in 6:
			item.set_text(col,values[col])
			item.set_tooltip_text(col,values[col]+"\n"+" · ".join(r.owners.keys()))
		item.set_custom_color(4,Color("83e0cc") if not r.options.is_empty() and not r.unavailable else Color("f5c17d"))
	_update_brief()
	info.text = "选择一行查看槽位与发布版本。当前支持带窗位挂点的遮阳棚和晾衣架回填。" if batch.notices.is_empty() else str(batch.notices)

func _update_brief():
	brief.text = editor.assets.brief_for(editor.plan,scope.get_selected_metadata(),family.get_selected_metadata())

func _set_brief():
	var key: String = scope.get_selected_metadata()+"/"+family.get_selected_metadata()
	var next: Dictionary = editor.plan.briefs.duplicate()
	if brief.text.strip_edges()=="":
		next.erase(key)
	else:
		next[key] = brief.text.strip_edges()
	editor.set_art("briefs",next)
	refresh()

func _select():
	selected = table.get_selected().get_metadata(0)
	var r: Dictionary = batch.requirements[selected]
	options.clear()
	for pin in r.options:
		options.add_item(pin.asset+"    /    "+pin.version.left(12))
	if r.options.is_empty():
		options.add_item("暂时保留白盒或原绑定")
	var pins := {}
	for slot in r.slots:
		if editor.plan.bindings.has(slot):
			var pin: Dictionary = editor.plan.bindings[slot]
			pins[pin.asset+"@"+pin.version.left(8)] = true
	info.text = "楼栋  %s     ·     任务  %s     ·     固定版本  %s\n%s" % [", ".join(r.owners.keys()),r.task if r.task!="" else "待建",", ".join(pins.keys()) if pins else "无","   ".join(r.slots.slice(0,3))]

func _prepare_binding(clear: bool):
	if selected<0:
		return
	var r: Dictionary = batch.requirements[selected]
	if (not clear and r.options.is_empty()) or (clear and r.pinned==0):
		info.text = "本组没有可执行的版本变化"
		return
	var pin: Variant = null if clear else r.options[options.selected]
	var request := {}
	request[r.key] = pin
	var revision: String = batch.revision
	confirm.title = "确认显示变更"
	confirm.dialog_text = "%s   ·   %s\n共 %d 处，包含 %d 个已固定槽位\n将使用 %s\n白盒、开口与碰撞保持原样，可撤销。" % [r.title,", ".join(r.owners.keys()),r.slots.size(),r.pinned,"原白盒" if clear else pin.asset+" @ "+pin.version.left(12)]
	action = func():
		var result: Dictionary = editor.assets.preview(editor.plan,editor.building_nodes,editor.catalog,revision,request)
		if result.error!="":
			info.text = result.error
			return
		editor.set_art("bindings",result.bindings)
		refresh()
	confirm.popup_centered()

func _export():
	if batch.error!="":
		return
	var issue: String = editor.assets.demand.export_batch(batch,Doc.BATCH)
	info.text = issue if issue!="" else ProjectSettings.globalize_path(Doc.BATCH)

func _prepare_tasks():
	if batch.error!="" or batch.drafts.is_empty():
		return
	confirm.title = "创建缺失任务"
	confirm.dialog_text = "将 %d 种缺失规格写入 L0 任务库。已有任务保持原样。" % batch.drafts.size()
	action = func():
		var drafts: Array = batch.drafts
		refresh()
		if batch.error!="" or drafts!=batch.drafts:
			info.text = "库存已变化，请重新确认"
			return
		var result: Dictionary = editor.assets.demand.handoff(batch,editor.assets.task_dir)
		refresh()
		info.text = result.error if result.error!="" else "已写入 %d 份 L0 草案" % result.count
	confirm.popup_centered()

func _production(acceptance: bool) -> Window:
	var window: Window
	if acceptance:
		window = preload("res://addons/surface_components/asset_standardization_window.gd").new()
	else:
		window = preload("res://addons/surface_components/asset_task_window.gd").new()
	window.transient = true
	window.exclusive = true
	add_child(window)
	if acceptance:
		window.open_standardization(editor.assets.task_dir)
	else:
		window.open_tasks(editor.assets.task_dir)
	if selected>=0 and batch.error=="":
		var task: String = batch.requirements[selected].task
		for i in window.tasks.size():
			if window.tasks[i].task_id==task:
				window.task_option.select(i)
				window.task_option.item_selected.emit(i)
				break
	window.close_requested.connect(func():
		window.queue_free()
		refresh())
	return window
