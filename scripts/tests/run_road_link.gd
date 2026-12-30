extends SceneTree

const Doc = preload("res://scripts/building/plan_document.gd")
const Roads = preload("res://scripts/building/road_controller.gd")
var errors := 0
var checks := 0
var events := []
var ui

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	checks += 1
	if not ok:
		errors += 1
		printerr("ROAD_LINK_FAIL: ",label)

func make_house(id: StringName,y: float) -> PCGBuildingFootprint:
	var f := PCGBuildingFootprint.new()
	f.id = id
	f.floors = 1
	f.floor_height = 3.
	f.polygon = PackedVector2Array([Vector2(-4,y),Vector2(4,y),Vector2(4,y+6),Vector2(-4,y+6)])
	return f

func make_road(id: StringName,y: float) -> PCGGroundRoad:
	var road := PCGGroundRoad.new()
	road.id = id
	road.points = PackedVector2Array([Vector2(-22,y),Vector2(22,y)])
	road.heights = PackedFloat32Array([0.,0.])
	return road

func run():
	var plan := PCGBuildingPlan.new()
	plan.footprints.assign([make_house(&"A",5.),make_house(&"B",-11.),make_house(&"C",25.)])
	var ground := make_road(&"avenue",0.)
	ground.source = {"id":"map-1","tag":"osm"}
	plan.ground_roads.append(ground)
	var bridge := make_road(&"bridge",9.)
	bridge.kind = "elevated"
	bridge.heights = PackedFloat32Array([6.,6.])
	plan.ground_roads.append(bridge)
	ui = load("res://scenes/building_workbench.tscn").instantiate()
	ui.plan = plan
	root.add_child(ui)
	await process_frame
	await process_frame
	ui.road_host.changes_committed.connect(func(id,ids,rev): events.append([id,ids,rev]))
	ui._select_footprint(&"A")
	var initial := Doc.revision(plan)
	var pitched := plan.footprints[0].duplicate(true) as PCGBuildingFootprint
	pitched.roof = {"type":"gable","rise":3.}
	check(Roads.intersects(pitched,bridge) and not Roads.intersects(plan.footprints[0],bridge),"include ridge in elevated constraint")
	ui._on_building_move_started(&"A")
	ui._on_building_moved(&"A",Vector2(0,-4))
	ui._on_building_move_finished(&"A")
	check(initial==Doc.revision(plan) and "avenue" in ui.status_label.text,"blocked drag never touches plan")
	ui._on_vertex_drag_started(&"A")
	plan.footprints[0].polygon[0] = Vector2(-4,1)
	ui._on_plan_edited(&"A")
	ui._on_vertex_drag_finished(&"A")
	check(initial==Doc.revision(plan) and "avenue" in ui.status_label.text,"outline rollback")
	ui._on_floors_changed(2)
	check(initial==Doc.revision(plan) and "bridge" in ui.status_label.text,"reject storey under viaduct")
	ui._on_floor_height_changed(5.6)
	check(initial==Doc.revision(plan) and "净空" in ui.status_label.text,"reject height under viaduct")
	ui._on_building_move_started(&"A")
	ui._on_building_moved(&"A",Vector2(1,0))
	ui._on_building_move_finished(&"A")
	check(initial!=Doc.revision(plan),"legal move accepted")
	ui.undo_redo.undo()
	check(initial==Doc.revision(plan),"undo only legal move")
	ui._on_road_selected(1)
	ui.road_policy.select(1)
	ui.road_policy.item_selected.emit(1)
	ui.road_width_spin.value = 12.
	check(ui.road_preview_result.ok and ui.road_preview_result.moved.size()==2 and initial==Doc.revision(plan),"widening affects both sides only")
	plan.master_seed += "-drift"
	ui._apply_road()
	check(plan.ground_roads[0].width==6. and events.is_empty() and "预览" in ui.status_label.text,"changed host invalidates preview")
	plan.master_seed = "fantasy-city-v1"
	plan.map_data = {"sources":{"B":{"locks":["position"]}}}
	ui._preview_road()
	check(not ui.road_preview_result.ok and ui.road_apply.disabled,"locked B prevents whole transaction")
	ui._apply_road()
	check(events.is_empty() and plan.footprints[0].polygon[0]==Vector2(-4,5),"A also remains unchanged")
	plan.map_data = {}
	ui._preview_road()
	var unchanged := plan.footprints[2].semantic_data()
	ui._apply_road()
	await process_frame
	var saved := Doc.revision(plan)
	check(saved!=initial and plan.ground_roads[0].width==12. and plan.ground_roads[0].source.get("manual_edit",false),"apply and mark imported road")
	check(events.size()==1 and events[0][0]==&"avenue" and events[0][1].size()==2 and events[0][2]==saved,"one change notification")
	check(plan.footprints[2].semantic_data()==unchanged,"untouched building")
	check(not Roads.intersects(plan.footprints[0],plan.ground_roads[0]) and not Roads.intersects(plan.footprints[1],plan.ground_roads[0]),"both sides clear")
	ui._history_step(false)
	check(Doc.revision(plan)==initial and ui.road_candidate==null,"toolbar undo restores buildings and road")
	ui._history_step(true)
	check(Doc.revision(plan)==saved,"single redo complete")
	var path := "user://road-pilot-link-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	var error := Doc.save(plan,ui.catalog,path)
	check(error=="","save "+error)
	if error=="":
		var loaded := Doc.read(ui.catalog,path)
		check(loaded.error=="" and Doc.revision(loaded.plan)==saved,"roundtrip")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	ui._on_road_selected(1)
	var positions := [plan.footprints[0].polygon,plan.footprints[1].polygon]
	ui._delete_road()
	check(plan.ground_roads.size()==1 and plan.ground_roads[0].id==&"bridge" and positions==[plan.footprints[0].polygon,plan.footprints[1].polygon],"delete by ID leaves buildings")
	ui.undo_redo.undo()
	check(Doc.revision(plan)==saved,"undo delete")
	ui.queue_free()
	await process_frame
	print("ROAD_LINK: %s checks=%d" % ["PASS" if errors==0 else "FAIL",checks])
	quit(errors)
