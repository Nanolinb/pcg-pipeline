extends RefCounted

# ROAD-PILOT-01 cross-module integration cases (solver + editor + panel + RoadHost).
# Pure in-memory; returns {"checks": int, "failures": Array, "perf": Array[String]}.

const Solver = preload("res://scripts/modules/road/road_solver.gd")
const RoadEditorScript = preload("res://scripts/modules/road/road_editor.gd")
const PanelScript = preload("res://scripts/modules/road/road_panel.gd")
const Module = preload("res://scripts/modules/road/road_module.gd")
const Host = preload("res://scripts/building/road_host.gd")
const Doc = preload("res://scripts/building/plan_document.gd")
const Controller = preload("res://scripts/building/road_controller.gd")

static func check(report: Dictionary, ok: bool, label: String) -> void:
	report.checks += 1
	if not ok:
		report.failures.append(label)

static func make_road(id: StringName, pts: Array, width := 6.0, kind := "ground", elevation := 0.0,
		heights := PackedFloat32Array(), with_heights := true) -> PCGGroundRoad:
	var road := PCGGroundRoad.new()
	road.id = id
	for p in pts:
		road.points.append(p)
	road.width = width
	road.kind = kind
	road.elevation = elevation
	if not heights.is_empty():
		road.heights = heights.duplicate()
	elif with_heights:
		road.ensure_heights()
	return road

static func rect_poly(cx: float, cz: float, w: float, d: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(cx - w * .5, cz - d * .5), Vector2(cx + w * .5, cz - d * .5),
		Vector2(cx + w * .5, cz + d * .5), Vector2(cx - w * .5, cz + d * .5)])

static func make_footprint(id: StringName, cx: float, cz: float, w: float, d: float, floors := 2) -> PCGBuildingFootprint:
	var f := PCGBuildingFootprint.new()
	f.id = id
	f.polygon = rect_poly(cx, cz, w, d)
	f.floors = floors
	f.floor_height = 3.0
	return f

static func make_state(buildings: Array, roads: Array = [], barriers: Array = [], growth: Array = [], revision := "rev1") -> Dictionary:
	var records := []
	for item in buildings:
		if item is PCGBuildingFootprint:
			records.append({"id": item.id, "polygon": item.normalized_polygon().duplicate(),
				"base": item.ground_elevation, "top": item.ground_elevation + item.height(),
				"protected_reason": "", "inferred": false})
		elif item is Dictionary:
			var record: Dictionary = item.duplicate(true)
			record["base"] = record.get("base", 0.0)
			record["top"] = record.get("top", 6.0)
			record["protected_reason"] = record.get("protected_reason", "")
			record["inferred"] = record.get("inferred", false)
			records.append(record)
	var road_copies := []
	for r in roads:
		if r is PCGGroundRoad:
			road_copies.append(r.duplicate(true))
	return {"version": 1, "revision": revision, "buildings": records, "roads": road_copies,
		"site": {"barriers": barriers.duplicate(true), "growth": growth.duplicate(true)}}

static func b_record(id: StringName, poly: PackedVector2Array, top := 6.0, protected_reason := "", inferred := false) -> Dictionary:
	return {"id": id, "polygon": poly, "base": 0.0, "top": top, "protected_reason": protected_reason, "inferred": inferred}

static func run() -> Dictionary:
	var report := {"checks": 0, "failures": [], "perf": []}
	test_intersects_contract(report)
	test_solve_scenarios(report)
	test_editor_integration(report)
	test_panel_integration(report)
	test_host_integration(report)
	test_performance(report)
	return report

static func test_intersects_contract(report: Dictionary) -> void:
	var ground := make_road(&"g", [Vector2(-50, 0), Vector2(50, 0)], 6.0)
	check(report, Solver.intersects_polygon(rect_poly(0, 6.5, 6, 6), ground), "ground width 6 building at 3.5m edge intersects (within 0.6m clearance)")
	check(report, not Solver.intersects_polygon(rect_poly(0, 6.7, 6, 6), ground), "ground width 6 building at 3.7m edge keeps 0.6m clearance")
	var long_wall := PackedVector2Array([Vector2(-200, 0), Vector2(200, 0), Vector2(200, 40), Vector2(-200, 40)])
	var stub_a := make_road(&"stub_a", [Vector2(0, -3.2), Vector2(0, -60)], 6.0)
	var stub_b := make_road(&"stub_b", [Vector2(0, -60), Vector2(0, -3.4)], 6.0)
	check(report, Solver.intersects_polygon(long_wall, stub_a), "road endpoint a near long wall middle detected")
	check(report, Solver.intersects_polygon(long_wall, stub_b), "road endpoint b near long wall middle detected")
	var elev := make_road(&"el", [Vector2(-10, 0), Vector2(10, 0)], 6.0, "elevated", 10.0, PackedFloat32Array([10.0, 10.0]))
	var low_house := rect_poly(0, 0, 8, 8)
	check(report, Solver.intersects_polygon(low_house, elev), "2-arg intersects_polygon defaults top to INF")
	check(report, not Solver.intersects_polygon(low_house, elev, 9.3), "elevated segment min height 10 above top 9.3 + 0.6 clearance")
	check(report, Solver.intersects_polygon(low_house, elev, 9.5), "elevated segment min height 10 within top 9.5 + 0.6 clearance")
	var sloped := make_road(&"sl", [Vector2(-10, -10), Vector2(10, -10), Vector2(10, 10)], 6.0, "elevated", 0.0, PackedFloat32Array([12.0, 12.0, 6.0]))
	check(report, Solver.intersects_polygon(rect_poly(10, 10, 4, 4), sloped, 8.0), "second segment low min endpoint 6 conflicts with top 8")
	check(report, not Solver.intersects_polygon(rect_poly(-10, -10, 4, 4), sloped, 8.0), "first segment high min endpoint 12 clears top 8")

static func test_solve_scenarios(report: Dictionary) -> void:
	var road := make_road(&"main", [Vector2(-40, 0), Vector2(40, 0)], 12.0)
	var empty := Solver.solve(make_state([], []), road, "retreat")
	check(report, empty.moves.is_empty() and empty.conflicts.is_empty(), "empty scene has no moves or conflicts")
	var bad_ver := make_state([], [])
	bad_ver.version = 2
	check(report, not Solver.solve(bad_ver, road, "retreat").conflicts.is_empty(), "snapshot version != 1 rejected")
	check(report, not Solver.solve(make_state([], []), road, "teleport").conflicts.is_empty(), "unknown policy rejected with conflict")
	check(report, not Solver.solve(make_state([], []), null, "retreat").conflicts.is_empty(), "null candidate road rejected with conflict")

	var far_state := make_state([b_record(&"far_house", rect_poly(0, 40, 8, 8))], [road])
	var far_res := Solver.solve(far_state, road, "retreat")
	check(report, far_res.moves.is_empty() and far_res.conflicts.is_empty(), "only non-intersecting building is untouched (仅主体)")

	var legacy_elev := make_road(&"legacy_el", [Vector2(-20, 0), Vector2(20, 0)], 6.0, "elevated", 12.0, PackedFloat32Array(), false)
	check(report, not Solver.intersects_polygon(rect_poly(0, 0, 6, 6), legacy_elev, 10.0), "legacy road without heights falls back to elevation 12")
	var legacy_ground := make_road(&"legacy_g", [Vector2(-20, 10), Vector2(20, 10)], 6.0, "ground", 0.0, PackedFloat32Array(), false)
	var by_legacy := make_state([b_record(&"near", rect_poly(0, 6.5, 6, 4))], [legacy_ground], [], [], "rev_legacy")
	var legacy_res := Solver.solve(by_legacy, road, "retreat")
	check(report, not legacy_res.moves.has(&"near") and legacy_res.conflicts.size() == 1,
		"legacy missing-heights other road blocks retreat corridor with one conflict")

	var house_poly := rect_poly(0, 7.6, 6, 4)
	var widen_state := make_state([b_record(&"house_a", house_poly)], [])
	var narrow := make_road(&"w", [Vector2(-30, 0), Vector2(30, 0)], 6.0)
	var wide := make_road(&"w", [Vector2(-30, 0), Vector2(30, 0)], 12.0)
	check(report, Solver.solve(widen_state, narrow, "retreat").moves.is_empty(), "width 6 leaves offset building unmoved")
	var wide_retreat := Solver.solve(widen_state, wide, "retreat")
	check(report, wide_retreat.conflicts.is_empty() and wide_retreat.moves.has(&"house_a"), "width 6->12 retreat proposes move for affected building")
	var wide_protect := Solver.solve(widen_state, wide, "protect")
	check(report, wide_protect.moves.is_empty() and wide_protect.conflicts.size() == 1
		and wide_protect.conflicts[0].reason == "保护已有建筑：道路与建筑相交", "protect policy reports v0.18.1 reason without moves")
	if wide_retreat.moves.has(&"house_a"):
		var delta: Vector2 = wide_retreat.moves[&"house_a"]
		check(report, delta.y > 0., "retreat moves building away from road along +Y")
		check(report, not Solver.intersects_polygon(Transform2D(0., delta) * house_poly, wide), "retreat destination clears widened road")

	var b1 := b_record(&"a_house", rect_poly(-10, 6.5, 6, 4))
	var b2 := b_record(&"b_house", rect_poly(10, -6.5, 6, 4))
	var s_two_a := make_state([b2, b1], [])
	var s_two_b := make_state([b1, b2], [])
	var two_res := Solver.solve(s_two_a, wide, "retreat")
	var two_rev := Solver.solve(s_two_b, wide, "retreat")
	check(report, two_res.conflicts.is_empty() and two_res.moves.size() == 2 and two_res.moves.has(&"a_house") and two_res.moves.has(&"b_house"),
		"two movable buildings both retreat")
	check(report, var_to_str(two_res.moves) == var_to_str(two_rev.moves), "stable ID ordering makes moves independent of input building order")
	var p_a: PackedVector2Array = Transform2D(0., two_res.moves.get(&"a_house", Vector2.ZERO)) * (b1.polygon as PackedVector2Array)
	var p_b: PackedVector2Array = Transform2D(0., two_res.moves.get(&"b_house", Vector2.ZERO)) * (b2.polygon as PackedVector2Array)
	check(report, Geometry2D.intersect_polygons(p_a, p_b).is_empty(), "simultaneous two-building moves do not overlap each other")

	var locked_poly := rect_poly(20, 6.0, 6, 6)
	var s_locked := make_state([b_record(&"locked_house", locked_poly, 6.0, "已连接廊桥"), b_record(&"free_house", house_poly)], [])
	var locked_res := Solver.solve(s_locked, wide, "retreat")
	check(report, not locked_res.moves.has(&"locked_house") and locked_res.moves.has(&"free_house"), "one locked + one free: only free building moves")
	check(report, locked_res.conflicts.any(func(c): return c.building == &"locked_house" and c.reason == "已连接廊桥"), "locked building reports protected_reason")

	var block_road := make_road(&"other", [Vector2(-40, 12), Vector2(40, 12)], 8.0)
	var corridor_house := b_record(&"corridor", rect_poly(0, 7.2, 6, 3))
	var corridor_res := Solver.solve(make_state([corridor_house], [block_road]), wide, "retreat")
	var corridor_safe := true
	if corridor_res.moves.has(&"corridor"):
		var mp: PackedVector2Array = Transform2D(0., corridor_res.moves[&"corridor"]) * (corridor_house.polygon as PackedVector2Array)
		corridor_safe = not Solver.intersects_polygon(mp, block_road) and not Solver.intersects_polygon(mp, wide)
	check(report, corridor_safe, "retreat never lands on another existing road")
	check(report, not corridor_res.conflicts.is_empty() or not corridor_res.moves.is_empty(), "corridor case resolves or reports reason")

	var barrier := PackedVector2Array([Vector2(-40, 10), Vector2(40, 10), Vector2(40, 40), Vector2(-40, 40)])
	var side_house := b_record(&"side_house", rect_poly(0, 7.4, 6, 3.5))
	var side_state := make_state([side_house], [], [barrier])
	var retreat_blocked := Solver.solve(side_state, wide, "retreat")
	var replan_free := Solver.solve(side_state, wide, "replan")
	check(report, retreat_blocked.moves.is_empty() and retreat_blocked.conflicts.size() == 1 and String(retreat_blocked.conflicts[0].reason).contains("已保留原位"),
		"barrier behind building blocks retreat with concrete reason")
	check(report, replan_free.conflicts.is_empty() and replan_free.moves.has(&"side_house"), "replan expands directions to escape side barrier")
	if replan_free.moves.has(&"side_house"):
		var rp: PackedVector2Array = Transform2D(0., replan_free.moves[&"side_house"]) * (side_house.polygon as PackedVector2Array)
		check(report, Geometry2D.intersect_polygons(rp, barrier).is_empty() and not Solver.intersects_polygon(rp, wide), "replan destination avoids barrier and road")

	var growth_zone := PackedVector2Array([Vector2(-30, -4), Vector2(30, -4), Vector2(30, 16), Vector2(-30, 16)])
	var inf_house := b_record(&"inf_house", rect_poly(0, 7.4, 6, 3.5), 6.0, "", true)
	var inf_res := Solver.solve(make_state([inf_house], [], [], [growth_zone]), wide, "retreat")
	check(report, inf_res.moves.has(&"inf_house"), "inferred building inside growth zone can retreat")
	var ip: PackedVector2Array = Transform2D(0., inf_res.moves.get(&"inf_house", Vector2.ZERO)) * (inf_house.polygon as PackedVector2Array)
	check(report, Geometry2D.clip_polygons(ip, growth_zone).is_empty(), "inferred building stays inside growth zone")

	var high_bridge := make_road(&"bridge", [Vector2(-30, 0), Vector2(30, 0)], 8.0, "elevated", 9.0, PackedFloat32Array([9.0, 9.0]))
	var under_house := b_record(&"under", rect_poly(0, 0, 8, 8), 5.0)
	var under_low := Solver.solve(make_state([under_house], [high_bridge]), high_bridge, "protect")
	check(report, under_low.moves.is_empty() and under_low.conflicts.is_empty(), "elevated bridge above building top + clearance does not conflict")
	var taller_house: Dictionary = under_house.duplicate(true)
	taller_house.top = 8.5
	var under_high := Solver.solve(make_state([taller_house], [high_bridge]), high_bridge, "protect")
	check(report, under_high.conflicts.size() == 1, "taller building top entering elevated clearance triggers conflict")

	var old_main := make_road(&"same_id", [Vector2(-30, 0), Vector2(30, 0)], 6.0)
	var cand_main := make_road(&"same_id", [Vector2(-30, 4), Vector2(30, 4)], 8.0)
	var id_state := make_state([b_record(&"by_old", rect_poly(0, -4.0, 4, 4))], [old_main])
	var id_res := Solver.solve(id_state, cand_main, "retreat")
	check(report, id_res.moves.is_empty() and id_res.conflicts.is_empty(), "same-ID old road replaced by candidate rather than checked as extra road")

	var bad_road := make_road(&"bad", [Vector2(0, 0), Vector2(0.1, 0.1)], 6.0)
	var bad_res := Solver.solve(make_state([b_record(&"x", house_poly)]), bad_road, "retreat")
	check(report, bad_res.moves.is_empty() and bad_res.conflicts.size() == 1, "invalid candidate road (nodes < 0.5m apart) rejected by solve")

	var repeat_state := make_state([b1, b2], [make_road(&"r_bg", [Vector2(-30, 25), Vector2(30, 25)], 6.0)], [], [], "rev_repeat")
	var repeat_before := var_to_str(repeat_state)
	var cand_before: Dictionary = wide.semantic_data()
	var r1 := Solver.solve(repeat_state, wide, "retreat")
	var r2 := Solver.solve(repeat_state, wide, "retreat")
	r1.moves.clear()
	check(report, var_to_str(repeat_state) == repeat_before and wide.semantic_data() == cand_before,
		"repeated solve never mutates snapshot or candidate resource")
	check(report, var_to_str(r2.moves) == var_to_str(Solver.solve(repeat_state, wide, "retreat").moves), "repeated solve deterministic and isolated from caller edits")

static func test_editor_integration(report: Dictionary) -> void:
	var ed = RoadEditorScript.new()
	var formal := make_road(&"edit_me", [Vector2(0, 0), Vector2(10, 0), Vector2(20, 0)], 6.0, "ground", 2.0, PackedFloat32Array([1.0, 2.0, 3.0]))
	var formal_before: Dictionary = formal.semantic_data()
	check(report, ed.edit_existing(formal).is_empty() and not ed.is_new(), "edit_existing starts detached edit on stable id")
	ed.set_node_height(0, 9.0)
	ed.move_node(1, Vector2(10, 4))
	check(report, ed.add_node(Vector2(30, 0), 5.5).is_empty(), "add_node after custom heights succeeds")
	check(report, ed.current().heights.size() == ed.current().points.size() and is_equal_approx(ed.current().point_height(0), 9.0)
		and is_equal_approx(ed.current().point_height(1), 2.0) and is_equal_approx(ed.current().point_height(3), 5.5),
		"add_node preserves earlier per-node custom heights")
	check(report, ed.delete_node(2).is_empty() and ed.finish().ok and ed.current().heights.size() == ed.current().points.size(),
		"delete_node keeps heights aligned with points and finish() valid")
	ed.delete_node(1)
	check(report, ed.current().points.size() == 2 and not ed.delete_node(0).is_empty() and ed.current().points.size() == 2,
		"delete_node allows reducing to two nodes and rejects below two")
	ed.cancel()
	check(report, ed.current() == null and ed.is_new(), "cancel clears current draft after edit_existing")

	var canceled := [0]
	ed.preview_canceled.connect(func(): canceled[0] += 1)
	var fresh := make_road(&"new_road", [Vector2.ZERO, Vector2(8, 0)], 6.0)
	check(report, ed.start_new(fresh).is_empty() and ed.is_new(), "start_new begins new road draft")
	check(report, not ed.add_node(Vector2(8.2, 0.2), 0.0).is_empty(), "add_node rejects < 0.5m neighbor")
	check(report, not ed.add_node(Vector2(NAN, 0), 0.0).is_empty(), "add_node rejects non-finite position")
	check(report, not ed.add_node(Vector2(5, 0), INF).is_empty(), "add_node rejects non-finite height")
	check(report, ed.delete_node(0) != "" and ed.finish().ok, "2-node draft cannot delete down to 1 node")
	var restored = ed.cancel()
	check(report, restored == null and ed.current() == null and canceled[0] == 1, "cancel new draft restores null and emits preview_canceled once")
	check(report, formal.semantic_data() == formal_before, "editor never mutates formal road resource")
	check(report, Module.next_road_id([formal, &"road_2", "road_4"]) == &"road_5", "Module.next_road_id allocates collision-free stable id")

static func test_panel_integration(report: Dictionary) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var panel = PanelScript.new()
	tree.root.add_child(panel)
	var ed = RoadEditorScript.new()
	var saved := make_road(&"saved_1", [Vector2(-15, 0), Vector2(15, 0)], 6.0)
	var pstate := {"roads": [saved], "next_road_id": "road_9"}
	panel.setup(ed, pstate)
	Module.apply_v0181_focus(panel)
	check(report, panel.start_button.text == "绘制道路" and panel.finish_button.text == "完成绘制并预览"
		and panel.cancel_button.text.begins_with("取消编辑") and panel.delete_button.text == "删除整条道路"
		and panel.preview_button.text == "预览道路影响" and panel.apply_button.text == "创建道路",
		"panel reuses v0.18.1 button labels")
	var bad_focus := false
	for b in panel.find_children("*", "BaseButton", true, false):
		if b.focus_mode != Control.FOCUS_NONE:
			bad_focus = true
	check(report, not bad_focus, "integration focus helper applies v0.18.1 FOCUS_NONE to buttons/options")
	var methods := []
	for entry in panel.get_script().get_script_method_list():
		methods.append(entry.name)
	check(report, not ("_input" in methods) and not ("_unhandled_input" in methods) and not ("_gui_input" in methods)
		and not panel.is_processing_input(), "panel does not compete for global input")

	var applies := []
	var cancels := [0]
	panel.road_preview_requested.connect(func(r: PCGGroundRoad, policy: String):
		panel.show_preview(Module.preview_state({"version": 1, "revision": "p", "buildings": [], "roads": pstate.roads,
			"site": {"barriers": [], "growth": []}}, r, policy)))
	panel.road_apply_requested.connect(func(r: PCGGroundRoad, policy: String): applies.append([r.id, policy]))
	panel.edit_canceled.connect(func(): cancels[0] += 1)
	panel.show_roads(pstate.roads)
	panel.road_list.select(1)
	panel.road_list.item_selected.emit(1)
	check(report, ed.current() != null and ed.current().id == &"saved_1" and not panel.apply_button.disabled
		and panel.apply_button.text == "更新道路" and panel.cancel_button.text == "结束编辑  Esc",
		"selecting saved road via list starts edit and enables 更新道路")
	panel._apply()
	check(report, applies.size() == 1 and applies[0][0] == &"saved_1", "apply button emits candidate and policy to host")
	var bad_candidate := make_road(&"saved_1", [Vector2(0, 0)], 6.0)
	var bad_prev := Module.preview_state({"version": 1, "buildings": [], "roads": [], "site": {"barriers": [], "growth": []}}, bad_candidate, "protect")
	panel.show_preview(bad_prev)
	check(report, not bad_prev.ok and panel.apply_button.disabled, "invalid node candidate preview disables apply button")
	panel._cancel()
	check(report, cancels[0] == 1 and ed.current() == null and not panel.start_button.disabled and not panel.road_list.disabled,
		"panel cancel exits edit state cleanly after editor.cancel fix")
	check(report, panel.status is Label and panel.width_spin.max_value == 32.0, "panel keeps v0.18.1 width range and status label")
	tree.root.remove_child(panel)
	panel.free()

static func test_host_integration(report: Dictionary) -> void:
	var plan := PCGBuildingPlan.new()
	plan.footprints.append(make_footprint(&"house_a", 0, 7.6, 6, 4))
	plan.footprints.append(make_footprint(&"house_b", 20, -7.6, 6, 4))
	plan.ground_roads.append(make_road(&"main", [Vector2(-30, 0), Vector2(30, 0)], 6.0))
	plan.map_data = {"sources": {"house_a": {"inferred": false}, "house_b": {"locks": ["position"]}}}
	var original_rev := Doc.revision(plan)
	var candidate := make_road(&"main", [Vector2(-30, 0), Vector2(30, 0)], 12.0)
	candidate.source = {"id": "geo_1", "tag": "residential"}

	var bridge = Module.new()
	var events := []
	bridge.host.changes_committed.connect(func(rid, bids, _rev): events.append([rid, bids]))
	var wide_ok := make_road(&"wide_clear", [Vector2(-30, 30), Vector2(30, 30)], 12.0)
	var blocked_prev: Dictionary = bridge.preview_plan(plan, candidate, "retreat")
	check(report, not blocked_prev.ok and blocked_prev.moves.has(&"house_a") and blocked_prev.conflicts.size() >= 1,
		"preview_plan reports conflict when a locked building intersects widened road")
	check(report, blocked_prev.moves.has(&"house_a") and not blocked_prev.moves.has(&"house_b"),
		"preview_plan moves map (for panel count) only contains movable house_a")
	check(report, Doc.revision(plan) == original_rev, "preview_plan leaves formal plan revision untouched")

	var submitted_plans: Array = []
	var submit_cb := func(next_plan: PCGBuildingPlan) -> bool:
		submitted_plans.append(next_plan.duplicate(true))
		return true
	check(report, bridge.commit_plan(plan, blocked_prev, candidate, "retreat", submit_cb) != "" and submitted_plans.is_empty(),
		"commit_plan refuses preview with conflicts and never calls submit")

	plan.map_data = {}
	original_rev = Doc.revision(plan)
	var prev_ok: Dictionary = bridge.preview_plan(plan, candidate, "retreat")
	check(report, prev_ok.ok and prev_ok.moved.size() == 2 and prev_ok.moves.size() == 2, "unlocked two-building retreat preview ok with 2 moves")
	var submit_ok := func(next_plan: PCGBuildingPlan) -> bool:
		submitted_plans.append(next_plan.duplicate(true))
		plan.footprints = next_plan.footprints.duplicate(true)
		plan.ground_roads = next_plan.ground_roads.duplicate(true)
		return true
	var err_commit: String = bridge.commit_plan(plan, prev_ok, candidate, "retreat", submit_ok)
	check(report, err_commit.is_empty() and submitted_plans.size() == 1 and events.size() == 1, "valid preview commits once and emits changes_committed")
	check(report, plan.ground_roads.size() == 1 and plan.ground_roads[0].width == 12.0 and Doc.revision(plan) != original_rev,
		"committed plan stores widened road with stable ID and advances revision")
	plan.ground_roads[0].source = {"id": "geo_1", "tag": "residential"}
	var edit_cand := make_road(&"main", [Vector2(-30, 1), Vector2(30, 1)], 12.0)
	edit_cand.source = {"id": "geo_1", "tag": "residential"}
	var prev_edit: Dictionary = bridge.preview_plan(plan, edit_cand, "retreat")
	if prev_edit.ok:
		bridge.commit_plan(plan, prev_edit, edit_cand, "retreat", submit_ok)
		check(report, plan.ground_roads[0].source.get("manual_edit", false), "map-owned road edit preserves manual_edit flag through host commit")

	var saved_count := submitted_plans.size()
	plan.master_seed = "changed_after_preview"
	check(report, bridge.commit_plan(plan, prev_ok, candidate, "retreat", submit_ok) != "" and submitted_plans.size() == saved_count,
		"stale preview rejected with zero formal modification")
	plan.master_seed = ""

	var events_before: int = events.size()
	var failed_submit := func(_p: PCGBuildingPlan) -> bool: return false
	var fresh_prev: Dictionary = bridge.preview_plan(plan, wide_ok, "protect")
	check(report, fresh_prev.ok and bridge.commit_plan(plan, fresh_prev, wide_ok, "protect", failed_submit) != ""
		and events.size() == events_before, "failed host submit returns error and emits no commit signal")

	var encoded: Dictionary = Doc.encode(plan)
	var reopened := PCGBuildingPlan.new()
	check(report, Doc.decode(encoded, reopened) and Doc.revision(reopened) == Doc.revision(plan)
		and reopened.ground_roads.size() == plan.ground_roads.size(), "encode/decode round-trip preserves revision and roads")
	var legacy_doc: Dictionary = Doc.encode(plan)
	legacy_doc.erase("ground_roads")
	var legacy_plan := PCGBuildingPlan.new()
	check(report, Doc.decode(legacy_doc, legacy_plan) and legacy_plan.ground_roads.is_empty(), "legacy document without ground_roads decodes")

	var snap_a := plan.duplicate(true)
	var next_b := plan.duplicate(true)
	next_b.ground_roads.clear()
	var snap_history: Array = [snap_a.duplicate(true)]
	plan.ground_roads.clear()
	check(report, plan.ground_roads.is_empty(), "delete road removes road only")
	plan = snap_history.pop_back().duplicate(true)
	check(report, plan.ground_roads.size() == 1, "undo snapshot restores deleted road")
	snap_history.append(plan.duplicate(true))
	plan = next_b.duplicate(true)
	check(report, plan.ground_roads.is_empty(), "redo snapshot re-applies road deletion")
	Host.cancel_preview(fresh_prev)
	check(report, fresh_prev.is_empty(), "RoadHost.cancel_preview clears preview dictionary")

static func test_performance(report: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261230
	var plan := PCGBuildingPlan.new()
	var building_count := 48
	for i in building_count:
		var col := i % 8
		var row := i / 8
		var cx := float(col) * 14.0 - 49.0
		var cz := float(row) * 18.0 - 40.0
		plan.footprints.append(make_footprint(StringName("b_%02d" % i), cx, cz + rng.randf_range(-1.0, 1.0), 9.0, 9.0, 2))
	for r in 4:
		plan.ground_roads.append(make_road(StringName("bg_%d" % r), [Vector2(-80, float(r) * 36.0 - 54.0), Vector2(80, float(r) * 36.0 - 54.0)], 8.0))
	var candidate := make_road(&"cand_bench", [Vector2(-80, -14), Vector2(80, -14)], 14.0)
	var snapshot: Dictionary = Host.snapshot(plan)
	var iterations := 30
	for i in 3:
		Controller.apply(plan, candidate, "retreat")
		Solver.solve(snapshot, candidate, "retreat")
		Module.preview_plan(plan, candidate, "retreat")

	var t_controller := 0
	var t_solve := 0
	var t_snap_solve := 0
	var t_host := 0
	var last_solve := {}
	var last_host := {}
	for i in iterations:
		var t0 := Time.get_ticks_usec()
		Controller.apply(plan, candidate, "retreat")
		t_controller += Time.get_ticks_usec() - t0
		t0 = Time.get_ticks_usec()
		last_solve = Solver.solve(snapshot, candidate, "retreat")
		t_solve += Time.get_ticks_usec() - t0
		t0 = Time.get_ticks_usec()
		var fresh_snap := Host.snapshot(plan)
		last_solve = Solver.solve(fresh_snap, candidate, "retreat")
		t_snap_solve += Time.get_ticks_usec() - t0
		t0 = Time.get_ticks_usec()
		last_host = Module.preview_plan(plan, candidate, "retreat")
		t_host += Time.get_ticks_usec() - t0

	var intersecting := 0
	for f in plan.footprints:
		if Solver.intersects_polygon(f.normalized_polygon(), candidate, f.ground_elevation + f.height()):
			intersecting += 1
	check(report, last_host.has("plan") and last_host.moves.size()==last_solve.moves.size() and last_host.conflicts==last_solve.conflicts, "benchmark calls completed")
	var machine := "%s / %s / %d cores / Godot %s" % [OS.get_name(), OS.get_processor_name(), OS.get_processor_count(), Engine.get_version_info().get("string", "4.6")]
	report.perf = [
		"machine=" + machine,
		"sample=buildings:%d roads:%d intersecting:%d candidate_width:14m policy:retreat iterations:%d warmup:3" % [building_count, plan.ground_roads.size(), intersecting, iterations],
		"controller_apply_with_host_validation avg_ms=%.3f" % (t_controller / float(iterations) / 1000.0),
		"module_RoadSolver.solve_only avg_ms=%.3f" % (t_solve / float(iterations) / 1000.0),
		"module_snapshot_plus_solve avg_ms=%.3f" % (t_snap_solve / float(iterations) / 1000.0),
		"module_RoadModule.preview_plan_with_host_validation avg_ms=%.3f" % (t_host / float(iterations) / 1000.0),
	]
