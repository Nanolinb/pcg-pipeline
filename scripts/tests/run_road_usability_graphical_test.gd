extends SceneTree

var ui
var failures: Array[String] = []
var output_dir := "user://road-pilot-usability-%d-%d" % [OS.get_process_id(),Time.get_ticks_usec()]

func _initialize():
	call_deferred("run")

func check(value: bool,label: String):
	if not value: failures.append(label)

func fixture() -> PCGBuildingPlan:
	var plan := PCGBuildingPlan.new()
	var f := PCGBuildingFootprint.new()
	f.id=&"ImpactHouse"; f.floors=1; f.floor_height=2.6
	f.polygon=PackedVector2Array([Vector2(-5,-4),Vector2(5,-4),Vector2(5,4),Vector2(-5,4)])
	plan.footprints.append(f)
	return plan

func road() -> PCGGroundRoad:
	var r := PCGGroundRoad.new()
	r.id=&"impact_road"; r.points=PackedVector2Array([Vector2(-12,0),Vector2(12,0)])
	r.heights=PackedFloat32Array([0.,0.]); r.width=5.
	return r

func run():
	if DisplayServer.get_name()=="headless": quit(0); return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_dir))
	root.size=Vector2i(1440,900)
	ui=load("res://scenes/building_workbench.tscn").instantiate(); ui.plan=fixture(); root.add_child(ui)
	await process_frame; await process_frame
	ui.camera_target=Vector3(0,2,0); ui.camera_yaw=.55; ui.camera_pitch=.5; ui.camera_distance=34; ui._update_camera()
	ui._choose_tool("road")
	ui.road_width_spin.value = 5.
	ui.road_start.pressed.emit()
	for point in road().points: ui._append_road_draft_point(point,0.)
	ui.road_finish.pressed.emit()
	check(ui.road_apply.text=="创建道路" and not ui.road_delete.visible,"new draft has create, no delete")
	check(ui.road_impact_root.get_child_count()>0,"conflict ghost visible")
	await capture("road_conflict")
	ui.road_policy.select(1); ui._preview_road()
	check(ui.road_impact_root.get_child_count()>0,"retreat ghost visible")
	await capture("road_retreat_preview")
	ui.road_apply.pressed.emit(); await process_frame
	check(ui.road_candidate!=null and ui.road_delete.visible and ui.road_apply.text=="更新道路","second edit visible")
	await capture("road_second_edit")
	ui.road_delete.pressed.emit(); await process_frame
	check(ui.plan.ground_roads.is_empty(),"delete road")
	ui.undo_redo.undo(); await process_frame
	check(ui.plan.ground_roads.size()==1,"undo delete")
	ui._clear_road_preview()
	check(ui.road_impact_root.get_child_count()==0,"cancel clears ghosts")
	print("ROAD_USABILITY_GRAPHICAL: %s failures=%s output=%s" % ["PASS" if failures.is_empty() else "FAIL",str(failures),ProjectSettings.globalize_path(output_dir)])
	quit(0 if failures.is_empty() else 1)

func capture(name: String):
	await process_frame; await process_frame
	RenderingServer.force_draw(true)
	var path := ProjectSettings.globalize_path(output_dir.path_join(name+".png"))
	var error := root.get_texture().get_image().save_png(path)
	print("ROAD_USABILITY_CAPTURE ",path," error=",error," exists=",FileAccess.file_exists(path))
	check(error==OK and FileAccess.file_exists(path),"capture "+name)
