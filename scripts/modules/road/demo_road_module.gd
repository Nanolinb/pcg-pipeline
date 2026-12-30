extends Node3D

const Editor = preload("res://scripts/modules/road/road_editor.gd")
const RoadPanel = preload("res://scripts/modules/road/road_panel.gd")
const Solver = preload("res://scripts/modules/road/road_solver.gd")
const Gizmos = preload("res://scripts/building/road_gizmos.gd")
const RoadMesh = preload("res://scripts/building/road_generator.gd")

var editor := Editor.new()
var panel: VBoxContainer
var road_root := Node3D.new()
var impact_root := Node3D.new()
var gizmos: Node3D
var camera: Camera3D
var state := {"version":1,"revision":"road-demo","buildings":[],"roads":[],"site":{"barriers":[],"growth":[]}}
var saved_roads: Array = []
var building_nodes := {}
var _drawing := false
var _road_drag := {}
var _building_demo := false

func _ready() -> void:
	_environment()
	add_child(road_root)
	add_child(impact_root)
	gizmos = Gizmos.new()
	gizmos.camera = camera
	add_child(gizmos)
	_create_panel()
	_new_draft()

func _environment() -> void:
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("172831")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("bdd4df")
	environment.environment.ambient_light_energy = .65
	add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52,-30,0)
	light.light_energy = 1.1
	add_child(light)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(90,90)
	ground.mesh = plane
	ground.position.y = -.08
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("566b61")
	ground.material_override = material
	add_child(ground)
	camera = Camera3D.new()
	camera.position = Vector3(28,20,32)
	add_child(camera)
	camera.look_at(Vector3(0,1,0))
	camera.current = true

func _create_panel() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	panel = RoadPanel.new()
	panel.position = Vector2(24,24)
	panel.size = Vector2(290,650)
	layer.add_child(panel)
	panel.setup(editor,{"roads":saved_roads,"next_road_id":_next_road_id()})
	panel.road_preview_requested.connect(_preview)
	panel.road_apply_requested.connect(_apply)
	panel.road_delete_requested.connect(_delete)
	panel.edit_canceled.connect(_cancel)
	editor.preview_changed.connect(_road_changed)
	editor.preview_canceled.connect(_cancel)

func _new_draft() -> void:
	_drawing = true
	panel._drawing = true
	var road := PCGGroundRoad.new()
	road.id = _next_road_id()
	road.points = PackedVector2Array()
	road.heights = PackedFloat32Array()
	road.width = panel.width_spin.value if panel!=null else 6.
	editor.start_new(road)
	_road_changed(editor.current())

func _next_road_id() -> StringName:
	var index := saved_roads.size()+1
	while saved_roads.any(func(road): return road.id==StringName("road_%d" % index)):
		index += 1
	return StringName("road_%d" % index)

func _road_changed(road: PCGGroundRoad) -> void:
	for child in road_root.get_children():
		road_root.remove_child(child)
		child.free()
	var roads := saved_roads.duplicate()
	if road!=null:
		var replaced := false
		for index in roads.size():
			if roads[index].id==road.id:
				roads[index] = road.duplicate(true)
				replaced = true
				break
		if not replaced:
			roads.append(road.duplicate(true))
	if not roads.is_empty():
		var generated := RoadMesh.build(roads)
		for child in generated.get_children():
			generated.remove_child(child)
			road_root.add_child(child)
		generated.free()
	gizmos.rebuild(road)
	panel.show_roads(saved_roads)

func _preview(road: PCGGroundRoad,policy: String) -> void:
	_drawing = false
	panel._drawing = false
	var result := Solver.solve(state,road,policy)
	panel.show_preview(result)
	_sync_impacts(result)

func _apply(road: PCGGroundRoad,policy: String) -> void:
	var result := Solver.solve(state,road,policy)
	if not result.conflicts.is_empty():
		panel.show_preview(result)
		_sync_impacts(result)
		return
	for id in result.moves:
		var delta: Vector2 = result.moves[id]
		for building in state.buildings:
			if building.id==id:
				building.polygon = Transform2D(0.,delta)*building.polygon
				building_nodes[id].position += Vector3(delta.x,0.,delta.y)
	var found := false
	for index in saved_roads.size():
		if saved_roads[index].id==road.id:
			saved_roads[index] = road.duplicate(true)
			found = true
			break
	if not found:
		saved_roads.append(road.duplicate(true))
	state.roads = saved_roads.duplicate(true)
	state.revision = "road-demo-%d" % saved_roads.size()
	editor.edit_existing(road)
	panel.show_roads(saved_roads)
	panel.show_preview(result)
	_sync_impacts({"moves":{},"conflicts":[]})

func _delete(id: StringName) -> void:
	saved_roads = saved_roads.filter(func(road): return road.id!=id)
	state.roads = saved_roads.duplicate(true)
	panel._cancel()
	panel.show_roads(saved_roads)
	_sync_impacts({"moves":{},"conflicts":[]})

func _cancel() -> void:
	_drawing = false
	_road_drag.clear()
	for child in impact_root.get_children():
		impact_root.remove_child(child)
		child.free()
	_road_changed(editor.current())

func _sync_impacts(result: Dictionary) -> void:
	for child in impact_root.get_children():
		impact_root.remove_child(child)
		child.free()
	for id in result.get("moves",{}):
		if not building_nodes.has(id): continue
		var color := Color("70e1d1")
		var ghost := building_nodes[id].duplicate(true) as MeshInstance3D
		ghost.material_override = _ghost_material(color)
		ghost.position += Vector3(result.moves[id].x,0.,result.moves[id].y)
		impact_root.add_child(ghost)
		_impact_label("退让目标",ghost.position+Vector3.UP*2,color)
	for conflict in result.get("conflicts",[]):
		var id: StringName = conflict.building
		if not building_nodes.has(id): continue
		var color := Color("ef9867")
		var ghost := building_nodes[id].duplicate(true) as MeshInstance3D
		ghost.material_override = _ghost_material(color)
		impact_root.add_child(ghost)
		_impact_label("冲突",ghost.position+Vector3.UP*2,color)

func _ghost_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color,.35)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	return material

func _impact_label(text: String,position: Vector3,color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.font_size = 64
	label.pixel_size = .008
	label.outline_size = 10
	label.modulate = color
	label.position = position
	impact_root.add_child(label)

func _toggle_buildings() -> void:
	_building_demo = not _building_demo
	if _building_demo:
		_add_building(&"house_a",Vector2(-8,-3),Vector3(7,2.6,7),Color("c9ab86"))
		_add_building(&"house_b",Vector2(7,5),Vector3(6,3.8,6),Color("9bb1b5"))
	else:
		for id in building_nodes:
			building_nodes[id].queue_free()
		building_nodes.clear()
		state.buildings.clear()

func _add_building(id: StringName,center: Vector2,size: Vector3,color: Color) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.position = Vector3(center.x,size.y*.5,center.y)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material_override = material
	add_child(mesh)
	building_nodes[id] = mesh
	var footprint_size := Vector2(size.x,size.z)
	var rect := Rect2(center-footprint_size*.5,footprint_size)
	var polygon := PackedVector2Array([rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)])
	state.buildings.append({"id":id,"polygon":polygon,"base":0.,"top":size.y,"protected_reason":"","inferred":false})

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode==KEY_ESCAPE:
			panel._cancel()
		elif event.keycode==KEY_B:
			_toggle_buildings()
		return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if event.pressed:
			if _drawing:
				var hit := _ground_hit(event.position)
				if not hit.is_empty():
					editor.add_node(hit.position,hit.height)
					_road_changed(editor.current())
			else:
				var hit: Dictionary = gizmos.pick(event.position)
				if not hit.is_empty():
					_road_drag = hit
					panel.select_node(hit.index)
				else:
					var selected := Gizmos.pick_saved_road(saved_roads,camera,event.position)
					if not selected.is_empty():
						editor.edit_existing(selected.road)
						panel.show_roads(saved_roads)
		else:
			_road_drag.clear()
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_RIGHT and event.pressed and _drawing:
		panel._finish()
	elif event is InputEventMouseMotion and not _road_drag.is_empty():
		var values: Dictionary = gizmos.drag_value(_road_drag,event.position)
		if values.has("position"):
			editor.move_node(_road_drag.index,values.position)
		if values.has("height"):
			editor.set_node_height(_road_drag.index,values.height)
		_road_changed(editor.current())

func _ground_hit(screen_position: Vector2) -> Dictionary:
	var height := road_height()
	var origin := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	var hit: Variant = Plane(Vector3.UP,height).intersects_ray(origin,direction)
	return {} if hit==null else {"position":Vector2(hit.x,hit.z),"height":height}

func road_height() -> float:
	return panel.height_spin.value
