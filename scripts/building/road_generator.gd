extends RefCounted

const MeshBuild = preload("res://addons/pcg_shared/mesh_build_util.gd")

static func build(roads: Array) -> Node3D:
	var root := Node3D.new()
	root.name = "GroundRoads"
	var material = preload("res://addons/pcg_shared/pcg_material_access.gd").library().solid(&"building/road/ground",Color("46545b"),.94)
	for road in roads:
		if road==null or road.points.size()<2:
			continue
		var visual := MeshInstance3D.new()
		visual.name = "Road_%s" % road.id
		visual.mesh = mesh(road)
		visual.material_override = material
		visual.set_meta("road_id",road.id)
		visual.set_meta("road_kind",road.kind)
		root.add_child(visual)
	return root

static func mesh(road: PCGGroundRoad) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for index in road.points.size()-1:
		_segment(vertices,normals,uvs,indices,road.points[index],road.points[index+1],road.width,road.elevation)
	return MeshBuild.mesh(vertices,normals,uvs,indices)

static func _segment(vertices: PackedVector3Array,normals: PackedVector3Array,uvs: PackedVector2Array,indices: PackedInt32Array,a: Vector2,b: Vector2,width: float,elevation: float) -> void:
	var axis := (b-a).normalized()
	var side := Vector2(-axis.y,axis.x)*width*.5
	var ring := [a-side,b-side,b+side,a+side]
	var low := []
	var high := []
	for point in ring:
		low.append(Vector3(point.x,elevation-.04,point.y))
		high.append(Vector3(point.x,elevation+.02,point.y))
	MeshBuild.add_face(vertices,normals,uvs,indices,PackedVector3Array([high[0],high[1],high[2],high[3]]),Vector3.UP,
		PackedVector2Array([ring[0],ring[1],ring[2],ring[3]]))
	MeshBuild.add_face(vertices,normals,uvs,indices,PackedVector3Array([low[3],low[2],low[1],low[0]]),Vector3.DOWN,
		PackedVector2Array([ring[3],ring[2],ring[1],ring[0]]))
	for edge in 4:
		var next := (edge+1)%4
		var direction: Vector2 = ring[next]-ring[edge]
		var outward := Vector3(direction.y,0.,-direction.x).normalized()
		MeshBuild.add_face(vertices,normals,uvs,indices,PackedVector3Array([low[edge],low[next],high[next],high[edge]]),outward,
			PackedVector2Array([Vector2.ZERO,Vector2(direction.length(),0.),Vector2(direction.length(),.06),Vector2(0.,.06)]))
