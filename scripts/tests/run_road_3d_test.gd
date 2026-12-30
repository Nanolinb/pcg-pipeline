extends SceneTree

const Doc = preload("res://scripts/building/plan_document.gd")
const Roads = preload("res://scripts/building/road_controller.gd")
const RoadMesh = preload("res://scripts/building/road_generator.gd")
var checks := 0
var failures := 0

func _initialize():
	call_deferred("run")

func expect(value: bool,label: String):
	checks += 1
	if not value:
		failures += 1
		printerr("ROAD_3D_FAIL: ",label)

func elevated() -> PCGGroundRoad:
	var road := PCGGroundRoad.new()
	road.id = &"viaduct"
	road.kind = "elevated"
	road.points = PackedVector2Array([Vector2.ZERO,Vector2(12,0),Vector2(12,12)])
	road.heights = PackedFloat32Array([0.,6.,6.])
	road.width = 5.
	return road

func straight() -> PCGGroundRoad:
	var road := PCGGroundRoad.new()
	road.id = &"flat"
	road.points = PackedVector2Array([Vector2(-16,3),Vector2(16,3)])
	return road

func run():
	var road := elevated()
	expect(road.validation_errors().is_empty(),"3D road validates")
	expect(road.point_3d(1)==Vector3(12,6,0) and road.nodes_3d().size()==3,"per-node absolute heights")
	road.set_point_height(0,2.)
	expect(is_equal_approx(road.heights[0],2.) and is_equal_approx(road.point_height(1),6.),"height edit preserves other nodes")
	road.set_point_height(0,0.)
	var mesh := RoadMesh.mesh(road)
	expect(mesh.get_surface_count()==1 and mesh.get_aabb().end.y>=6.,"sloped deck reaches elevated nodes")
	# Clockwise triangles face the camera from above, including first and last
	# sections at a bend. Reversed end sections used to hide the flat deck.
	for sample in [road,straight()]:
		var arrays := RoadMesh.mesh(sample).surface_get_arrays(0)
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for segment in sample.points.size()-1:
			for tri in 2:
				var i: int = segment*36+tri*3
				expect((v[i+2]-v[i]).cross(v[i+1]-v[i]).y>0 and normals[i].y>0,"upward deck on straight and bent roads")
	var supports := RoadMesh.support_mesh(road)
	expect(supports.get_surface_count()>0 and supports.get_aabb().size.y>5.,"elevated road generates real supports")
	var root := RoadMesh.build([road])
	expect(root.get_child_count()==2 and root.get_child(1).get_meta("road_role")==&"support","road and support nodes are distinct")
	root.free()
	var plan := PCGBuildingPlan.new()
	var f := PCGBuildingFootprint.new()
	f.id=&"Low"; f.floors=1; f.floor_height=2.
	f.polygon=PackedVector2Array([Vector2(4,-2),Vector2(8,-2),Vector2(8,2),Vector2(4,2)])
	plan.footprints.append(f)
	var high := road.duplicate(true) as PCGGroundRoad
	high.heights[0] = 6.
	expect(not Roads.intersects(f,high),"high bridge above building does not force retreat")
	var low := road.duplicate(true) as PCGGroundRoad
	low.kind="ground"; low.heights=PackedFloat32Array([0.,0.,0.])
	expect(Roads.intersects(f,low),"ground crossing still conflicts")
	var encoded := Doc.encode(road)
	var decoded := PCGGroundRoad.new()
	expect(Doc.decode(encoded,decoded) and decoded.heights==road.heights and decoded.kind=="elevated","3D road document round trip")
	var legacy_data := Doc.encode(road)
	legacy_data.erase("heights"); legacy_data.erase("source"); legacy_data.elevation=3.5
	var legacy := PCGGroundRoad.new()
	expect(Doc.decode(legacy_data,legacy) and is_equal_approx(legacy.point_height(2),3.5),"legacy road uses shared elevation")
	legacy.heights=PackedFloat32Array([1.])
	expect(not legacy.validation_errors().is_empty(),"mismatched height array rejected")
	print("ROAD_3D: %s checks=%d failed=%d" % ["PASS" if failures==0 else "FAIL",checks,failures])
	quit(0 if failures==0 else 1)
