extends SceneTree

var failures := PackedStringArray()
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var catalog := PCGBuildingComponentCatalog.new()
	catalog.load_from("res://assets/building_components")
	_check(catalog.errors.is_empty(), "标准组件应无加载错误")
	_check(catalog.definitions.size() == 15, "应加载十五份标准组件（含工业附着、开合机库门和空调外机）")
	var inspector := PCGAssetMeshInspector.new()
	var debug_shell: Dictionary = PCGBuildingMeshFactory.thick_shell(PackedVector2Array([
		Vector2(-2, -2), Vector2(2, -2), Vector2(2, 2), Vector2(-2, 2),
	]), 5.0, 0.18, [])
	_check(inspector.inspect_mesh(debug_shell["combined"])["ok"], "无窗矩形厚墙必须封闭")
	var debug_open: Dictionary = PCGBuildingMeshFactory.thick_shell(PackedVector2Array([
		Vector2(-2, -2), Vector2(2, -2), Vector2(2, 2), Vector2(-2, 2),
	]), 5.0, 0.18, [{"edge_index": 0, "s0": 1.0, "s1": 2.0, "y0": 1.0, "y1": 2.0, "depth": 0.18, "open": true}])
	_check(inspector.inspect_mesh(debug_open["combined"])["ok"], "带贯通窗的矩形厚墙必须封闭")
	for definition in catalog.definitions:
		var inspection := inspector.inspect_mesh(definition.get_mesh())
		_check(inspection["ok"], "组件 Mesh 应封闭且无退化面：%s / %s" % [definition.id, inspection["errors"]])
		_check(inspection["stats"]["uv0_present"] and inspection["stats"]["normals_present"], "组件应具备 UV0 和法线：%s" % definition.id)
	var plan := PCGBuildingPlan.demo()
	_check(plan.validation_errors().is_empty(), "演示平面应通过校验")
	var generator := PCGBuildingGenerator.new()
	var result := generator.build_plan(plan, catalog)
	_check(result["errors"].is_empty(), "完整平面应成功生成：%s" % [result["errors"]])
	_check(result["buildings"].size() == 3, "演示应生成三栋建筑")
	_check(result["stats"]["components"] > 40, "立面与屋顶应实际实例化标准组件")
	_check(result["stats"]["triangles"] > 1000, "输出应包含实际三角网格")
	var digest: String = result["stats"]["digest"]
	var second := generator.build_plan(plan, catalog)
	_check(second["stats"]["digest"] == digest, "同输入的语义摘要必须一致")
	_check(second["stats"]["components"] == result["stats"]["components"], "同输入的组件数量必须一致")
	_check(second["stats"]["triangles"] == result["stats"]["triangles"], "同输入的三角统计必须一致")
	for building in result["buildings"]:
		var body := building.get_node("DerivedSolid") as MeshInstance3D
		var inspection := inspector.inspect_mesh(body.mesh)
		_check(inspection["ok"], "挤出主体必须封闭且无退化面：%s / %s" % [building.name, inspection["errors"]])
		_check(_signed_volume(body.mesh) < 0.0, "主体应使用 Godot 朝外绕序：%s" % building.name)
		var interior := building.get_node_or_null("InteriorStructure") as Node3D
		_check(interior != null and interior.get_child_count() > 0
			and is_equal_approx(float(interior.get_child(0).get_meta("wall_inset", 0.0)), 0.18),
			"独立建筑必须生成按墙厚内缩的楼板：%s" % building.name)
		var outer := building.get_node_or_null("OuterWalls") as MeshInstance3D
		var inner := building.get_node_or_null("InnerWalls") as MeshInstance3D
		var reveals := building.get_node_or_null("WallRevealsAndCaps") as MeshInstance3D
		_check(outer != null and inner != null and reveals != null
			and outer.get_meta("wall_role") == &"exterior" and inner.get_meta("wall_role") == &"interior"
			and outer.material_override != inner.material_override
			and int(building.get_meta("open_window_count", 0)) > 0,
			"厚墙必须拆分内外墙节点、材质角色并包含贯通开启窗洞：%s" % building.name)
	var connector := PCGSkybridgeConnector.new()
	connector.id = &"wall_probe"
	connector.building_id = &"house_l"
	connector.edge_index = 1
	connector.floor = 1
	plan.connectors.append(connector)
	var opened := generator.build_building(plan.get_footprint(&"house_l"), plan.master_seed, catalog,
		plan.footprints, plan.facade_exclusions_for(&"house_l"), plan, plan.connectors_for_building(&"house_l"))
	var opened_body := opened["root"].get_node_or_null("DerivedSolid") as MeshInstance3D
	_check(opened_body != null and opened_body.mesh != null and inspector.inspect_mesh(opened_body.mesh)["ok"],
		"带廊桥门洞时主体墙面必须生成且保持封闭：%s" % [inspector.inspect_mesh(opened_body.mesh)["errors"] if opened_body != null else "无主体"])
	opened["root"].free()
	plan.connectors.clear()
	var role_counts := _role_counts(result["root"])
	_check(role_counts.get(DefinitionRole("DOOR"), 0) == 2, "两栋建筑应保留单门入口")
	_check(role_counts.get(DefinitionRole("DOUBLE_DOOR"), 0) == 1, "主建筑应使用带遮阳顶的双门入口")
	_check(role_counts.get(DefinitionRole("WINDOW"), 0) > 20, "立面应生成窗户阵列")
	_check(role_counts.get(DefinitionRole("PARAPET"), 0) == 14, "女儿墙应覆盖全部轮廓边")
	_check(role_counts.get(DefinitionRole("ROOF_HATCH"), 0) == 3, "每栋建筑应有屋顶组件")
	_check(role_counts.get(DefinitionRole("ROOF_DRYING_RACK"), 0) == 1, "只有同时容纳检修屋和晾衣架的屋顶才生成晾衣架")
	_check(role_counts.get(DefinitionRole("BALCONY"), 0) >= 3, "每栋建筑应至少有一个小阳台")
	var component_ids := _meta_counts(result["root"], "component_id")
	_check(component_ids.get(&"window_drying_rod_basic", 0) > 0, "立面应包含空晾衣杆")
	_check(component_ids.get(&"window_drying_clothes_basic", 0) > 0, "立面应包含带衣服的晾衣杆")
	_check(_decoration_overlap_count(result["root"], generator, catalog) == 0, "门、窗、阳台和立面装饰不得互相重叠")
	_check(_decorations_have_valid_hosts(result["root"]), "装饰必须依附于实际通过检查的宿主窗户")
	var corner_polygon := plan.get_footprint(&"house_l").normalized_polygon()
	_check(not generator._corner_clearance(corner_polygon, 2, 0.02, catalog.get_definition(&"window_basic")), "凹角附近的窗户必须被净空规则拒绝")
	_check(not _entrances_hit_other_buildings(result["root"], plan, generator, catalog), "入口及遮阳顶不得插入其他建筑")
	_check(_roof_racks_fit(result["root"], plan, generator, catalog), "晾衣架完整占地不得穿出女儿墙或碰到检修屋")
	_check(_canopy_supports_reach_wall(catalog), "遮阳棚与大门遮阳顶的支撑杆必须连接墙面和棚体外缘")
	_check(_shallow_planters(catalog), "窗下花盆台必须浅且包含植物")
	_check(_planters_aligned_with_sills(result["root"], catalog), "花盆台必须贴近宿主窗台下方")
	_check(_clothes_rods_near_sills(result["root"], catalog), "带衣物的晾衣杆必须位于窗台附近而不是窗中")
	_check(component_ids.get(&"air_conditioner_basic", 0) > 0, "默认立面应包含独立空调外机")
	_check(_air_conditioners_fit_hosts(result["root"], catalog), "空调外机必须按独立窗台锚点挂载")
	var no_ac := plan.get_footprint(&"house_l").duplicate(true) as PCGBuildingFootprint
	no_ac.decoration_rules = no_ac.default_decoration_rules()
	for rule in no_ac.decoration_rules:
		if rule.component_id == &"air_conditioner_basic":
			rule.enabled = false
	var no_ac_result := generator.build_building(no_ac, plan.master_seed, catalog, plan.footprints)
	_check(no_ac_result["errors"].is_empty() and _meta_counts(no_ac_result["root"], "component_id").get(&"air_conditioner_basic", 0) == 0,
		"停用空调类型后不得生成空调外机")
	var all_ac := no_ac.duplicate(true) as PCGBuildingFootprint
	for rule in all_ac.decoration_rules:
		if rule.component_id == &"air_conditioner_basic":
			rule.enabled = true
			rule.probability = 1.0
	var all_ac_result := generator.build_building(all_ac, plan.master_seed, catalog, plan.footprints)
	_check(all_ac_result["errors"].is_empty() and _meta_counts(all_ac_result["root"], "component_id").get(&"air_conditioner_basic", 0) > 0,
		"空调密度设为 100% 后必须恢复独立生成")
	var baseline_ids := _meta_counts(no_ac_result["root"], "component_id")
	var full_ids := _meta_counts(all_ac_result["root"], "component_id")
	baseline_ids.erase(&"air_conditioner_basic")
	full_ids.erase(&"air_conditioner_basic")
	_check(baseline_ids == full_ids, "调整空调分布不得改变其他装饰的确定性布局：%s / %s" % [baseline_ids, full_ids])
	no_ac_result["root"].free()
	all_ac_result["root"].free()
	var tiny := PCGBuildingFootprint.new()
	tiny.id = &"tiny_roof"
	tiny.polygon = PackedVector2Array([Vector2(-0.55, -0.55), Vector2(0.55, -0.55), Vector2(0.55, 0.55), Vector2(-0.55, 0.55)])
	var tiny_result := generator.build_building(tiny, plan.master_seed, catalog)
	_check(_role_counts(tiny_result["root"]).get(DefinitionRole("ROOF_DRYING_RACK"), 0) == 0, "明显过小的屋顶不得生成晾衣架")
	tiny_result["root"].free()
	plan.get_footprint(&"house_l").window_component_id = &"missing_window"
	var invalid := generator.build_plan(plan, catalog)
	_check(invalid["root"] == null and not invalid["errors"].is_empty(), "缺失组件必须拒绝生成且不留半份结果")
	plan.get_footprint(&"house_l").window_component_id = &"window_basic"
	plan.get_footprint(&"house_l").polygon = PackedVector2Array([
		Vector2.ZERO, Vector2(2.0, 2.0), Vector2(0.0, 2.0), Vector2(2.0, 0.0),
	])
	_check(not plan.validation_errors().is_empty(), "自交平面必须被校验拦截")
	plan = PCGBuildingPlan.demo()

	# 完整生成必须与增量路径同源：结合点避让与门洞裁切在 build_plan 中同样生效。
	var connected := PCGBuildingPlan.demo()
	var plan_connector := PCGSkybridgeConnector.new()
	plan_connector.id = &"conn_plan"
	plan_connector.building_id = &"house_l"
	plan_connector.edge_index = 1
	plan_connector.edge_t = 0.5
	plan_connector.floor = 1
	connected.connectors.append(plan_connector)
	var connected_result := generator.build_plan(connected, catalog)
	_check(connected_result["errors"].is_empty(), "带结合点的平面应通过完整生成")
	var connected_l: Node3D = null
	for building in connected_result["buildings"]:
		if building.get_meta("footprint_id") == &"house_l":
			connected_l = building
	_check(connected_l != null and _edge_floor_windows(connected_l, 1, 1) == 0,
		"完整生成必须与增量路径一样避让结合点开间")
	var plain_l := generator.build_building(PCGBuildingPlan.demo().get_footprint(&"house_l"), "seed", catalog)
	var plain_triangles := _mesh_triangles(plain_l["root"].get_node("DerivedSolid").mesh)
	var cut_triangles := _mesh_triangles(connected_l.get_node("DerivedSolid").mesh)
	_check(cut_triangles > plain_triangles, "完整生成必须在结合点处裁切门洞（内凹洞道）")
	plain_l["root"].free()
	var plan_doorway_frames := 0
	for child in connected_l.get_node("StandardComponents").get_children():
		var frame_role: int = int(child.get_meta("component_role", -1))
		if frame_role == DefinitionRole("DOOR") or frame_role == DefinitionRole("DOUBLE_DOOR"):
			plan_doorway_frames += 1
	_check(plan_doorway_frames == 1, "完整生成下建筑侧只保留自身入口，门套由廊桥侧生成")
	connected_result["root"].free()

	# 基准标高不得从一次构建泄漏到后续调用。
	var sloped := PCGBuildingPlan.demo()
	sloped.terrain_slope = Vector2(0.14, 0.08)
	var sloped_result := generator.build_plan(sloped, catalog)
	_check(sloped_result["errors"].is_empty(), "斜坡平面应成功生成")
	var probe := generator._component_bounds(catalog.get_definition(&"window_basic"),
		Transform3D(Basis.IDENTITY, Vector3.ZERO), Vector3.ONE)
	var probe_local := catalog.get_definition(&"window_basic").get_mesh().get_aabb().position.y
	_check(is_equal_approx(probe.position.y, probe_local),
		"构建结束后基准标高不得泄漏到后续 _component_bounds 调用")
	sloped_result["root"].free()

	# 入口 bay 与窗口排布同源：未遮挡时门落在统一推导的开间中心。
	var door_def: PCGBuildingComponentDefinition = catalog.get_definition(&"double_door_canopy_basic")
	var window_def: PCGBuildingComponentDefinition = catalog.get_definition(&"window_basic")
	var entrance_polygon := PCGBuildingPlan.demo().get_footprint(&"house_l").normalized_polygon()
	var entrance_info := generator._choose_entrance(entrance_polygon, door_def, window_def, &"house_l", [], 0.0)
	var plain_build := generator.build_building(PCGBuildingPlan.demo().get_footprint(&"house_l"), "seed", catalog)
	var entrance_door: MeshInstance3D = null
	for child in plain_build["root"].get_node("StandardComponents").get_children():
		if int(child.get_meta("component_role", -1)) == DefinitionRole("DOUBLE_DOOR"):
			entrance_door = child
	var entrance_edge: int = entrance_info["edge"]
	var ea: Vector2 = entrance_polygon[entrance_edge]
	var eb: Vector2 = entrance_polygon[(entrance_edge + 1) % entrance_polygon.size()]
	var door_origin: Vector3 = entrance_door.transform.origin
	var door_t := (Vector2(door_origin.x, door_origin.z) - ea).dot(eb - ea) / (eb - ea).length_squared()
	var entrance_spacing := maxf(window_def.size.x * 1.75, 1.25)
	var entrance_bays := int(floor((eb - ea).length() / entrance_spacing))
	var expected_t := (float(entrance_info["bay"]) + 0.5) / float(entrance_bays)
	_check(entrance_door != null and absf(door_t - expected_t) < 0.02,
		"入口门必须落在与窗口同一套推导的开间中心")
	plain_build["root"].free()

	# 入口边被结合点遮挡时，门改放到重排后的真实开间（旧实现因间距公式不一致会丢门）。
	var blocked_fp := PCGBuildingPlan.demo().get_footprint(&"house_l")
	var blocked_conn := PCGSkybridgeConnector.new()
	blocked_conn.id = &"conn_block"
	blocked_conn.building_id = &"house_l"
	blocked_conn.edge_index = entrance_edge
	blocked_conn.edge_t = 0.2
	blocked_conn.floor = 0
	var blocked_result := generator.build_building(blocked_fp, "seed", catalog, [],
		[blocked_conn.exclusion(blocked_fp)], null, [blocked_conn])
	var blocked_doors := 0
	for child in blocked_result["root"].get_node("StandardComponents").get_children():
		if int(child.get_meta("component_role", -1)) == DefinitionRole("DOUBLE_DOOR"):
			blocked_doors += 1
	_check(blocked_result["errors"].is_empty() and blocked_doors == 1,
		"入口边被结合点遮挡时，入口门仍应落在重排后的真实开间（门套由廊桥侧生成）")
	blocked_result["root"].free()

	var scene: PackedScene = load("res://scenes/building_workbench.tscn")
	var workbench := scene.instantiate()
	root.add_child(workbench)
	await process_frame
	await physics_frame
	_check(workbench.building_nodes.size() == 3, "工作台应显示三栋可编辑建筑")
	_check(workbench.catalog.definitions.size() == 15, "工作台应显示完整标准组件库")
	_check(not workbench._mode_buttons.has(PCGBuildingPlanEditor.InteractionMode.FOOTPRINT),
		"旧建筑主体平面模式按钮应被页签替代")
	_check(workbench.footprint_tab_button.button_pressed and not workbench.skybridge_tab_button.button_pressed,
		"一级分类默认应互斥选中建筑")
	_check(workbench.menu.buttons.size() == 8 and workbench.menu.pages.size() == 8
		and workbench.menu.pages.building.visible and not workbench.menu.pages.roof.visible,
		"八个固定分类应只显示当前二级工具")
	_check(workbench.floors_spin.is_visible_in_tree() and not workbench.attachment_panel.is_visible_in_tree()
		and not workbench.tension_spin.is_visible_in_tree() and not workbench.road_width_spin.is_visible_in_tree(),
		"右侧默认只显示当前建筑属性")
	_check(not workbench.interior_button.disabled, "选中建筑后内部结构入口必须激活")
	workbench._select_footprint(&"")
	_check(workbench.interior_button.disabled, "未选中建筑时内部结构入口必须为灰色")
	workbench._select_footprint(&"house_l")
	_check(workbench.decoration_panel.get_child_count() > 0, "选中建筑后应显示独立窗外装饰参数")
	workbench._on_decoration_probability_changed(0.0, &"air_conditioner_basic")
	_check(_meta_counts(workbench.building_nodes[&"house_l"], "component_id").get(&"air_conditioner_basic", 0) == 0,
		"窗外装饰密度设为 0%% 应立即移除该类型：%s" % [
			_meta_counts(workbench.building_nodes[&"house_l"], "component_id")])
	workbench.undo_redo.undo()
	_check(is_equal_approx(workbench.plan.get_footprint(&"house_l").resolved_decoration_rules()[-1].probability, 0.2)
		and _meta_counts(workbench.building_nodes[&"house_l"], "component_id").get(&"air_conditioner_basic", 0) > 0,
		"撤销窗外装饰密度修改必须恢复组件与默认概率：概率 %s，实例 %s" % [
			workbench.plan.get_footprint(&"house_l").resolved_decoration_rules()[-1].probability,
			_meta_counts(workbench.building_nodes[&"house_l"], "component_id")])
	workbench._toggle_interior_preview()
	_check(workbench.camera.projection == Camera3D.PROJECTION_ORTHOGONAL
		and workbench._interior_preview_id == &"house_l"
		and not workbench.building_nodes[&"house_tower"].visible
		and workbench.building_nodes[&"house_l"].get_node("DerivedSolid").get_surface_override_material(0).transparency == BaseMaterial3D.TRANSPARENCY_ALPHA
		and workbench.building_nodes[&"house_l"].get_node("DerivedSolid").get_surface_override_material(0).albedo_color.a < 0.2,
		"内部结构入口必须切换正交侧视并半透明选中建筑外墙")
	workbench._toggle_interior_preview()
	_check(workbench.camera.projection == Camera3D.PROJECTION_PERSPECTIVE
		and workbench._interior_preview_id.is_empty()
		and workbench.building_nodes[&"house_tower"].visible
		and workbench.building_nodes[&"house_l"].get_node("DerivedSolid").get_surface_override_material(0) == null,
		"退出内部结构查看必须恢复相机、外墙和其他建筑显示")
	var vertex_before: Vector2 = workbench.plan.get_footprint(&"house_l").polygon[0]
	var vertex_screen: Vector2 = workbench.plan_editor.world_to_screen(vertex_before)
	var vertex_press := InputEventMouseButton.new()
	vertex_press.button_index = MOUSE_BUTTON_LEFT
	vertex_press.pressed = true
	vertex_press.position = vertex_screen
	workbench.plan_editor._gui_input(vertex_press)
	var vertex_motion := InputEventMouseMotion.new()
	vertex_motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	vertex_motion.position = vertex_screen + Vector2(24.0, 12.0)
	vertex_motion.relative = Vector2(24.0, 12.0)
	workbench.plan_editor._gui_input(vertex_motion)
	var vertex_release := InputEventMouseButton.new()
	vertex_release.button_index = MOUSE_BUTTON_LEFT
	vertex_release.pressed = false
	vertex_release.position = vertex_motion.position
	workbench.plan_editor._gui_input(vertex_release)
	_check(workbench.plan.get_footprint(&"house_l").polygon[0] != vertex_before
		and workbench.session.history.committed_count() > 0,
		"真实顶点拖动必须修改轮廓并提交撤销历史")
	workbench.undo_redo.undo()
	_check(workbench.plan.get_footprint(&"house_l").polygon[0].distance_to(vertex_before) < 0.001,
		"撤销顶点拖动必须恢复原始轮廓")
	workbench.undo_redo.redo()
	workbench.undo_redo.undo()
	workbench.skybridge_tab_button.pressed.emit()
	_check(workbench.plan_editor.interaction_mode == PCGBuildingPlanEditor.InteractionMode.BRIDGE_NODE
		and workbench.skybridge_tab_button.button_pressed and not workbench.footprint_tab_button.button_pressed
		and workbench.menu.pages.bridge.visible and not workbench.menu.pages.building.visible,
		"廊桥分类应进入桥编辑并只显示廊桥工具")
	workbench._set_editor_mode(PCGBuildingPlanEditor.InteractionMode.BRIDGE_ADD, "增加节点测试")
	_check(workbench.skybridge_tab_button.button_pressed and not workbench.footprint_tab_button.button_pressed,
		"增加或减少节点时仍应保持廊桥编辑页签")
	workbench.footprint_tab_button.pressed.emit()
	_check(workbench.plan_editor.interaction_mode == PCGBuildingPlanEditor.InteractionMode.FOOTPRINT
		and workbench.footprint_tab_button.button_pressed and not workbench.skybridge_tab_button.button_pressed,
		"主体平面页签应切回主体编辑并取消廊桥页签")
	var untouched: Node3D = workbench.building_nodes[&"house_tower"]
	var selected: PCGBuildingFootprint = workbench.plan.get_footprint(&"house_l")
	selected.polygon[0] += Vector2(-0.5, 0.0)
	workbench._rebuild_building(selected.id)
	_check(workbench.building_nodes[&"house_tower"] == untouched, "编辑建筑 A 不得重建建筑 B")
	_check(workbench.building_nodes[&"house_l"] != null, "编辑后应存在新的建筑显示")
	workbench._select_footprint(&"house_l")
	var before_repair: Node3D = workbench.building_nodes[&"house_l"]
	workbench._repair_selected()
	_check(workbench.building_nodes[&"house_l"] != before_repair and workbench.building_nodes[&"house_tower"] == untouched, "一键修复只应重建选中建筑")
	_check(String(workbench.status_label.text).contains("已修复选中建筑"), "一键修复应给出明确结果反馈")
	var before_seed: Node3D = workbench.building_nodes[&"house_l"]
	workbench._on_seed_changed(77.0)
	_check(selected.seed == 77 and workbench.building_nodes[&"house_l"] != before_seed, "细节种子修改应立即自动重建当前建筑")
	workbench.undo_redo.undo()
	var move_origin: Vector2 = selected.polygon[0]
	var tracked_connector: PCGSkybridgeConnector = workbench.plan.get_connector(&"conn_l_tower")
	var anchor_before: Vector3 = tracked_connector.anchor(selected)["position"]
	workbench._on_building_move_started(selected.id)
	workbench._on_building_moved(selected.id, Vector2(0.5, 0.25))
	workbench._on_building_move_finished(selected.id)
	_check(selected.polygon[0].distance_to(move_origin + Vector2(0.5, 0.25)) < 0.001 and workbench.building_nodes[&"house_tower"] == untouched, "整栋平移应移动轮廓且不重建其他建筑")
	var anchor_after: Vector3 = tracked_connector.anchor(selected)["position"]
	_check((anchor_after - anchor_before).distance_to(Vector3(0.5, 0.0, 0.25)) < 0.001, "主体平移时其廊桥结合点必须跟随")
	workbench.undo_redo.undo()
	_check(workbench.plan.get_footprint(&"house_l").polygon[0].distance_to(move_origin) < 0.001, "撤销平移应恢复建筑原始位置")
	var building_before: Node3D = workbench.building_nodes[selected.id]
	var outline_before := selected.polygon.duplicate()
	workbench._set_editor_mode(PCGBuildingPlanEditor.InteractionMode.BRIDGE_NODE, "桥节点测试")
	var active_bridge: PCGSkybridgeDefinition = workbench.plan.get_skybridge(&"bridge_demo")
	var bridge_point: Vector3 = active_bridge.node_positions()[1]
	bridge_point.x += 0.5
	workbench._on_bridge_node_moved(active_bridge.id, 1, bridge_point)
	_check(workbench.building_nodes[selected.id] == building_before and selected.polygon == outline_before, "桥节点编辑不得重建或修改建筑主体")
	_check(workbench.plan_editor.interaction_mode == PCGBuildingPlanEditor.InteractionMode.BRIDGE_NODE, "模式切换应明确隔离主体与廊桥编辑")
	var old_height: float = selected.height()
	workbench._on_floors_changed(6.0)
	_check(selected.floors == 6 and selected.height() > old_height, "楼层参数应改变建筑高度")
	workbench.undo_redo.undo()
	_check(workbench.plan.get_footprint(&"house_l").floors == 4, "撤销应恢复楼层参数")
	workbench.undo_redo.redo()
	_check(workbench.plan.get_footprint(&"house_l").floors == 6, "重做应恢复新楼层参数")
	var before_count: int = workbench.plan.footprints.size()
	workbench._select_footprint(&"house_l")
	workbench._split_selected()
	_check(workbench.plan.footprints.size() == before_count and String(workbench.status_label.text).contains("结合点"),
		"带廊桥结合点的建筑必须明确拒绝切分并提示")
	workbench.plan.connectors.clear()
	workbench.plan.skybridges.clear()
	workbench._sync_plan()
	workbench._split_selected()
	_check(workbench.plan.footprints.size() == before_count + 1, "切分应新增一个独立面岛")
	_check(workbench.plan.get_footprint(&"house_l") != null, "切分应保留原建筑 ID")
	workbench.undo_redo.undo()
	_check(workbench.plan.footprints.size() == before_count, "撤销切分应恢复原平面")
	workbench._add_footprint()
	_check(workbench.plan.footprints.size() == before_count + 1, "新增面岛应使用完整默认组件绑定")
	var added: PCGBuildingFootprint = workbench.plan.get_footprint(&"house_4")
	_check(not _has_building_overlap(workbench.plan, added.id), "新增建筑不得与现有建筑轮廓重叠")
	var added_center: Vector2 = workbench._polygon_bounds(added.normalized_polygon()).get_center()
	var existing_density := 0.0
	for existing in workbench.plan.footprints:
		if existing.id != added.id:
			existing_density = maxf(existing_density, workbench._density_at(workbench._polygon_bounds(existing.normalized_polygon()).get_center()))
	_check(workbench._density_at(added_center) < existing_density, "新增位置应低于现有密集区域的密度")
	var added_data := added.semantic_data()
	workbench._add_footprint()
	var next_added: PCGBuildingFootprint = workbench.plan.get_footprint(&"house_5")
	_check(next_added != null and next_added.semantic_data() != added_data, "连续新建应产生不同的轮廓和参数")
	workbench.undo_redo.undo()
	_check(workbench.plan.footprints.size() == before_count + 1, "连续新建撤销一次应只移除后一栋")
	workbench.undo_redo.undo()
	_check(workbench.plan.footprints.size() == before_count, "撤销新增应删除新面岛")
	workbench._add_footprint()
	_check(workbench.plan.get_footprint(&"house_4").semantic_data() == added_data, "相同平面与新建 ID 应复现相同建筑")
	workbench.undo_redo.undo()
	workbench._delete_selected()
	_check(workbench.plan.footprints.size() == before_count - 1, "删除应移除选中面岛")
	workbench.undo_redo.undo()
	_check(workbench.plan.footprints.size() == before_count, "撤销删除应恢复全部生成输入")
	workbench.plan.connectors.clear()
	workbench.plan.skybridges.clear()
	var first := PCGBuildingFootprint.new()
	first.id = &"fuse_a"
	first.polygon = PackedVector2Array([Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)])
	first.floors = 2
	first.floor_height = 2.4
	first.seed = 11
	var other_footprint := PCGBuildingFootprint.new()
	other_footprint.id = &"fuse_b"
	other_footprint.polygon = PackedVector2Array([Vector2(0, -1), Vector2(2, -1), Vector2(2, 1), Vector2(0, 1)])
	other_footprint.floors = 5
	other_footprint.floor_height = 3.1
	other_footprint.seed = 22
	workbench.plan.footprints.assign([first, other_footprint])
	workbench._set_editor_mode(PCGBuildingPlanEditor.InteractionMode.FOOTPRINT, "主体融合测试")
	workbench._sync_plan()
	var first_layout := _component_layout(workbench.building_nodes[first.id])
	var other_layout := _component_layout(workbench.building_nodes[other_footprint.id])
	workbench._select_footprint(first.id)
	_check(workbench.fusion_button.disabled, "单选建筑时融合按钮必须禁用")
	var multi_press := InputEventMouseButton.new()
	multi_press.button_index = MOUSE_BUTTON_LEFT
	multi_press.pressed = true
	multi_press.shift_pressed = true
	multi_press.position = workbench.plan_editor.world_to_screen(Vector2(1.0, 0.0))
	workbench.plan_editor._gui_input(multi_press)
	var multi_release := InputEventMouseButton.new()
	multi_release.button_index = MOUSE_BUTTON_LEFT
	multi_release.pressed = false
	multi_release.shift_pressed = true
	multi_release.position = multi_press.position
	workbench.plan_editor._gui_input(multi_release)
	_check(workbench.selected_ids.size() == 2 and not workbench.fusion_button.disabled, "Shift 多选相交建筑后融合按钮必须启用")
	workbench._fuse_selected()
	var fused: PCGBuildingFootprint = workbench.plan.get_footprint(&"fuse_b")
	_check(workbench.plan.footprints.size() == 1 and fused != null and absf(PCGBuildingFootprint.signed_area(fused.polygon)) > 4.0, "选中的相交建筑应融合为更大的单一轮廓")
	_check(workbench.fusion_button.disabled, "融合完成恢复单选后按钮应重新禁用")
	var fused_a := _fused_section(fused, &"fuse_a")
	var fused_b := _fused_section(fused, &"fuse_b")
	_check(fused.floors == 5 and fused_a.floors == 2 and fused_b.floors == 5, "融合必须保留各来源楼层数和最高分区，不得把矮楼拉高")
	_check(is_equal_approx(fused_a.floor_height, 2.4) and is_equal_approx(fused_b.floor_height, 3.1), "融合必须保留不同来源层高")
	_check(workbench.floors_spin.min_value == 4.0, "总楼层数下限必须为高楼层减低楼层加一，实际控件 %.2f / 数据 %d" % [
		workbench.floors_spin.min_value, fused.fused_min_floors])
	var fused_node: Node3D = workbench.building_nodes[fused.id]
	_check(_component_layout(fused_node.get_node("Sections/Building_fuse_a")) == first_layout
		and _component_layout(fused_node.get_node("Sections/Building_fuse_b")) == other_layout,
		"融合前后各分区的门窗、装饰和屋顶组件布局必须逐组件一致")
	_check(int(fused_node.get_meta("floor_connection_count")) > 0, "不同标高的相邻楼板必须自动生成台阶")
	_check(fused_node.get_node("InteriorStructure").get_meta("slab_count") == 5
		and int(fused_node.get_node("InteriorStructure").get_meta("column_count")) > 0,
		"复合建筑必须保留各分区楼板并生成标准柱网")
	var intersections: Array = workbench.plan_editor._fused_intersections(fused)
	_check(intersections.size() >= 2 and not workbench.plan_editor._source_vertex_visible(fused, intersections[0]["point"]),
		"融合内部原始顶点必须隐藏并由交叉节点替代")
	var intersection_point: Vector2 = intersections[0]["point"]
	var intersection_press := InputEventMouseButton.new()
	intersection_press.button_index = MOUSE_BUTTON_LEFT
	intersection_press.pressed = true
	intersection_press.position = workbench.plan_editor.world_to_screen(intersection_point)
	workbench.plan_editor._gui_input(intersection_press)
	var intersection_motion := InputEventMouseMotion.new()
	intersection_motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	intersection_motion.position = intersection_press.position + Vector2(3.0, 0.0)
	intersection_motion.relative = Vector2(3.0, 0.0)
	workbench.plan_editor._gui_input(intersection_motion)
	var intersection_release := InputEventMouseButton.new()
	intersection_release.button_index = MOUSE_BUTTON_LEFT
	intersection_release.pressed = false
	intersection_release.position = intersection_motion.position
	workbench.plan_editor._gui_input(intersection_release)
	var moved_intersection := intersection_point + Vector2(0.25, 0.0)
	_check(_fused_section(fused, &"fuse_a").polygon.has(moved_intersection)
		and _fused_section(fused, &"fuse_b").polygon.has(moved_intersection),
		"拖动交叉节点必须同步更新参与相交的两侧轮廓")
	workbench.undo_redo.undo()
	fused = workbench.plan.get_footprint(&"fuse_b")
	_check(not _fused_section(fused, &"fuse_a").polygon.has(moved_intersection)
		and not _fused_section(fused, &"fuse_b").polygon.has(moved_intersection),
		"撤销交叉节点拖动必须同时恢复两侧原始轮廓")
	workbench.undo_redo.redo()
	workbench.undo_redo.undo()
	fused = workbench.plan.get_footprint(&"fuse_b")
	fused_a = _fused_section(fused, &"fuse_a")
	fused_b = _fused_section(fused, &"fuse_b")
	var fused_vertex: Vector2 = fused_a.polygon[0]
	var fused_outline := fused.polygon.duplicate()
	var fused_screen: Vector2 = workbench.plan_editor.world_to_screen(fused_vertex)
	var fused_press := InputEventMouseButton.new()
	fused_press.button_index = MOUSE_BUTTON_LEFT
	fused_press.pressed = true
	fused_press.position = fused_screen
	workbench.plan_editor._gui_input(fused_press)
	var fused_motion := InputEventMouseMotion.new()
	fused_motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	fused_motion.position = fused_screen + Vector2(3.0, 0.0)
	fused_motion.relative = Vector2(3.0, 0.0)
	workbench.plan_editor._gui_input(fused_motion)
	var fused_release := InputEventMouseButton.new()
	fused_release.button_index = MOUSE_BUTTON_LEFT
	fused_release.pressed = false
	fused_release.position = fused_motion.position
	workbench.plan_editor._gui_input(fused_release)
	_check(_fused_section(fused, &"fuse_a").polygon[0] != fused_vertex and fused.polygon != fused_outline,
		"复合建筑必须允许直接拖动来源分区顶点并重算总轮廓")
	workbench.undo_redo.undo()
	fused = workbench.plan.get_footprint(&"fuse_b")
	_check(_fused_section(fused, &"fuse_a").polygon[0].distance_to(fused_vertex) < 0.001 and fused.polygon == fused_outline,
		"撤销融合分区顶点拖动必须同时恢复来源分区与总轮廓")
	workbench.undo_redo.redo()
	workbench.undo_redo.undo()
	fused = workbench.plan.get_footprint(&"fuse_b")
	workbench._on_section_selected(&"fuse_a")
	workbench._split_selected()
	fused = workbench.plan.get_footprint(&"fuse_b")
	_check(fused.fused_sections.size() == 3 and fused.fused_floor_offsets.size() == 3,
		"复合建筑必须允许切分选中的来源分区并同步楼层偏移")
	workbench.undo_redo.undo()
	fused = workbench.plan.get_footprint(&"fuse_b")
	_check(fused.fused_sections.size() == 2, "撤销融合分区切分必须恢复原分区")
	workbench.undo_redo.redo()
	workbench.undo_redo.undo()
	fused = workbench.plan.get_footprint(&"fuse_b")
	fused_a = _fused_section(fused, &"fuse_a")
	fused_b = _fused_section(fused, &"fuse_b")
	workbench._on_floors_changed(3.0)
	_check(fused.floors == 4 and fused_a.floors == 1 and fused_b.floors == 4,
		"总楼层数降到最低时低分区应为一层且仍保持顶部差")
	fused_a = _fused_section(fused, &"fuse_a")
	fused_b = _fused_section(fused, &"fuse_b")
	workbench._on_floors_changed(7.0)
	fused_a = _fused_section(fused, &"fuse_a")
	fused_b = _fused_section(fused, &"fuse_b")
	_check(fused_a.floors == 4 and fused_b.floors == 7, "增加统一总楼层数时各分区必须保持固定顶部差")
	workbench.undo_redo.undo()
	fused = workbench.plan.get_footprint(&"fuse_b")
	_check(_fused_section(fused, &"fuse_a").floors == 2 and _fused_section(fused, &"fuse_b").floors == 5,
		"连续楼层修改应作为一条历史撤销到融合时状态，实际为 %d/%d（总 %d）" % [
			_fused_section(fused, &"fuse_a").floors, _fused_section(fused, &"fuse_b").floors, fused.floors])
	var section_origin: Vector2 = _fused_section(fused, &"fuse_a").polygon[0]
	workbench._on_building_move_started(fused.id)
	workbench._on_building_moved(fused.id, Vector2(0.5, 0.25))
	workbench._on_building_move_finished(fused.id)
	_check(_fused_section(fused, &"fuse_a").polygon[0].distance_to(section_origin + Vector2(0.5, 0.25)) < 0.001,
		"复合建筑平移必须同步移动总轮廓和全部分区")
	workbench.undo_redo.undo()
	workbench.undo_redo.undo()
	_check(workbench.plan.footprints.size() == 2, "撤销融合应恢复两栋独立建筑")
	workbench.undo_redo.redo()
	fused = workbench.plan.get_footprint(&"fuse_b")
	_check(fused != null and _fused_section(fused, &"fuse_a").floors == 2 and _fused_section(fused, &"fuse_b").floors == 5,
		"重做融合应恢复全部分区参数")
	var third := PCGBuildingFootprint.new()
	third.id = &"fuse_c"
	third.polygon = PackedVector2Array([Vector2(1.5, -1), Vector2(3, -1), Vector2(3, 1), Vector2(1.5, 1)])
	third.floors = 4
	workbench.plan.footprints.append(third)
	workbench._sync_plan()
	workbench.selected_id = fused.id
	workbench.selected_ids.assign([fused.id, third.id])
	workbench._fuse_selected()
	fused = workbench.plan.get_footprint(&"fuse_b")
	_check(fused.fused_sections.size() == 3 and _fused_section(fused, &"fuse_a").floors == 2
		and _fused_section(fused, &"fuse_b").floors == 5 and _fused_section(fused, &"fuse_c").floors == 4,
		"复合建筑继续融合第三栋时必须展开并保留全部来源分区")
	workbench._open_detail_window()
	_check(workbench.detail_fusion_button != null and not workbench.detail_separate_button.disabled
		and workbench.detail_decoration_panel.get_child_count() > 0,
		"独立细节窗口必须提供共享融合、分离与窗外装饰参数入口")
	_check(workbench.detail_floors_spin.value == 5.0 and workbench.detail_floors_spin.min_value == 4.0
		and is_equal_approx(workbench.detail_floor_height_spin.value, fused.floor_height)
		and workbench.detail_seed_spin.value == fused.seed,
		"独立窗口右侧必须显示选中楼栋参数且不得改写融合时楼层：值 %.2f/%.2f，最低 %.2f，层高 %.3f/%.3f，种子 %d/%d" % [
			workbench.detail_floors_spin.value, fused.floors, workbench.detail_floors_spin.min_value,
			workbench.detail_floor_height_spin.value, fused.floor_height,
			workbench.detail_seed_spin.value, fused.seed])
	workbench.detail_floors_spin.value = 6.0
	_check(fused.floors == 6 and workbench.floors_spin.value == 6.0 and _fused_section(fused, &"fuse_a").floors == 3,
		"独立窗口修改总楼层必须与主窗口和来源分区同步")
	var detail_undo := InputEventKey.new()
	detail_undo.keycode = KEY_Z
	detail_undo.ctrl_pressed = true
	detail_undo.pressed = true
	workbench.detail_window._unhandled_input(detail_undo)
	fused = workbench.plan.get_footprint(&"fuse_b")
	_check(fused.floors == 5 and workbench.detail_floors_spin.value == 5.0,
		"独立窗口 Cmd/Ctrl+Z 必须撤销共享楼栋参数编辑")
	workbench._separate_selected()
	_check(workbench.plan.footprints.size() == 3 and workbench.plan.get_footprint(&"fuse_a").floors == 2
		and workbench.plan.get_footprint(&"fuse_b").floors == 5 and workbench.plan.get_footprint(&"fuse_c").floors == 4
		and workbench.detail_separate_button.disabled,
		"分离必须恢复全部独立分区并保留楼层参数")
	workbench.undo_redo.undo()
	_check(workbench.plan.footprints.size() == 1 and workbench.plan.get_footprint(&"fuse_b").fused_sections.size() == 3,
		"撤销分离必须恢复包含全部来源分区的复合建筑")
	workbench.plan.footprints.assign([first, other_footprint])
	workbench._sync_plan()
	workbench._select_footprint(first.id)
	var independent_first := first.duplicate(true) as PCGBuildingFootprint
	var independent_other := other_footprint.duplicate(true) as PCGBuildingFootprint
	workbench._on_fusion_mode_selected(1)
	workbench.selected_ids.assign([first.id, other_footprint.id])
	workbench._fuse_selected()
	fused = workbench.plan.get_footprint(&"fuse_a")
	_check(fused.fused_uniform_floors and fused.floors == 5 and fused.minimum_floors() == 1
		and _fused_section(fused, &"fuse_a").floors == 5 and _fused_section(fused, &"fuse_b").floors == 5
		and workbench.detail_fusion_mode_option.selected == 1,
		"统一最高楼层模式必须独立生效并同步到独立窗口")
	workbench.undo_redo.undo()
	workbench.undo_redo.redo()
	fused = workbench.plan.get_footprint(&"fuse_a")
	_check(fused.fused_uniform_floors and _fused_section(fused, &"fuse_b").floors == 5,
		"统一楼层模式必须纳入撤销与重做快照")
	workbench.detail_skybridge_tab_button.pressed.emit()
	_check(workbench.plan_editor.interaction_mode == PCGBuildingPlanEditor.InteractionMode.BRIDGE_NODE
		and workbench.detail_plan_editor.interaction_mode == PCGBuildingPlanEditor.InteractionMode.BRIDGE_NODE
		and workbench.detail_skybridge_tab_button.button_pressed,
		"独立窗口必须同步主体与廊桥编辑切换")
	workbench.detail_footprint_tab_button.pressed.emit()
	workbench._on_fusion_mode_selected(0)
	first = independent_first
	other_footprint = independent_other
	workbench.plan.footprints.assign([first, other_footprint])
	workbench._sync_plan()
	workbench._select_footprint(first.id)
	workbench._toggle_terrain()
	var foundation := workbench.building_nodes[first.id].get_node_or_null("SlopeFoundation") as MeshInstance3D
	_check(foundation != null and first.ground_elevation > 0.0, "斜坡应生成基础并设置建筑基准标高")
	_check(foundation != null and inspector.inspect_mesh(foundation.mesh)["ok"], "斜坡基础必须为封闭无退化 Mesh")
	var base_before: float = first.ground_elevation
	workbench._on_building_move_started(first.id)
	workbench._on_building_moved(first.id, Vector2(1.0, 0.0))
	workbench._on_building_move_finished(first.id)
	_check(first.ground_elevation > base_before, "斜坡上平移建筑应重新计算基准标高")
	workbench._toggle_terrain()
	_check(is_zero_approx(first.ground_elevation), "关闭斜坡后建筑应回到水平地面")
	var pan_origin: Vector2 = workbench.plan_editor.world_to_screen(Vector2.ZERO)
	var pan_press := InputEventMouseButton.new()
	pan_press.button_index = MOUSE_BUTTON_RIGHT
	pan_press.pressed = true
	pan_press.position = Vector2(20.0, 20.0)
	workbench.plan_editor._gui_input(pan_press)
	var pan_motion := InputEventMouseMotion.new()
	pan_motion.position = Vector2(52.0, 38.0)
	pan_motion.relative = Vector2(32.0, 18.0)
	workbench.plan_editor._gui_input(pan_motion)
	var pan_release := InputEventMouseButton.new()
	pan_release.button_index = MOUSE_BUTTON_RIGHT
	pan_release.pressed = false
	workbench.plan_editor._gui_input(pan_release)
	var pan_end: Vector2 = workbench.plan_editor.world_to_screen(Vector2.ZERO)
	_check(pan_end.distance_to(pan_origin + Vector2(32.0, 18.0)) < 0.001, "顶视图右键拖动应平移坐标原点")
	var zoom_position := Vector2(180.0, 120.0)
	var zoom_anchor: Vector2 = workbench.plan_editor.screen_to_world(zoom_position)
	workbench.plan_editor.zoom_at(zoom_position, 1.5)
	_check(workbench.plan_editor.world_to_screen(zoom_anchor).distance_to(zoom_position) < 0.01, "光标中心缩放不得让世界锚点漂移")
	workbench.plan_editor.fit_to_content()
	_check(_all_footprints_visible(workbench.plan_editor), "适配全部应把全部建筑轮廓收入视口")
	workbench._open_detail_window()
	_check(workbench.detail_window.visible and workbench.detail_plan_editor.plan == workbench.plan, "独立窗口应共享同一份可编辑平面")
	workbench.detail_plan_editor.footprint_selected.emit(&"house_tower", false)
	_check(workbench.selected_id == &"house_tower" and workbench.plan_editor.selected_id == &"house_tower", "独立窗口选择应同步回原顶视图")
	workbench.detail_window.hide()
	_check(not workbench.detail_window.visible, "独立窗口关闭应保留主工作台")
	var old_yaw: float = workbench.camera_yaw
	var old_pitch: float = workbench.camera_pitch
	var orbit_press := InputEventMouseButton.new()
	orbit_press.button_index = MOUSE_BUTTON_RIGHT
	orbit_press.pressed = true
	orbit_press.position = Vector2(700.0, 500.0)
	workbench._input(orbit_press)
	var orbit_motion := InputEventMouseMotion.new()
	orbit_motion.position = Vector2(780.0, 524.0)
	orbit_motion.relative = Vector2(80.0, 24.0)
	workbench._input(orbit_motion)
	var orbit_release := InputEventMouseButton.new()
	orbit_release.button_index = MOUSE_BUTTON_RIGHT
	orbit_release.pressed = false
	workbench._input(orbit_release)
	_check(workbench.camera_yaw != old_yaw and workbench.camera_pitch != old_pitch, "顶视图外右键拖动应环绕三维相机")
	_check(not workbench.orbiting, "右键释放后应结束三维环绕")
	var target_before: Vector3 = workbench.camera_target
	orbit_press.button_index = MOUSE_BUTTON_MIDDLE
	orbit_press.pressed = true
	workbench._input(orbit_press)
	orbit_motion.position = Vector2(740.0, 540.0)
	workbench._input(orbit_motion)
	orbit_release.button_index = MOUSE_BUTTON_MIDDLE
	orbit_release.pressed = false
	workbench._input(orbit_release)
	_check(workbench.camera_target.distance_to(target_before) > 0.01, "主视图中键拖动应平移相机目标点")
	_check(not workbench.camera_panning, "中键释放后应结束主视图平移")
	if DisplayServer.get_name() != "headless":
		var event_yaw: float = workbench.camera_yaw
		orbit_press.button_index = MOUSE_BUTTON_RIGHT
		orbit_release.button_index = MOUSE_BUTTON_RIGHT
		orbit_press.position = Vector2(700.0, 500.0)
		orbit_press.global_position = orbit_press.position
		Input.parse_input_event(orbit_press)
		await process_frame
		orbit_motion.position = Vector2(760.0, 510.0)
		orbit_motion.global_position = orbit_motion.position
		orbit_motion.button_mask = MOUSE_BUTTON_MASK_RIGHT
		Input.parse_input_event(orbit_motion)
		await process_frame
		orbit_release.position = orbit_motion.position
		orbit_release.global_position = orbit_motion.position
		Input.parse_input_event(orbit_release)
		await process_frame
		_check(workbench.camera_yaw != event_yaw and not workbench.orbiting, "真实输入队列应完成右键环绕并释放")
		var event_target: Vector3 = workbench.camera_target
		orbit_press.button_index = MOUSE_BUTTON_MIDDLE
		orbit_press.pressed = true
		Input.parse_input_event(orbit_press)
		await process_frame
		orbit_motion.position = Vector2(760.0, 540.0)
		orbit_motion.global_position = orbit_motion.position
		orbit_motion.button_mask = MOUSE_BUTTON_MASK_MIDDLE
		Input.parse_input_event(orbit_motion)
		await process_frame
		orbit_release.button_index = MOUSE_BUTTON_MIDDLE
		orbit_release.pressed = false
		orbit_release.position = orbit_motion.position
		orbit_release.global_position = orbit_motion.position
		Input.parse_input_event(orbit_release)
		await process_frame
		_check(workbench.camera_target.distance_to(event_target) > 0.01 and not workbench.camera_panning, "真实输入队列应完成中键平移并释放")
	# 连续拖动同一建筑应经 merge_key 合并为一条历史，一次撤销回到拖动起点。
	workbench.undo_redo.clear_history()
	workbench._select_footprint(&"fuse_a")
	var drag_origin: Vector2 = workbench.plan.get_footprint(&"fuse_a").polygon[0]
	workbench._on_building_move_started(&"fuse_a")
	workbench._on_building_moved(&"fuse_a", Vector2(0.5, 0.0))
	workbench._on_building_move_finished(&"fuse_a")
	workbench._on_building_move_started(&"fuse_a")
	workbench._on_building_moved(&"fuse_a", Vector2(0.5, 0.0))
	workbench._on_building_move_finished(&"fuse_a")
	_check(workbench.session.history.committed_count() == 1, "连续拖动应合并为一条历史")
	workbench.undo_redo.undo()
	_check(workbench.plan.get_footprint(&"fuse_a").polygon[0].distance_to(drag_origin) < 0.001,
		"一次撤销应回到连续拖动起点")
	workbench.undo_redo.redo()
	_check(workbench.plan.get_footprint(&"fuse_a").polygon[0].distance_to(drag_origin + Vector2(1.0, 0.0)) < 0.001,
		"重做应恢复合并后的最终位置")
	workbench.undo_redo.undo()
	# 带结合点的建筑必须安全拒绝切分：不产生历史、平面不变、空历史撤销无副作用。
	workbench.undo_redo.clear_history()
	var guard_connector := PCGSkybridgeConnector.new()
	guard_connector.id = &"conn_split_guard"
	guard_connector.building_id = &"fuse_a"
	guard_connector.edge_index = 0
	guard_connector.edge_t = 0.5
	guard_connector.floor = 0
	workbench.plan.connectors.append(guard_connector)
	workbench._sync_plan()
	workbench._select_footprint(&"fuse_a")
	var guard_count: int = workbench.plan.footprints.size()
	workbench._split_selected()
	_check(workbench.plan.footprints.size() == guard_count and String(workbench.status_label.text).contains("结合点"),
		"带结合点建筑切分被拒绝后平面应保持不变")
	_check(workbench.session.history.committed_count() == 0, "被拒绝的切分不应进入撤销历史")
	workbench.undo_redo.undo()
	_check(workbench.plan.get_footprint(&"fuse_a") != null and workbench.plan.footprints.size() == guard_count,
		"空历史撤销不得破坏平面")
	workbench.plan.connectors.clear()
	workbench._sync_plan()
	workbench._split_selected()
	_check(workbench.plan.footprints.size() == guard_count + 1, "移除结合点后应可正常切分")
	workbench.undo_redo.undo()
	_check(workbench.plan.footprints.size() == guard_count, "撤销切分应恢复原平面")
	workbench.undo_redo.clear_history()
	workbench.queue_free()
	result["root"].free()
	second["root"].free()
	await process_frame
	if failures.is_empty():
		print("BUILDING_TEST_RESULT: PASS checks=%d" % checks)
		quit(0)
	else:
		for failure in failures:
			push_error("BUILDING_TEST: " + failure)
		print("BUILDING_TEST_RESULT: FAIL checks=%d failures=%d" % [checks, failures.size()])
		quit(1)

func DefinitionRole(role: String) -> int:
	return PCGBuildingComponentDefinition.Role[role]

func _mesh_triangles(mesh: Mesh) -> int:
	var count := 0
	for surface in mesh.get_surface_count():
		var indices = mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX]
		count += int(indices.size() / 3) if indices != null else 0
	return count

func _role_counts(root: Node3D) -> Dictionary:
	var counts: Dictionary = {}
	for building in root.get_children():
		var components := building as Node if building.name == "StandardComponents" else building.get_node_or_null("StandardComponents")
		if components == null:
			continue
		for component in components.get_children():
			var role: int = component.get_meta("component_role")
			counts[role] = int(counts.get(role, 0)) + 1
	return counts

func _fused_section(footprint: PCGBuildingFootprint, id: StringName) -> PCGBuildingFootprint:
	for section in footprint.fused_sections:
		if section.id == id:
			return section
	return null

func _component_layout(building: Node3D) -> Array:
	var result: Array = []
	var components := building.get_node_or_null("StandardComponents")
	if components == null:
		return result
	for component in components.get_children():
		result.append([component.get_meta("component_id"), component.transform])
	return result

func _meta_counts(root: Node3D, key: StringName) -> Dictionary:
	var counts: Dictionary = {}
	for building in root.get_children():
		var components := building as Node if building.name == "StandardComponents" else building.get_node_or_null("StandardComponents")
		if components == null:
			continue
		for component in components.get_children():
			var value: StringName = component.get_meta(key)
			counts[value] = int(counts.get(value, 0)) + 1
	return counts

func _decoration_overlap_count(root: Node3D, generator: PCGBuildingGenerator,
			catalog: PCGBuildingComponentCatalog) -> int:
	var overlaps := 0
	var roles := [
		PCGBuildingComponentDefinition.Role.WINDOW,
		PCGBuildingComponentDefinition.Role.DOOR,
		PCGBuildingComponentDefinition.Role.AWNING,
		PCGBuildingComponentDefinition.Role.WINDOW_DRYING_ROD,
		PCGBuildingComponentDefinition.Role.BALCONY,
		PCGBuildingComponentDefinition.Role.DOUBLE_DOOR,
		PCGBuildingComponentDefinition.Role.AIR_CONDITIONER,
	]
	for building in root.get_children():
		var records: Array[Dictionary] = []
		for component in building.get_node("StandardComponents").get_children():
			if not roles.has(component.get_meta("component_role")):
				continue
			var definition := catalog.get_definition(component.get_meta("component_id"))
			var bounds: AABB = generator._component_bounds(definition, component.transform, Vector3.ONE)
			var host_id: StringName = component.get_meta("host_window_id", &"")
			if host_id.is_empty() and component.get_meta("component_role") == PCGBuildingComponentDefinition.Role.WINDOW:
				host_id = component.get_meta("slot_id", &"")
			for other in records:
				if not host_id.is_empty() and other["host_id"] == host_id:
					continue
				if bounds.grow(-0.02).intersects(other["bounds"]):
					overlaps += 1
					print("FACADE_OVERLAP ", building.name, ": ", other["id"], " / ", component.get_meta("component_id"), " host=", host_id)
			records.append({"bounds": bounds, "host_id": host_id, "id": component.get_meta("component_id")})
	return overlaps

func _decorations_have_valid_hosts(root: Node3D) -> bool:
	for building in root.get_children():
		var slots: Dictionary = {}
		var components := building.get_node("StandardComponents")
		for component in components.get_children():
			if component.get_meta("component_role") == PCGBuildingComponentDefinition.Role.WINDOW:
				slots[component.get_meta("slot_id", &"")] = true
		for component in components.get_children():
			if not component.get_meta("component_role") in [
				PCGBuildingComponentDefinition.Role.AWNING,
				PCGBuildingComponentDefinition.Role.WINDOW_DRYING_ROD,
				PCGBuildingComponentDefinition.Role.BALCONY,
				PCGBuildingComponentDefinition.Role.AIR_CONDITIONER,
			]:
				continue
			var host_id: StringName = component.get_meta("host_window_id", &"")
			if host_id.is_empty() or not slots.has(host_id):
				return false
	return true

func _entrances_hit_other_buildings(root: Node3D, plan: PCGBuildingPlan,
			generator: PCGBuildingGenerator, catalog: PCGBuildingComponentCatalog) -> bool:
	for building in root.get_children():
		for component in building.get_node("StandardComponents").get_children():
			if not component.get_meta("component_role") in [PCGBuildingComponentDefinition.Role.DOOR, PCGBuildingComponentDefinition.Role.DOUBLE_DOOR]:
				continue
			var definition := catalog.get_definition(component.get_meta("component_id"))
			var bounds: AABB = generator._component_bounds(definition, component.transform, Vector3.ONE)
			if generator._hits_obstacles(bounds, building.get_meta("footprint_id"), plan.footprints):
				return true
	return false

func _canopy_supports_reach_wall(catalog: PCGBuildingComponentCatalog) -> bool:
	for id in [&"awning_basic", &"double_door_canopy_basic"]:
		var mesh := catalog.get_definition(id).get_mesh()
		var touches_wall := false
		var reaches_outer := false
		for surface in mesh.get_surface_count():
			var vertices: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for vertex in vertices:
				if vertex.z < -0.02:
					touches_wall = true
				if vertex.z > 0.5:
					reaches_outer = true
		if not touches_wall or not reaches_outer:
			return false
	return true

func _shallow_planters(catalog: PCGBuildingComponentCatalog) -> bool:
	var definition := catalog.get_definition(&"balcony_basic")
	return definition.size.z <= 0.5 and definition.get_mesh().get_surface_count() == 2 and definition.display_name.contains("花盆")

func _planters_aligned_with_sills(root: Node3D, catalog: PCGBuildingComponentCatalog) -> bool:
	for building in root.get_children():
		var windows: Dictionary = {}
		for component in building.get_node("StandardComponents").get_children():
			if component.get_meta("component_role") == PCGBuildingComponentDefinition.Role.WINDOW:
				windows[component.get_meta("slot_id", &"")] = component
		for component in building.get_node("StandardComponents").get_children():
			if component.get_meta("component_role") != PCGBuildingComponentDefinition.Role.BALCONY:
				continue
			var host: MeshInstance3D = windows.get(component.get_meta("host_window_id", &""))
			if host == null:
				return false
			var window_definition := catalog.get_definition(host.get_meta("component_id"))
			var planter_definition := catalog.get_definition(component.get_meta("component_id"))
			var expected := host.transform.origin.y - window_definition.size.y * host.transform.basis.y.length() * 0.5 + planter_definition.size.y * 0.35
			if absf(component.transform.origin.y - expected) > 0.03:
				return false
	return true

func _air_conditioners_fit_hosts(root: Node3D, catalog: PCGBuildingComponentCatalog) -> bool:
	for building in root.get_children():
		var windows: Dictionary = {}
		for component in building.get_node("StandardComponents").get_children():
			if component.get_meta("component_role") == PCGBuildingComponentDefinition.Role.WINDOW:
				windows[component.get_meta("slot_id", &"")] = component
		for component in building.get_node("StandardComponents").get_children():
			if component.get_meta("component_role") != PCGBuildingComponentDefinition.Role.AIR_CONDITIONER:
				continue
			var host: MeshInstance3D = windows.get(component.get_meta("host_window_id", &""))
			if host == null:
				return false
			var window_definition := catalog.get_definition(host.get_meta("component_id"))
			var expected := host.transform.origin.y - window_definition.size.y * host.transform.basis.y.length() * 0.5 \
				+ catalog.get_definition(component.get_meta("component_id")).size.y * 0.35 + 0.02
			if absf(component.transform.origin.y - expected) > 0.03:
				return false
	return true

func _clothes_rods_near_sills(root: Node3D, catalog: PCGBuildingComponentCatalog) -> bool:
	for building in root.get_children():
		var windows: Dictionary = {}
		for component in building.get_node("StandardComponents").get_children():
			if component.get_meta("component_role") == PCGBuildingComponentDefinition.Role.WINDOW:
				windows[component.get_meta("slot_id", &"")] = component
		for component in building.get_node("StandardComponents").get_children():
			if component.get_meta("component_role") != PCGBuildingComponentDefinition.Role.WINDOW_DRYING_ROD:
				continue
			if catalog.get_definition(component.get_meta("component_id")).geometry != PCGBuildingComponentDefinition.Geometry.WINDOW_DRYING_CLOTHES:
				continue
			var host: MeshInstance3D = windows.get(component.get_meta("host_window_id", &""))
			if host == null:
				return false
			var definition := catalog.get_definition(host.get_meta("component_id"))
			var expected := host.transform.origin.y - definition.size.y * host.transform.basis.y.length() * 0.5
			if absf(component.transform.origin.y - expected) > 0.03:
				return false
	return true

func _roof_racks_fit(root: Node3D, plan: PCGBuildingPlan,
			generator: PCGBuildingGenerator, catalog: PCGBuildingComponentCatalog) -> bool:
	for building in root.get_children():
		var rack: MeshInstance3D = null
		var hatch: MeshInstance3D = null
		for component in building.get_node("StandardComponents").get_children():
			if component.get_meta("component_role") == PCGBuildingComponentDefinition.Role.ROOF_DRYING_RACK:
				rack = component
			elif component.get_meta("component_role") == PCGBuildingComponentDefinition.Role.ROOF_HATCH:
				hatch = component
		if rack == null:
			continue
		var footprint := plan.get_footprint(building.get_meta("footprint_id"))
		var parapet := catalog.get_definition(footprint.parapet_component_id)
		var usable_parts := Geometry2D.offset_polygon(footprint.normalized_polygon(), -(parapet.size.z * 0.5 + 0.12), Geometry2D.JOIN_MITER)
		var bounds := generator._component_bounds(catalog.get_definition(rack.get_meta("component_id")), rack.transform, Vector3.ONE)
		var rect := PackedVector2Array([
			Vector2(bounds.position.x, bounds.position.z), Vector2(bounds.end.x, bounds.position.z),
			Vector2(bounds.end.x, bounds.end.z), Vector2(bounds.position.x, bounds.end.z),
		])
		var fits := false
		for usable in usable_parts:
			fits = fits or generator._rect_inside_polygon(rect, usable)
		if not fits:
			return false
		if hatch != null:
			var hatch_bounds := generator._component_bounds(catalog.get_definition(hatch.get_meta("component_id")), hatch.transform, Vector3.ONE)
			if bounds.grow(-0.02).intersects(hatch_bounds):
				return false
	return true

func _edge_floor_windows(building: Node3D, edge_index: int, floor: int) -> int:
	var count := 0
	var components: Node3D = building.get_node("StandardComponents")
	for child in components.get_children():
		if int(child.get_meta("component_role", -1)) != PCGBuildingComponentDefinition.Role.WINDOW:
			continue
		var origin: Vector3 = child.transform.origin
		if absf(origin.x - 0.225) > 0.05:
			continue
		var floor_base := float(floor) * 2.6
		if origin.y > floor_base + 0.5 and origin.y < floor_base + 2.6:
			count += 1
	return count

func _has_building_overlap(plan: PCGBuildingPlan, id: StringName) -> bool:
	var target := plan.get_footprint(id)
	if target == null:
		return false
	for other in plan.footprints:
		if other == null or other.id == id:
			continue
		for part in Geometry2D.intersect_polygons(target.normalized_polygon(), other.normalized_polygon()):
			if absf(PCGBuildingFootprint.signed_area(part)) > 0.001:
				return true
	return false

func _all_footprints_visible(editor: PCGBuildingPlanEditor) -> bool:
	for footprint in editor.plan.footprints:
		for point in footprint.normalized_polygon():
			var screen := editor.world_to_screen(point)
			if screen.x < 0.0 or screen.y < 0.0 or screen.x > editor.size.x or screen.y > editor.size.y:
				return false
	return true

func _signed_volume(mesh: Mesh) -> float:
	var volume := 0.0
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for index in range(0, indices.size(), 3):
			volume += vertices[indices[index]].dot(vertices[indices[index + 1]].cross(vertices[indices[index + 2]])) / 6.0
	return volume

func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
