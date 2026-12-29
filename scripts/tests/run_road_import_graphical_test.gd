extends SceneTree

const ImportPanel = preload("res://scripts/map_import/map_panel.gd")
var failures: Array[String] = []
var ui

func _initialize():
	call_deferred("run")

func check(value: bool,label: String):
	if not value: failures.append(label)

func run():
	if DisplayServer.get_name()=="headless": quit(0); return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://reports/release_verification/v0.18.0"))
	root.size=Vector2i(1440,900)
	ui=load("res://scenes/building_workbench.tscn").instantiate(); ui.plan=PCGBuildingPlan.new(); root.add_child(ui)
	await process_frame; await process_frame
	var panel := ImportPanel.new(); ui.add_child(panel); panel.open(ui)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/map_samples/roads.geojson"))
	panel.load_data(data,"roads-demo")
	await process_frame
	check(panel.road_candidates.size()==3 and panel.result.plan.ground_roads.size()==3,"preview contains formal roads")
	panel.commit_preview()
	await process_frame; await process_frame
	check(ui.plan.ground_roads.size()==3 and ui.plan.footprints.size()==2,"combined import creates three roads and two buildings")
	check(ui.road_root.get_child_count()>=3,"imported roads have actual scene meshes")
	ui.camera_target=Vector3(0,3,0); ui.camera_yaw=.55; ui.camera_pitch=.65; ui.camera_distance=70; ui._update_camera()
	await process_frame; await process_frame
	RenderingServer.force_draw(true)
	var path := ProjectSettings.globalize_path("res://reports/release_verification/v0.18.0/road_import_scene.png")
	var error := root.get_texture().get_image().save_png(path)
	check(error==OK and FileAccess.file_exists(path),"capture imported scene")
	print("ROAD_IMPORT_GRAPHICAL: %s failures=%s" % ["PASS" if failures.is_empty() else "FAIL",str(failures)])
	quit(0 if failures.is_empty() else 1)
