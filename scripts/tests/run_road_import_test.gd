extends SceneTree

const Importer = preload("res://scripts/map_import/road_import.gd")
const Source = preload("res://scripts/map_import/map_source.gd")
const Doc = preload("res://scripts/building/plan_document.gd")
const Roads = preload("res://scripts/building/road_controller.gd")
var checks := 0
var failures := 0

func _initialize():
	call_deferred("run")

func expect(value: bool,label: String):
	checks += 1
	if not value:
		failures += 1
		printerr("ROAD_IMPORT_FAIL: ",label)

func run():
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/map_samples/roads.geojson"))
	var src := Source.new()
	src.local = true
	var read := Importer.read(data,src,"roads-demo")
	expect(read.roads.size()==3,"root roads and LineString become formal roads")
	var viaduct: PCGGroundRoad = null
	var ramp: PCGGroundRoad = null
	for road in read.roads:
		if road.source.id=="viaduct": viaduct=road
		if road.source.id=="ramp": ramp=road
	expect(viaduct!=null and viaduct.kind=="elevated" and viaduct.heights==PackedFloat32Array([6.,6.]) and viaduct.width==7.,"root options preserve height and width")
	expect(ramp!=null and ramp.kind=="elevated" and ramp.source.height_status=="known" and ramp.point_height(2)==6.,"LineString bridge imports elevation")
	var again := Importer.read(data,src,"roads-demo")
	expect(again.roads[0].id==read.roads[0].id and again.roads[1].id==read.roads[1].id,"stable source-derived road IDs")
	var unknown_data := {"pcg_units":"m","roads":[],"features":[{"type":"Feature","id":"unknown","properties":{"bridge":"yes"},"geometry":{"type":"LineString","coordinates":[[0,0],[10,0]]}}]}
	var unknown := Importer.read(unknown_data,src,"unknown")
	expect(unknown.roads.size()==1 and unknown.roads[0].source.height_status=="unknown" and not unknown.issues.is_empty(),"unknown bridge height disclosed without inventing elevation")
	var geo := Source.new()
	var world := {"roads":[],"features":[{"type":"Feature","id":"world-road","properties":{"highway":"residential"},"geometry":{"type":"LineString","coordinates":[[120.,30.],[120.001,30.]]}}]}
	var geographic := Importer.read(world,geo,"world")
	expect(geographic.roads.size()==1 and not geo.origin.is_empty() and geographic.roads[0].points[1].x>90.,"road-only WGS84 source establishes local origin")
	var plan := PCGBuildingPlan.new()
	var manual := PCGGroundRoad.new()
	manual.id=&"manual"; manual.points=PackedVector2Array([Vector2(50,0),Vector2(60,0)])
	plan.ground_roads.append(manual)
	var merged := Importer.merge(plan,read.roads,true)
	expect(merged.ground_roads.size()==4 and merged.ground_roads.has(manual)==false and merged.ground_roads[0].source.is_empty(),"replace keeps manual road and adds imports to a copy")
	var repeated := Importer.merge(merged,again.roads,false)
	expect(repeated.ground_roads.size()==4,"repeat import updates rather than duplicates")
	var edited := repeated.ground_roads.filter(func(road): return road.source.get("id","")=="viaduct")[0].duplicate(true) as PCGGroundRoad
	edited.heights[0]=9.
	var applied := Roads.apply(repeated,edited,"protect")
	expect(applied.ok and applied.plan.ground_roads.filter(func(road): return road.id==edited.id)[0].source.get("manual_edit",false),"manual height edit marked on imported road")
	var protected := Importer.merge(applied.plan,again.roads,true)
	var kept: Array = protected.ground_roads.filter(func(road): return road.id==edited.id)
	expect(protected.ground_roads.size()==4 and kept.size()==1 and kept[0].heights[0]==9.,"reimport preserves manually adjusted height")
	var encoded := Doc.encode(protected)
	var decoded := PCGBuildingPlan.new()
	expect(Doc.decode(encoded,decoded) and decoded.ground_roads.size()==4,"imported road document round trip")
	print("ROAD_IMPORT: %s checks=%d failed=%d" % ["PASS" if failures==0 else "FAIL",checks,failures])
	quit(0 if failures==0 else 1)
