extends SceneTree

const Doc = preload("res://scripts/building/plan_document.gd")
const MapPanel = preload("res://scripts/map_import/map_panel.gd")
var ui
var failed := 0
var count := 0

func _initialize():
	call_deferred("run")

func check(value: bool, label: String):
	count += 1
	if not value:
		failed += 1
		push_error("WORKBENCH_MENU: "+label)

func click(button: Button):
	await process_frame
	# Headless has no native secondary window to dispatch OS pointer events.
	if button.get_viewport()!=root and DisplayServer.get_name()=="headless":
		button.pressed.emit()
		await process_frame
		return
	var p := button.get_global_rect().get_center()
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = p
		event.global_position = p
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		if button.get_viewport() == root: root.push_input(event,true)
		else: button.get_viewport().push_input(event,true)
		await process_frame
	await process_frame

func detail_editor(first: String):
	var entry := ui.plan_editor.get_node_or_null("OpenDetailEditor") as Button
	check(entry != null and entry.is_visible_in_tree(),"detail editor shortcut on small plan")
	if entry == null: return
	check(ui.plan_editor.get_global_rect().encloses(entry.get_global_rect()),"shortcut fits inside plan")
	await click(entry)
	check(ui.detail_window != null and ui.detail_window.visible,"shortcut opens window")
	if ui.detail_window == null: return
	var window: Window = ui.detail_window
	check(ui.detail_plan_editor.plan == ui.plan and ui.detail_plan_editor.selected_id == ui.selected_id,"shared plan and selection")
	check(ui.detail_skybridge_tab_button.get_global_rect().end.y <= ui.detail_plan_editor.get_global_rect().position.y,"mode tabs above canvas")
	if DisplayServer.get_name()!="headless" and OS.has_environment("PCG_MENU_SHOTS"):
		await RenderingServer.frame_post_draw
		window.get_texture().get_image().save_png(OS.get_environment("PCG_MENU_SHOTS").path_join("detail.png"))
	await click(ui.detail_skybridge_tab_button)
	check(ui.menu.current=="bridge","detail window switches main editor to bridge")
	await click(ui.detail_footprint_tab_button)
	check(ui.menu.current=="building","detail window switches back to building")
	var previous: float = ui.detail_seed_spin.value
	ui.detail_seed_spin.value = previous+1
	check(ui.seed_spin.value==previous+1 and Doc.revision(ui.plan)!=first,"detail edits update main window")
	ui.undo_redo.undo()
	check(ui.detail_seed_spin.value==previous and Doc.revision(ui.plan)==first,"shared undo")
	window.close_requested.emit()
	check(not window.visible,"close hides editor")
	await click(ui.title_panel.find_child("放大顶视图",true,false))
	check(ui.detail_window==window and window.visible,"toolbar reopens same editor")
	window.close_requested.emit()

func run():
	root.size = Vector2i(1440,900)
	ui = load("res://scenes/building_workbench.tscn").instantiate()
	root.add_child(ui)
	await process_frame
	await process_frame
	var plan_rect: Rect2 = ui.plan_editor.get_global_rect()
	var nav_rect: Rect2 = ui.menu.get_global_rect()
	var first := Doc.revision(ui.plan)
	check(ui.menu.buttons.size()==8 and ui.menu.columns==4,"fixed 2 x 4 categories")
	for key in ["building","interior","facade","roof","road","bridge","map","land"]:
		await click(ui.menu.buttons[key])
		check(ui.menu.current==key and ui.menu.buttons[key].button_pressed,"category "+key)
		check(ui.menu.pages.values().filter(func(page): return page.is_visible_in_tree()).size()==1,"only one visible page")
		check(ui.menu.get_global_rect()==nav_rect and ui.plan_editor.get_global_rect()==plan_rect,"fixed plan "+key)
		check(ui.road_width_spin.is_visible_in_tree()==(key=="road"),"road inspector "+key)
		check(ui.tension_spin.is_visible_in_tree()==(key=="bridge"),"bridge inspector "+key)
		check(ui.floor_tools.is_visible_in_tree()==(key=="interior"),"floor editor "+key)
		check(ui.menu.pages[key].size.x<=ui.tool_scroll.size.x+1,"no clipping "+key)
		if DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
			var folder := OS.get_environment("PCG_MENU_SHOTS") if OS.has_environment("PCG_MENU_SHOTS") else "user://"
			root.get_texture().get_image().save_png(folder.path_join("menu-"+key+".png"))
	check(Doc.revision(ui.plan)==first,"navigation does not edit the plan")
	await click(ui.menu.buttons.facade)
	await click(ui.menu.pages.facade.get_node("EditWindowDecorations"))
	check(ui.decoration_panel.is_visible_in_tree(),"facade has editable decoration panel")
	var ac = ui.decoration_panel.get_node("air_conditioner_basic")
	check(ui.menu.inspector.get_global_rect().encloses(ac.get_global_rect()),"AC row in view")
	var probability := ac.get_child(2) as SpinBox
	probability.value = 37
	await process_frame
	check(is_equal_approx(ui.decoration_panel.get_node("air_conditioner_basic").get_child(2).value,37.),"AC probability applied")
	ui.undo_redo.undo()
	check(Doc.revision(ui.plan)==first,"undo AC probability")
	await click(ui.menu.buttons.building)
	check(ui.decoration_panel.is_visible_in_tree(),"keep existing building entry")
	await detail_editor(first)
	await click(ui.menu.buttons.road)
	await click(ui.road_start)
	check(ui.road_drawing and ui.menu.current=="road","draw without switching tools")
	await click(ui.plan_editor.get_node("OpenDetailEditor"))
	check(ui.road_drawing and ui.menu.current=="road" and not ui.detail_window.visible,"shortcut preserves road draft")
	await click(ui.menu.buttons.roof)
	check(ui.road_drawing and ui.menu.current=="road" and ui.plan_editor.road_draft.is_empty(),"UI clicks cannot add road points or discard draft")
	await click(ui.road_cancel)
	check(not ui.road_drawing and Doc.revision(ui.plan)==first,"cancel restores plan")
	await click(ui.menu.buttons.facade)
	ui._begin_attachment_placement("gate_industrial")
	await click(ui.menu.buttons.land)
	check(ui.attachment_place_component.is_empty(),"switch cancels placement")
	for entry in ["growth","reserved","policy"]:
		var panel := MapPanel.new()
		ui.add_child(panel)
		panel.open(ui,entry)
		await process_frame
		await process_frame
		check(panel.land_only and panel.region.tool.selected==(6 if entry=="reserved" else 5),"land tool "+entry)
		if entry=="policy":
			panel.policy.select(1)
		else:
			for down in [true,false]:
				var event := InputEventMouseButton.new()
				event.button_index = MOUSE_BUTTON_LEFT
				event.pressed = down
				event.position = Vector2(60,60) if down else Vector2(110,105)
				panel._input_map(event)
		panel.save_ranges()
		await process_frame
		check(ui.plan.map_data.get("policy")==1 if entry=="policy" else ui.plan.map_data.get(entry,[]).size()==1,"saved "+entry)
	var path := "user://menu-test-%d.json" % OS.get_process_id()
	check(Doc.save(ui.plan,ui.catalog,path)=="","save")
	var restored := Doc.read(ui.catalog,path)
	check(restored.error=="" and Doc.revision(restored.plan)==Doc.revision(ui.plan),"reopen")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await click(ui.title_panel.find_child("撤销",true,false))
	check(ui.plan.map_data.policy!=1,"toolbar undo")
	await click(ui.title_panel.find_child("重做",true,false))
	check(ui.plan.map_data.policy==1,"toolbar redo")
	for i in 3: ui.undo_redo.undo()
	check(Doc.revision(ui.plan)==first,"undo independent land edits")
	await click(ui.menu.buttons.roof)
	for button in ui.menu.pages.roof.get_children():
		if button is Button:
			await click(button)
			var dialog = ui.get_child(-1)
			check(dialog is ConfirmationDialog and dialog.visible,"roof shortcut "+button.text)
			if dialog is ConfirmationDialog: dialog.hide()
			await process_frame
	ui.free()
	await process_frame
	print("WORKBENCH_MENU: ","PASS" if failed==0 else "FAIL"," checks=",count," failed=",failed," path=",OS.get_user_data_dir())
	quit(0 if failed==0 else 1)
