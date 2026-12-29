extends Node3D

const Attach = preload("res://scripts/building/wall_attach.gd")
var camera: Camera3D
var grips: Array[Dictionary] = []
var centers: Array[Dictionary] = []

func rebuild(f,selected_id: String) -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	grips.clear()
	centers.clear()
	if f==null:
		return
	for item in f.custom_attachments:
		var transform := Attach.facade_transform(f,item)
		var origin: Vector3 = transform.origin+Vector3.UP*f.ground_elevation+transform.basis.z*.12
		centers.append({"id":item.id,"building_id":f.id,"position":origin})
		if item.id!=selected_id:
			continue
		var half_x: Vector3 = transform.basis.x*float(item.width)*.5
		var half_y := Vector3.UP*float(item.height)*.5
		var points := [origin-half_x-half_y,origin+half_x-half_y,origin+half_x+half_y,origin-half_x+half_y]
		for index in 4:
			_line(points[index],points[(index+1)%4],Color("70e1d1"))
		_grip("move",item.id,origin,Color("70e1d1"))
		_grip("width",item.id,origin+half_x,Color("ffd166"))
		_grip("height",item.id,origin+half_y,Color("ffd166"))

func pick(screen_position: Vector2) -> Dictionary:
	return _nearest(grips,screen_position,22.)

func pick_attachment(screen_position: Vector2) -> Dictionary:
	return _nearest(centers,screen_position,28.)

func drag_value(grip: Dictionary,f,screen_position: Vector2) -> Dictionary:
	var item := Attach.find(f,str(grip.get("id","")))
	if item.is_empty() or camera==null:
		return {}
	var origin := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	if grip.kind=="move":
		return Attach.wall_plane_drag(f,item,origin,direction)
	return Attach.resize_drag(f,item,grip.kind,origin,direction)

func _nearest(items: Array,screen_position: Vector2,radius: float) -> Dictionary:
	var best := {}
	var distance := radius
	if camera==null:
		return best
	for item in items:
		if camera.is_position_behind(item.position):
			continue
		var next := camera.unproject_position(item.position).distance_to(screen_position)
		if next<distance:
			distance = next
			best = item
	return best

func _grip(kind: String,id: String,position: Vector3,color: Color) -> void:
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE*.18
	visual.mesh = mesh
	visual.position = position
	visual.material_override = _material(color)
	add_child(visual)
	grips.append({"kind":kind,"id":id,"position":position})

func _line(a: Vector3,b: Vector3,color: Color) -> void:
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
