extends Node3D

var camera: Camera3D
var road: PCGGroundRoad
var grips: Array[Dictionary] = []
var selected_node := -1

func rebuild(value: PCGGroundRoad,keep_selection := false) -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	grips.clear()
	road = value
	if not keep_selection:
		selected_node = -1
	if road==null:
		return
	for index in road.points.size():
		var point := road.point_3d(index)
		_line(point-Vector3.UP*.15,point+Vector3.UP*.8,Color("72d9e8"),2)
		_grip("move",index,point,Color("72d9e8"))
		_grip("height",index,point+Vector3.UP*.8,Color("ffd166"))
		if index>0:
			_line(road.point_3d(index-1),point,Color("e8bd75"),3)

func pick(screen_position: Vector2) -> Dictionary:
	var best := {}
	var best_distance := 24.
	if camera==null:
		return best
	for grip in grips:
		if camera.is_position_behind(grip.position):
			continue
		var distance := camera.unproject_position(grip.position).distance_to(screen_position)
		var radius := 22. if grip.kind=="height" else 18.
		if distance<best_distance and distance<=radius:
			best = grip
			best_distance = distance
	return best

static func pick_saved_road(roads: Array,camera: Camera3D,screen_position: Vector2) -> Dictionary:
	var best := {}
	var best_distance := 18.
	if camera==null:
		return best
	for road in roads:
		for index in road.points.size()-1:
			var a3: Vector3 = road.point_3d(index)
			var b3: Vector3 = road.point_3d(index+1)
			if camera.is_position_behind(a3) or camera.is_position_behind(b3):
				continue
			var a := camera.unproject_position(a3)
			var b := camera.unproject_position(b3)
			var closest := Geometry2D.get_closest_point_to_segment(screen_position,a,b)
			var distance := screen_position.distance_to(closest)
			if distance<best_distance:
				best_distance = distance
				best = {"road":road,"screen_point":closest}
	return best

func drag_value(grip: Dictionary,screen_position: Vector2) -> Dictionary:
	if road==null or camera==null:
		return {}
	var index: int = grip.index
	var point := road.point_3d(index)
	var origin := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	if grip.kind=="move":
		var hit: Variant = Plane(Vector3.UP,point.y).intersects_ray(origin,direction)
		if hit==null: return {}
		return {"position":Vector2(hit.x,hit.z)}
	var normal := Vector3(camera.global_basis.z.x,0.,camera.global_basis.z.z).normalized()
	if normal.is_zero_approx(): normal = Vector3.FORWARD
	var hit: Variant = Plane(normal,normal.dot(point)).intersects_ray(origin,direction)
	if hit==null: return {}
	return {"height":snappedf(clampf(hit.y,-20.,200.),.1)}

func _grip(kind: String,index: int,position: Vector3,color: Color) -> void:
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(.22,.22,.22) if kind=="move" else Vector3(.28,.16,.28)
	visual.mesh = mesh
	visual.position = position
	visual.material_override = _material(color)
	add_child(visual)
	grips.append({"kind":kind,"index":index,"position":position})

func _line(a: Vector3,b: Vector3,color: Color,width: float) -> void:
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	mesh.surface_add_vertex(a)
	mesh.surface_add_vertex(b)
	mesh.surface_end()
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = _material(color)
	add_child(visual)

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	material.albedo_color = color
	return material
