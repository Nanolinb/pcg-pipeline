extends SceneTree
const Host = preload("res://scripts/building/road_host.gd")
const Doc = preload("res://scripts/building/plan_document.gd")
const Roads = preload("res://scripts/building/road_controller.gd")
var checks := 0
var errors := 0
var submitted := 0
var events := 0

func check(ok: bool, label: String):
	checks += 1
	if not ok:
		errors += 1
		printerr("ROAD_HOST_FAIL: ",label)

func _initialize():
	var plan := PCGBuildingPlan.new()
	var f := PCGBuildingFootprint.new()
	f.id = &"house"
	f.polygon = PackedVector2Array([Vector2.ZERO,Vector2(6,0),Vector2(6,6),Vector2(0,6)])
	plan.footprints.append(f)
	var legacy := Doc.encode(plan)
	var decoded := PCGBuildingPlan.new()
	check(not legacy.has("ground_roads") and Doc.decode(legacy,decoded) and Host.snapshot(decoded).roads.is_empty(),"legacy no roads")
	var road := PCGGroundRoad.new()
	road.id = &"main"
	road.points = PackedVector2Array([Vector2(-10,3),Vector2(15,3)])
	var original := Doc.revision(plan)
	var solve := func(state,candidate,_policy):
		state.buildings[0].polygon[0] = Vector2(90,90)
		candidate.width = 18.
		return {"moves":{&"house":Vector2(0,10)},"conflicts":[]}
	var hit := Roads.intersects_polygon
	var host := Host.new()
	host.changes_committed.connect(func(_r,ids,_rev):
		if ids==[&"house"]: events += 1)
	var submit := func(_plan):
		submitted += 1
		return true
	var result := Host.preview_changes(plan,road,"retreat",solve,hit)
	check(result.ok and result.plan.footprints[0].polygon[0]==Vector2(0,10),"valid candidate")
	check(Doc.revision(plan)==original and road.width==6.,"isolation")
	check(not Host.preview_changes(plan,road,"protect",solve,hit).ok,"reject unauthorized movement")
	plan.map_data = {"sources":{"house":{"locks":["position"]}}}
	check(not Host.preview_changes(plan,road,"retreat",solve,hit).ok,"lock")
	check(host.commit_changes(plan,result,road,"retreat",solve,hit,submit)!="" and submitted==0,"reject stale preview")
	plan.map_data = {"reserved":[[[0,9],[7,9],[7,17],[0,17]]]}
	check(not Host.preview_changes(plan,road,"retreat",solve,hit).ok,"excluded zone")
	plan.map_data = {}
	check(host.commit_changes(plan,result,road,"retreat",solve,hit,func(_p):return false)!="" and events==0,"failed submit")
	check(host.commit_changes(plan,result,road,"retreat",solve,hit,submit)=="" and submitted==1 and events==1,"one submit and event")
	result.plan.master_seed = "bad"
	check(host.commit_changes(plan,result,road,"retreat",solve,hit,submit)!="" and submitted==1,"reject altered candidate")
	Host.cancel_preview(result)
	check(result.is_empty() and Doc.revision(plan)==original,"cancel")
	var existing := road.duplicate(true)
	existing.source = {"id":"a","tag":"map"}
	existing.points = PackedVector2Array([Vector2(-10,-5),Vector2(15,-5)])
	plan.ground_roads.append(existing)
	var edited := Host.preview_changes(plan,road,"retreat",solve,hit)
	check(edited.ok and edited.plan.ground_roads[0].source.get("manual_edit",false) and not existing.source.has("manual_edit"),"retain map ownership")
	print("ROAD_HOST: %s checks=%d" % ["PASS" if errors==0 else "FAIL",checks])
	quit(errors)
