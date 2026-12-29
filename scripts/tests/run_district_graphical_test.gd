extends SceneTree
var ui
var count := 0
var failed := 0
var tmp := "user://district_ui_%d" % OS.get_process_id()

func check(ok: bool, label: String):
	count += 1
	if not ok:
		printerr("FAIL ",label)
		failed += 1

func _initialize():
	call_deferred("run")

func settle():
	for i in 4:
		await process_frame
	RenderingServer.force_draw(true)

func snap(key: String):
	await settle()
	var img := root.get_texture().get_image()
	check(img.save_jpg("res://reports/district/"+key+".jpg",.93)==OK,"capture "+key)

func click(at: Vector2):
	var motion := InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	root.push_input(motion,true)
	# A native mouse move delivered between synthetic down and up can cancel
	# the button press. Dispatch both to the same viewport in one frame.
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.global_position = at
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event,true)
	await settle()

func press(title: String):
	await click(ui.controls[title].get_global_rect().get_center())

func run():
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tmp))
	ui = load("res://scenes/district_draft.tscn").instantiate()
	ui.project_path = tmp+"/district.json"
	ui.batch_path = tmp+"/batch.json"
	ui.proposal_path = tmp+"/offer.json"
	root.add_child(ui)
	await snap("waste")
	await press("俯视  T")
	var stage = ui.stage
	var aim: Vector2 = stage.camera.unproject_position(stage.bounds.B2.get_center())
	await click(stage.global_position+aim)
	check(ui.selected=="B2","viewport picking")
	await press("锁定")
	await press("换一组")
	check(ui.d.state.lots.B2.locked and ui.d.state.lots.B2.seed==317 and ui.d.state.seed==318,"protect manual edits")
	await press("撤销")
	await press("撤销")
	check(ui.d.state.seed==317 and not ui.d.state.lots.B2.locked,"undo inputs")
	await press("A2")
	await press("保存草案")
	check(FileAccess.file_exists(ui.project_path),"save")
	await press("局部再生")
	check(ui.build.rebuilt==["A2"],"reroll")
	await press("读取")
	check(ui.d.state.lots.A2.seed==317,"open")
	var draft := {"base":ui.saved,"commands":[{"op":"layer","field":"trees","value":true}]}
	PCGAtomicStore.new().save(ui.proposal_path,JSON.stringify(draft))
	await press("审阅 AI 提案")
	check(ui.confirm.visible and not ui.d.state.layers.trees,"review before applying")
	ui.confirm.confirmed.emit()
	ui.confirm.hide()
	await settle()
	check(ui.d.state.layers.trees,"apply offer")
	await press("聚焦  G")
	await settle()
	await press("墙面 UV")
	check(ui.build.entries.A2.root.get_node("OuterWalls").material_override==stage.checker,"UV")
	await snap("wall_uv")
	await press("墙面 UV")
	await press("室内划线   /   住宅 · 楼梯与通道")
	var editor = ui.routes
	check(editor.visible,"open interior")
	editor.program.item_selected.emit(2)
	for kind in ["stairs","halls"]:
		editor._mode(kind)
		var z := -9 if kind=="stairs" else -12
		var a: Vector2 = editor.project(Vector2(-10,z))
		var b: Vector2 = editor.project(Vector2(-5,z))
		for down in [true,false]:
			var event := InputEventMouseButton.new()
			event.position = a if down else b
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = down
			editor.canvas.gui_input.emit(event)
	await settle()
	check(editor.section.interior_design.halls.size()==1 and editor.section.interior_design.stairs.size()==4,"two lines "+editor.status.text)
	editor.get_texture().get_image().save_jpg("res://reports/district/interior.jpg",.94)
	editor.confirmed.emit()
	editor.hide()
	await settle()
	check(ui.d.state.lots.A2.interior.use=="office" and ui.d.state.lots.A2.interior.halls.size()==1,"office geometry")
	await press("室内剖视")
	await snap("section")
	await press("室内剖视")
	await press("撤销")
	await press("聚焦  G")
	await press("资产预测")
	await press("导出需求与 L0 草案")
	check(FileAccess.file_exists(ui.batch_path),"export")
	await snap("demand")
	await press("道路图纸")
	await press("环路")
	check(ui.d.state.road.kind=="ring","ring "+ui.feedback.text)
	await snap("ring")
	await press("弯路")
	check(ui.d.state.road.kind=="arc","arc "+ui.feedback.text)
	for key in ["bridge","trees","bins","stops"]:
		var button: Button = ui.sidebar.find_child(key,true,false)
		button.pressed.emit()
		await settle()
	check(stage.infra.deck_root.get_child_count()>0 and stage.infra.furniture.get_child_count()>0,"independent layers")
	await snap("arc")
	var received := []
	ui.submitted.connect(func(plan): received.append(plan))
	await press("载入建筑工作台")
	check(received.size()==1 and received[0].footprints.size()==8 and received[0].site.layers.bridge,"handoff")
	var sheet := Image.create(640,400,false,Image.FORMAT_RGB8)
	sheet.fill(Color.WHITE)
	sheet.fill_rect(Rect2i(70,50,100,90),Color.BLACK)
	sheet.fill_rect(Rect2i(265,55,160,90),Color.BLACK)
	sheet.fill_rect(Rect2i(200,225,80,110),Color.BLACK)
	sheet.fill_rect(Rect2i(455,205,110,100),Color.BLACK)
	sheet.save_png(tmp+"/sample.png")
	ui.open_trace(tmp+"/sample.png")
	ui.paper_width.value = 64
	await settle()
	check(ui.trace.boxes.size()==4,"auto four islands")
	ui.trace_dialog.get_ok_button().pressed.emit()
	await create_timer(.35).timeout
	await settle()
	check(ui.build.entries.size()==4 and ui.d.state.road.kind=="plan","plan import "+ui.feedback.text)
	await snap("plan")
	check(not ui.trace_dialog.visible and ui.d.history.undo_redo.has_undo(),"modal released")
	await press("撤销")
	check(ui.d.state.road.kind=="arc","plan undo")
	root.size = Vector2i(1024,680)
	await settle()
	await press("样本边界")
	await press("俯视  T")
	await snap("limits")
	check(ui.scroll.get_global_rect().end.x<=root.size.x and ui.scroll.get_v_scroll_bar().visible,"small screen")
	ui.free()
	for file in DirAccess.get_files_at(tmp):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp.path_join(file)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	print("DISTRICT_GUI_CHECKS: ",count," failed: ",failed)
	quit(1 if failed else 0)
