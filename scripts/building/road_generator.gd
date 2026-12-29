extends RefCounted

const MeshBuild = preload("res://addons/pcg_shared/mesh_build_util.gd")

static func build(roads: Array,terrain: PCGBuildingPlan = null) -> Node3D:
	var root := Node3D.new()
	root.name = "GroundRoads"
	for road in roads:
		if road==null or road.points.size()<2:
			continue
		var color := Color("536872") if road.kind=="elevated" else Color("46545b")
		var material = preload("res://addons/pcg_shared/pcg_material_access.gd").library().solid(StringName("building/road/"+road.kind),color,.94)
		var visual := MeshInstance3D.new()
		visual.name = "Road_%s" % road.id
		visual.mesh = mesh(road)
		visual.material_override = material
		visual.set_meta("road_id",road.id)
		visual.set_meta("road_kind",road.kind)
		root.add_child(visual)
		if road.kind=="elevated":
			var supports := support_mesh(road,terrain)
			if supports.get_surface_count()>0:
				var columns := MeshInstance3D.new()
				columns.name = "Supports_%s" % road.id
				columns.mesh = supports
				columns.material_override = preload("res://addons/pcg_shared/pcg_material_access.gd").library().solid(&"building/road/support",Color("687178"),.9)
				columns.set_meta("road_id",road.id)
				columns.set_meta("road_role",&"support")
				root.add_child(columns)
	return root

static func mesh(road: PCGGroundRoad) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var sides := _cross_sections(road)
	for index in road.points.size()-1:
		_segment(vertices,normals,uvs,indices,road.point_3d(index),road.point_3d(index+1),sides[index],sides[index+1])
	return MeshBuild.mesh(vertices,normals,uvs,indices)

static func _cross_sections(road: PCGGroundRoad) -> Array:
	var result := []
	for index in road.points.size():
		if index==0 or index==road.points.size()-1:
			var other := 1 if index==0 else index-1
			var axis := (road.points[index]-road.points[other]).normalized()*(1. if index==0 else -1.)
			result.append(Vector2(-axis.y,axis.x)*road.width*.5)
			continue
		var before := (road.points[index]-road.points[index-1]).normalized()
		var after := (road.points[index+1]-road.points[index]).normalized()
		var side_before := Vector2(-before.y,before.x)
		var side_after := Vector2(-after.y,after.x)
		var miter := (side_before+side_after).normalized()
		if miter.is_zero_approx(): miter = side_after
		var denominator := maxf(.35,miter.dot(side_after))
		var side := miter*(road.width*.5/denominator)
		if side.length()>road.width*1.5: side = side.normalized()*road.width*1.5
		result.append(side)
	return result

static func support_mesh(road: PCGGroundRoad,terrain: PCGBuildingPlan = null) -> ArrayMesh:
	var parts := []
	var anchors := {}
	for index in road.points.size():
		anchors[str(road.points[index])] = road.point_3d(index)
	for segment in road.points.size()-1:
		var a := road.point_3d(segment)
		var b := road.point_3d(segment+1)
		var length := Vector2(a.x,a.z).distance_to(Vector2(b.x,b.z))
		var count := maxi(1,floori(length/8.))
		for step in range(1,count):
			var point := a.lerp(b,float(step)/count)
			anchors[str(Vector2(point.x,point.z))] = point
	for key in anchors:
		var point: Vector3 = anchors[key]
		var ground := terrain.terrain_height_at(Vector2(point.x,point.z)) if terrain!=null else 0.
		var height := point.y-ground-.05
		if height<1.5:
			continue
		parts.append({"size":Vector3(.55,height,.55),"center":Vector3(point.x,ground+height*.5,point.z)})
		parts.append({"size":Vector3(1.25,.24,1.25),"center":Vector3(point.x,ground+.12,point.z)})
	return MeshBuild.boxes(parts) if not parts.is_empty() else ArrayMesh.new()

static func _segment(vertices: PackedVector3Array,normals: PackedVector3Array,uvs: PackedVector2Array,indices: PackedInt32Array,a: Vector3,b: Vector3,side_a: Vector2,side_b: Vector2) -> void:
	var ring := [Vector3.ZERO,Vector3.ZERO,Vector3.ZERO,Vector3.ZERO]
	ring[0] = Vector3(a.x-side_a.x,a.y,a.z-side_a.y)
	ring[1] = Vector3(b.x-side_b.x,b.y,b.z-side_b.y)
	ring[2] = Vector3(b.x+side_b.x,b.y,b.z+side_b.y)
	ring[3] = Vector3(a.x+side_a.x,a.y,a.z+side_a.y)
	var low := []
	var high := []
	for point in ring:
		high.append(point+Vector3.UP*.02)
		low.append(point+Vector3.DOWN*.04)
	var top_normal: Vector3 = (ring[3]-ring[0]).cross(ring[1]-ring[0]).normalized()
	MeshBuild.add_face(vertices,normals,uvs,indices,PackedVector3Array([high[0],high[1],high[2],high[3]]),top_normal,
		PackedVector2Array([Vector2(ring[0].x,ring[0].z),Vector2(ring[1].x,ring[1].z),Vector2(ring[2].x,ring[2].z),Vector2(ring[3].x,ring[3].z)]))
	MeshBuild.add_face(vertices,normals,uvs,indices,PackedVector3Array([low[3],low[2],low[1],low[0]]),-top_normal,
		PackedVector2Array([Vector2(ring[3].x,ring[3].z),Vector2(ring[2].x,ring[2].z),Vector2(ring[1].x,ring[1].z),Vector2(ring[0].x,ring[0].z)]))
	for edge in 4:
		var next := (edge+1)%4
		var direction: Vector3 = ring[next]-ring[edge]
		var outward := Vector3(direction.z,0.,-direction.x).normalized()
		if edge%2==1:
			outward = (b-a).normalized()*(1. if edge==1 else -1.)
		MeshBuild.add_face(vertices,normals,uvs,indices,PackedVector3Array([low[edge],low[next],high[next],high[edge]]),outward,
			PackedVector2Array([Vector2.ZERO,Vector2(direction.length(),0.),Vector2(direction.length(),.06),Vector2(0.,.06)]))
