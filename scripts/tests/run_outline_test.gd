extends SceneTree

const Contour = preload("res://scripts/building/footprint_curve.gd")
const Doc = preload("res://scripts/building/plan_document.gd")
const Layout = preload("res://scripts/building/sample_layout.gd")
var checks := 0
var failures := 0
var ui
var view
var path := "user://outline-%d.json" % Time.get_ticks_usec()

func _initialize():
	call_deferred("run")

func check(ok: bool,label: String):
	checks += 1
	if not ok:
		if failures<12:
			printerr("FAIL ",label)
		failures += 1

func box() -> PCGBuildingFootprint:
	var f := PCGBuildingFootprint.new()
	f.id = &"Studio"
	f.polygon = PackedVector2Array([Vector2(-6,-4),Vector2(6,-4),Vector2(6,4),Vector2(-6,4)])
	return f

func cubic(f: PCGBuildingFootprint,i: int,t: float) -> Vector2:
	var a := f.polygon[i]
	var j := (i+1)%f.polygon.size()
	var b := f.polygon[j]
	return a.bezier_interpolate(a+f.handles[i*2+1],b+f.handles[j*2],b,t)

func geometry():
	for flip in [false,true]:
		for i in 4:
			for t in [.16,.5,.81]:
				var f := box()
				if flip:
					f.polygon.reverse()
				var original := f.normalized_polygon()
				var q := f.polygon[i].lerp(f.polygon[(i+1)%4],t)
				check(Contour.insert(f,i,q)==i+1 and f.normalized_polygon()==original,"linear subdivision")
				check(not Contour.active(f,i+1),"straight by default")
				Contour.toggle(f,i+1)
				check(f.normalized_polygon()==original,"turning on keeps line")
				f.handles[(i+1)*2] += (f.polygon[i]-q).orthogonal()*.35
				var g := f.duplicate(true)
				var hit := cubic(f,i,t)
				check(Contour.insert(g,i,hit)==i+1,"curve subdivision")
				for j in 81:
					var s := j/80.
					var split := cubic(g,i,s/t) if s<t else cubic(g,i+1,(s-t)/(1.-t))
					check(split.distance_to(cubic(f,i,s))<.0001,"cubic preservation")
				check(g.handles.size()==12 and g.validation_errors().is_empty(),"valid curve "+str(g.validation_errors()))
	var legacy := Doc.encode(box())
	check(not legacy.has("handles") and Doc.decode(legacy,PCGBuildingFootprint.new()),"legacy")
	legacy.handles = [[0,0]]
	var bad := PCGBuildingFootprint.new()
	check(Doc.decode(legacy,bad) and not bad.validation_errors().is_empty(),"invalid handle count")
	legacy.handles = [[0,"bad"]]
	check(not Doc.decode(legacy,PCGBuildingFootprint.new()),"invalid handle type")

func mouse(v,from: Vector2,to: Vector2,double := false):
	var window: Window = v.get_window()
	for down in [true,false]:
		var p: Vector2 = v.global_position+v.world_to_screen(from if down else to)
		var motion := InputEventMouseMotion.new()
		motion.position = p
		motion.global_position = p
		motion.button_mask = 0 if down else MOUSE_BUTTON_MASK_LEFT
		window.push_input(motion,true)
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		click.double_click = double and down
		click.position = p
		click.global_position = p
		window.push_input(click,true)
		if down:
			var unrelated := InputEventMouseMotion.new()
			unrelated.position = p+Vector2(120,70)
			unrelated.global_position = unrelated.position
			window.push_input(unrelated,true)
		await process_frame
	await process_frame

func capture(window: Window,key: String):
	await process_frame
	await process_frame
	if DisplayServer.get_name()!="headless":
		RenderingServer.force_draw(true)
		check(window.get_texture().get_image().save_jpg(OS.get_environment("TMPDIR").path_join("pcg-"+key+".jpg"),.95)==OK,key)

func current() -> PCGBuildingFootprint:
	return ui.plan.get_footprint(&"Studio")

func interaction():
	var plan := PCGBuildingPlan.new()
	plan.footprints.append(box())
	check(ui._replace_plan(plan,"fixture"),"open")
	ui._select_footprint(&"Studio")
	await process_frame
	await process_frame
	view.fit_to_content()
	await process_frame
	var before := Doc.revision(ui.plan)
	await mouse(view,Vector2.ZERO,Vector2.ZERO)
	check(Doc.revision(ui.plan)==before,"unpressed hover cannot translate building")
	var q := Vector2(0,4)
	await mouse(view,q,q,true)
	check(current().polygon.size()==5 and current().polygon[3].is_equal_approx(q),"double click projected "+str(current().polygon))
	if current().polygon.size()!=5:
		return
	check(not view.handles_button.disabled and not view.handles_button.button_pressed,"new straight selection")
	var added := Doc.revision(ui.plan)
	view.handles_button.pressed.emit()
	check(Contour.active(current(),3) and view.handles_button.button_pressed,"turn on")
	var straight := Doc.revision(ui.plan)
	ui.session.undo()
	check(Doc.revision(ui.plan)==added,"undo handles alone")
	ui.session.undo()
	check(Doc.revision(ui.plan)==before,"undo insert")
	ui.session.redo()
	ui.session.redo()
	check(Doc.revision(ui.plan)==straight,"two redos")
	await mouse(view,q,q)
	await mouse(view,Vector2(2,4),Vector2(3,5.6))
	check(current().handles[6].distance_to(Vector2(3,1.6))<.08,"drag incoming "+str(current().handles))
	await mouse(view,Vector2(-2,4),Vector2(-3,5.6))
	check(current().handles[7].distance_to(Vector2(-3,1.6))<.08,"drag outgoing")
	check(current().normalized_polygon().size()>8,"derived samples")
	var panels: Array = ui.building_nodes.Studio.get_meta("derived_panels")
	var corners := panels.filter(func(p):return p.panel_kind==&"corner")
	check(corners.size()==5*current().floors,"no sample posts")
	var verts: PackedVector3Array = ui.building_nodes.Studio.get_node("OuterWalls").mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var front := 0.
	for p in verts:
		front = maxf(front,p.z)
	check(front>4.6,"curved outer mesh")
	await capture(root,"outline")
	var curved := Doc.revision(ui.plan)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = view.world_to_screen(q)
	view._gui_input(press)
	var motion := InputEventMouseMotion.new()
	motion.position = view.world_to_screen(Vector2(65,2))
	view._gui_input(motion)
	check(Doc.revision(ui.plan)==curved,"unpressed focus motion cannot move vertex")
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = view.world_to_screen(Vector2(0,3))
	view._gui_input(motion)
	check(Doc.revision(ui.plan)!=curved,"drag preview")
	var undo := InputEventKey.new()
	undo.keycode = KEY_Z
	undo.meta_pressed = true
	undo.pressed = true
	ui._input(undo)
	check(Doc.revision(ui.plan)==curved and view._drag_vertex<0,"cancel active drag")
	await mouse(view,q,q)
	check(Doc.save(ui.plan,ui.catalog,path)=="","save")
	var restored := Doc.read(ui.catalog,path)
	check(restored.error=="" and Doc.revision(restored.plan)==curved,"reopen "+restored.error)
	var road := {"kind":"arc","length":80,"width":8,"bend":35}
	var row := Layout.arrange(ui.plan,current(),road,3.,3.)
	check(not row.footprints.is_empty(),"arrange")
	for copy in row.footprints:
		check(copy.handles.size()==10 and copy.validation_errors().is_empty(),"rigid sample")
	ui._open_detail_window()
	await process_frame
	await process_frame
	var large = ui.detail_plan_editor
	check(large.handles_button.button_pressed,"shared selection")
	var hit := cubic(current(),2,.5)
	large.insert_button.button_pressed = true
	await mouse(large,hit,hit)
	check(current().polygon.size()==6 and current().polygon[3].distance_to(hit)<.06,"insert on curve")
	check(large.outline_focus==view.outline_focus and view.handles_button.button_pressed,"curve node linked")
	await capture(ui.detail_window,"outline-detail")
	large.remove_button.pressed.emit()
	check(current().polygon.size()==5,"remove")
	ui.session.undo()
	ui.session.undo()
	check(Doc.revision(ui.plan)==curved,"independent deletion and split history")
	ui.detail_window.hide()
	await mouse(view,q,q)
	view.handles_button.pressed.emit()
	check(not Contour.active(current(),3) and current().normalized_polygon().size()==4,"disable handles")
	ui.session.undo()
	await mouse(view,q,Vector2(0,-4.5))
	check(Doc.revision(ui.plan)==curved,"invalid drag rollback")
	ui._select_footprint(&"Studio")
	ui._split_selected()
	check(ui.plan.footprints.size()==2 and ui.plan.footprints.all(func(f):return f.handles.is_empty()),"split bakes shape")
	ui.session.undo()
	check(Doc.revision(ui.plan)==curved,"undo split restores handles")

func fusion():
	var plan := PCGBuildingPlan.new()
	var first := box()
	var second := box()
	second.id = &"Wing"
	second.polygon = Transform2D(0.,Vector2(8,2))*second.polygon
	plan.footprints.assign([first,second])
	check(ui._replace_plan(plan,"fusion"),"pair")
	ui._select_footprint(second.id)
	ui._select_footprint(first.id,true)
	ui._fuse_selected()
	view.fit_to_content()
	await process_frame
	check(view._pick_outline(view.world_to_screen(Vector2(2,1))).is_empty(),"reject internal seam")
	var q := Vector2(0,-4)
	await mouse(view,q,q,true)
	var source = current().fused_sections.filter(func(f):return f.id==&"Studio")[0]
	check(source.polygon.size()==5 and current().handles.is_empty(),"insert in source")
	view.handles_button.pressed.emit()
	await mouse(view,Vector2(-2,-4),Vector2(-2,-5.5))
	check(current().normalized_polygon().size()>8,"fused curve")
	ui._separate_selected()
	check(Contour.active(current(),1) and current().validation_errors().is_empty(),"separate keeps handles")

func connectors():
	var plan := PCGBuildingPlan.new()
	var f := box()
	f.interior_design = {"use":"office","halls":[[1500,4000,9500,4000]],"stairs":[],
		"levels":{"2":{"walls":[{"line":[1000,6000,9000,6000],"doors":[{"at":2250,"kind":"open"}]}]}}}
	var connector := PCGSkybridgeConnector.new()
	connector.id = &"Dock"
	connector.building_id = f.id
	connector.edge_index = 2
	connector.edge_t = .4
	plan.footprints.append(f)
	plan.connectors.append(connector)
	check(ui._replace_plan(plan,"connector"),"connected fixture")
	var initial := Doc.revision(ui.plan)
	var anchor: Vector3 = connector.anchor(f).position
	view.fit_to_content()
	await process_frame
	await mouse(view,Vector2(0,-4),Vector2(0,-4),true)
	view.handles_button.pressed.emit()
	await mouse(view,Vector2(-2,-4),Vector2(-3,-5))
	var layout := preload("res://scripts/building/interior_routes.gd").solve(current())
	check(layout.error=="" and layout.halls[0].a.distance_to(Vector2(-4.5,0))<.001,"corridor stays in world")
	check(layout.error=="" and layout.levels[2].walls[0].doors[0].a.distance_to(Vector2(-3.25,2))<.001,"door stays in world")
	var dock: PCGSkybridgeConnector = ui.plan.connectors[0]
	check(dock.edge_index>2 and dock.anchor(current()).position.distance_to(anchor)<.001,"bridge stays on wall")
	for i in 3:
		ui.session.undo()
	check(Doc.revision(ui.plan)==initial,"undo restores anchor indices")

func run():
	geometry()
	ui = load("res://scenes/building_workbench.tscn").instantiate()
	ui.project_path = path
	root.add_child(ui)
	await process_frame
	view = ui.plan_editor
	await interaction()
	await fusion()
	await connectors()
	ui.queue_free()
	await process_frame
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	print("OUTLINE_TEST: %s checks=%d failed=%d" % ["PASS" if failures==0 else "FAIL",checks,failures])
	quit(0 if failures==0 else 1)
