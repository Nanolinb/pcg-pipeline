extends RefCounted

const Editor = preload("res://scripts/modules/road/road_editor.gd")
const RoadPanel = preload("res://scripts/modules/road/road_panel.gd")

static func road(id := &"road_saved") -> PCGGroundRoad:
	var value := PCGGroundRoad.new()
	value.id = id
	value.points = PackedVector2Array([Vector2(-5,0),Vector2(5,0)])
	value.heights = PackedFloat32Array([0.,1.])
	value.width = 6.
	return value

static func expect(report: Dictionary,condition: bool,label: String) -> void:
	report.checks += 1
	if not condition:
		report.failures.append(label)

static func run() -> Dictionary:
	var report := {"checks":0,"failures":[]}
	var editor := Editor.new()
	var panel := RoadPanel.new()
	panel.setup(editor,{"next_road_id":&"road_new"})
	expect(report,panel.kind_option.item_count==4 and panel.policy.item_count==3,"public controls initialized")
	expect(report,panel.apply_button.disabled and not panel.finish_button.visible,"initial panel has no applicable draft")
	var events := {"preview":0,"apply":0,"delete":0,"cancel":0,"road":null,"policy":"","deleted":&""}
	panel.road_preview_requested.connect(func(value: PCGGroundRoad,selected_policy: String): events.preview += 1; events.road = value; events.policy = selected_policy)
	panel.road_apply_requested.connect(func(value: PCGGroundRoad,selected_policy: String): events.apply += 1; events.road = value; events.policy = selected_policy)
	panel.road_delete_requested.connect(func(id: StringName): events.delete += 1; events.deleted = id)
	panel.edit_canceled.connect(func(): events.cancel += 1)
	panel.start_button.pressed.emit()
	expect(report,editor.current()!=null and editor.current().id==&"road_new" and editor.is_new(),"start creates new stable id")
	expect(report,panel.finish_button.visible and panel.road_list.disabled,"drawing controls enabled")
	editor.add_node(Vector2(-4,0),0.)
	editor.add_node(Vector2(4,0),0.)
	panel.finish_button.pressed.emit()
	expect(report,events.preview==1 and events.road.points.size()==2,"finish requests preview")
	expect(report,panel.apply_button.disabled,"preview request alone does not enable apply")
	panel.show_preview({"moves":{},"conflicts":[]})
	expect(report,not panel.apply_button.disabled and panel.apply_button.text=="创建道路","successful preview enables create")
	panel.apply_button.pressed.emit()
	expect(report,events.apply==1 and events.road.id==&"road_new" and events.policy=="protect","apply emits draft and policy")
	panel.show_preview({"moves":{},"conflicts":[{"building":&"road_new","reason":"无效道路"}]})
	expect(report,panel.apply_button.disabled and panel.status.text.contains("无效道路"),"conflict disables apply and reports reason")
	panel.show_preview({"moves":{},"conflicts":[]})
	panel.width_spin.value = 8.
	panel.width_spin.value_changed.emit(8.)
	expect(report,editor.current().width==8.,"width input edits draft")
	expect(report,panel.apply_button.disabled,"width edit invalidates previous preview")
	var saved := road()
	panel.show_roads([saved])
	expect(report,panel.road_list.item_count==2 and panel.road_list.get_item_metadata(1)==saved,"saved road list metadata")
	panel.road_list.item_selected.emit(1)
	expect(report,not editor.is_new() and editor.current().id==saved.id,"select saved road starts second edit")
	expect(report,panel.apply_button.text=="更新道路" and panel.delete_button.visible,"existing road update and delete labels")
	panel.show_preview({"moves":{&"house":Vector2(0,3)},"conflicts":[]})
	expect(report,not panel.apply_button.disabled and panel.status.text.contains("1 栋"),"impact preview enables update")
	panel.select_node(1)
	expect(report,panel.road_node_tools.visible and is_equal_approx(panel.node_height_spin.value,1.),"selected node height displayed")
	panel.node_height_spin.value = 7.5
	panel.node_height_spin.value_changed.emit(7.5)
	expect(report,is_equal_approx(editor.current().point_height(1),7.5),"node height input edits draft")
	panel.delete_button.pressed.emit()
	expect(report,events.delete==1 and events.deleted==saved.id,"delete emits stable road id")
	panel.cancel_button.pressed.emit()
	expect(report,events.cancel==1 and editor.current()==null and panel.status.text.is_empty(),"cancel clears draft, status and emits signal")
	panel.free()
	return report
