extends SceneTree

const RoadMesh = preload("res://scripts/building/road_generator.gd")
const Gizmos = preload("res://scripts/building/road_gizmos.gd")
var failures: Array[String] = []
var output_dir := "res://reports/release_verification/v0.18.0"
var world: Node3D
var camera: Camera3D
var gizmos: Node3D
var elevated: PCGGroundRoad

func _initialize():
	call_deferred("run")

func check(value: bool,label: String):
	if not value: failures.append(label)

func road(id: StringName,kind: String,points: PackedVector2Array,heights: PackedFloat32Array) -> PCGGroundRoad:
	var r := PCGGroundRoad.new()
	r.id=id; r.kind=kind; r.points=points; r.heights=heights; r.width=6.
	return r

func run():
	if DisplayServer.get_name()=="headless":
		print("ROAD_3D_GRAPHICAL: SKIP")
		quit(0)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_dir))
	root.size=Vector2i(1440,900)
	world=Node3D.new(); root.add_child(world)
	var environment := WorldEnvironment.new()
	environment.environment=Environment.new()
	environment.environment.background_mode=Environment.BG_COLOR
	environment.environment.background_color=Color("b8ccd4")
	environment.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color=Color("d9e6ec")
	environment.environment.ambient_light_energy=.65
	world.add_child(environment)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees=Vector3(-52,-28,0); sun.light_energy=1.1; world.add_child(sun)
	var ground := MeshInstance3D.new(); var plane := PlaneMesh.new(); plane.size=Vector2(90,90)
	ground.mesh=plane; ground.position.y=-.08
	var material := StandardMaterial3D.new(); material.albedo_color=Color("879b8d"); ground.material_override=material; world.add_child(ground)
	var flat := road(&"ground","ground",PackedVector2Array([Vector2(-22,-10),Vector2(22,-10)]),PackedFloat32Array([0.,0.]))
	elevated=road(&"elevated","elevated",PackedVector2Array([Vector2(-22,0),Vector2(0,0),Vector2(22,10)]),PackedFloat32Array([0.,6.,6.]))
	var roads := RoadMesh.build([flat,elevated]); world.add_child(roads)
	camera=Camera3D.new(); camera.position=Vector3(32,24,36); camera.current=true; world.add_child(camera); camera.look_at(Vector3(0,2.5,0))
	gizmos=Gizmos.new(); gizmos.camera=camera; world.add_child(gizmos); gizmos.rebuild(elevated)
	await process_frame
	await process_frame
	check(roads.get_child_count()==3,"ground road plus elevated deck and supports rendered")
	var before := elevated.point_height(1)
	var grip := {}
	for item in gizmos.grips:
		if item.kind=="height" and item.index==1: grip=item
	check(not grip.is_empty(),"height grip available in 3D")
	if not grip.is_empty():
		var start: Vector2 = camera.unproject_position(grip.position)
		var value: Dictionary = gizmos.drag_value(grip,start+Vector2(0,-45))
		if value.has("height"): elevated.set_point_height(1,value.height)
	check(elevated.point_height(1)>before,"vertical handle raises deck node")
	roads.queue_free()
	roads=RoadMesh.build([flat,elevated]); world.add_child(roads)
	gizmos.rebuild(elevated)
	await capture("road_3d_scene")
	print("ROAD_3D_GRAPHICAL: %s failures=%s" % ["PASS" if failures.is_empty() else "FAIL",str(failures)])
	quit(0 if failures.is_empty() else 1)

func capture(name: String):
	await process_frame
	await process_frame
	RenderingServer.force_draw(true)
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path(output_dir.path_join(name+".png"))
	var error := image.save_png(path)
	print("ROAD_3D_CAPTURE ",path," error=",error," exists=",FileAccess.file_exists(path))
	check(error==OK and FileAccess.file_exists(path),"capture")
