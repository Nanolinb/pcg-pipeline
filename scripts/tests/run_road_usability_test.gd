extends SceneTree

const RoadGizmos = preload("res://scripts/building/road_gizmos.gd")
var checks := 0
var failures := 0
var ui

func _initialize():
	call_deferred("run")

func expect(value: bool,label: String):
	checks += 1
	if not value:
		failures += 1
		printerr("ROAD_USABILITY_FAIL: ",label)

func fixture() -> PCGBuildingPlan:
	var plan := PCGBuildingPlan.new()
	var f := PCGBuildingFootprint.new()
	f.id=&"ImpactHouse"; f.floors=1; f.floor_height=2.6
	f.polygon=PackedVector2Array([Vector2(-5,-4),Vector2(5,-4),Vector2(5,4),Vector2(-5,4)])
	plan.footprints.append(f)
	return plan

func road() -> PCGGroundRoad:
	var road := PCGGroundRoad.new()
	road.id=&"impact_road"
	road.points=PackedVector2Array([Vector2(-12,0),Vector2(12,0)])
	road.heights=PackedFloat32Array([0.,0.])
	road.width=5.
	return road

func run():
	ui=load("res://scenes/building_workbench.tscn").instantiate()
	ui.plan=fixture()
	root.add_child(ui)
	await process_frame
	ui.road_candidate=road()
	ui.road_policy.select(0)
	ui._preview_road()
	expect(not ui.road_preview_result.ok and not ui.road_preview_result.conflicts.is_empty(),"protect reports conflict")
	expect(ui.plan_editor.road_preview_impacts.size()==1,"conflict has impact preview data")
	expect(ui.road_apply.disabled,"conflict cannot apply")
	expect(ui.plan.ground_roads.is_empty(),"conflict preview does not mutate plan")
	ui.road_policy.select(1)
	ui._preview_road()
	expect(ui.road_preview_result.ok and ui.road_preview_result.moved.size()==1,"retreat preview moves only affected building")
	expect(ui.plan_editor.road_preview_impacts.size()==1 and ui.road_impact_root!=null,"top arrow and 3D target ghost data")
	ui._apply_road()
	await process_frame
	expect(ui.plan.ground_roads.size()==1,"road applies")
	expect(ui.road_candidate!=null and ui.road_candidate.id==&"impact_road","applied road stays selected for second edit")
	expect(ui.road_delete.visible and ui.road_apply.text=="更新道路" and ui.road_cancel.text.begins_with("结束编辑"),"second edit actions are explicit")
	expect(ui.road_list.selected==1,"saved road remains discoverable in list")
	var top_event := InputEventMouseButton.new()
	top_event.position=ui.plan_editor.global_position+ui.plan_editor.world_to_screen(Vector2(0,0))
	top_event.button_index=MOUSE_BUTTON_LEFT; top_event.pressed=true
	expect(ui._select_road_at_top(top_event),"top view direct road selection")
	var main_event := InputEventMouseButton.new()
	main_event.position=ui.camera.unproject_position(Vector3(0,0,0))
	main_event.button_index=MOUSE_BUTTON_LEFT; main_event.pressed=true
	var picked := RoadGizmos.pick_saved_road(ui.plan.ground_roads,ui.camera,main_event.position)
	expect(not picked.is_empty() and picked.road.id==&"impact_road","main view direct road selection")
	ui._delete_road()
	await process_frame
	expect(ui.plan.ground_roads.is_empty(),"delete saved road")
	ui.undo_redo.undo(); await process_frame
	expect(ui.plan.ground_roads.size()==1,"delete road undo")
	ui._clear_road_preview()
	expect(ui.road_impact_root.get_child_count()==0 and ui.plan_editor.road_preview_impacts.is_empty(),"cancel clears impact previews")
	ui.queue_free()
	await process_frame
	print("ROAD_USABILITY: %s checks=%d failed=%d" % ["PASS" if failures==0 else "FAIL",checks,failures])
	quit(0 if failures==0 else 1)
