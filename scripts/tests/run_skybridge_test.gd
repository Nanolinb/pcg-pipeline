extends SceneTree

const Connector = preload("res://scripts/building/skybridge_connector.gd")
const Bridge = preload("res://scripts/building/skybridge_definition.gd")

var failures := PackedStringArray()
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var catalog := PCGBuildingComponentCatalog.new()
	catalog.load_from("res://assets/building_components")
	_check(catalog.errors.is_empty(), "标准组件目录应无加载错误：%s" % "; ".join(catalog.errors))
	var generator := PCGSkybridgeGenerator.new()
	_test_connector_and_bridge_creation(generator, catalog)
	_test_window_avoidance(catalog)
	_test_doorway_cut(catalog)
	_test_node_editing()
	_test_adaptive_sampling()
	_test_cross_merge_and_lift(generator, catalog)
	_test_sloped_bridge(generator, catalog)
	_test_section_isolation(generator, catalog)
	_test_determinism(generator, catalog)
	await _test_workbench_integration()
	_finish()

func _test_connector_and_bridge_creation(generator: PCGSkybridgeGenerator, catalog: PCGBuildingComponentCatalog) -> void:
	var plan := PCGBuildingPlan.demo()
	var bad := Connector.new()
	bad.id = &"conn_bad"
	bad.building_id = &"house_l"
	bad.edge_index = 1
	bad.edge_t = 0.5
	bad.floor = 99
	_check(not bad.validation_errors(plan.get_footprint(&"house_l")).is_empty(),
		"超出建筑层数的结合点必须被拒绝")
	var first := _connector(&"conn_a", &"house_l", 1, 0.5, 1)
	var second := _connector(&"conn_b", &"house_tower", 3, 0.5, 1)
	plan.connectors.append(first)
	plan.connectors.append(second)
	_check(catalog.get_definition(&"skybridge_basic") != null, "廊桥标准组件应已注册进目录")
	_check(catalog.get_definition(&"skybridge_basic").role == PCGBuildingComponentDefinition.Role.SKYBRIDGE,
		"skybridge_basic 的角色应为 SKYBRIDGE")
	var component_mesh := catalog.get_definition(&"skybridge_basic").get_mesh()
	_check(component_mesh.get_surface_count() == 2, "廊桥组件应提供结构与围栏两个材质槽")
	var empty_bridge := Bridge.new()
	empty_bridge.id = &"bridge_empty"
	empty_bridge.connector_a = &"conn_a"
	empty_bridge.connector_b = &"conn_b"
	_check(not empty_bridge.validation_errors().is_empty(), "空节点廊桥应被校验拒绝")
	var made := generator.make_bridge(plan, first, second, &"bridge_x", catalog)
	_check(made["errors"].is_empty(), "两个合法结合点应能生成廊桥：%s" % "; ".join(made["errors"]))
	var bridge: PCGSkybridgeDefinition = made["bridge"]
	_check(bridge != null and bridge.nodes.size() == 3, "默认廊桥应包含起终与中间三个节点")
	_check(is_equal_approx(bridge.width, 2.0) and is_equal_approx(bridge.height, 3.0),
		"廊桥截面尺寸应取自标准组件")
	plan.skybridges.append(bridge)
	var result := generator.build_network(plan, catalog)
	_check(result["errors"].is_empty(), "廊桥网络应成功生成：%s" % "; ".join(result["errors"]))
	_check(result["root"] != null, "廊桥网络应产生显示根节点")
	_check(result["junctions"].is_empty(), "单条无交叉廊桥不应产生合并结构")
	var inspector := PCGAssetMeshInspector.new()
	var bridge_visual: MeshInstance3D = result["root"].get_child(0)
	var inspection := inspector.inspect_mesh(bridge_visual.mesh)
	_check(inspection["ok"], "廊桥扫掠网格应封闭且无退化面：%s" % "; ".join(inspection["errors"]))
	_check(inspection["stats"]["uv0_present"] and inspection["stats"]["normals_present"],
		"廊桥网格应具备 UV0 和法线")
	_check(bridge_visual.mesh.get_surface_count() == 3, "廊桥网格应包含结构/扶手/顶棚三个表面")
	_check(int(bridge_visual.get_meta("post_count")) == 4,
		"含伸入门洞的桥长约 4.3m，按 1.6m 间距应等距生成 4 根立柱")
	_check(int(bridge_visual.get_meta("baluster_count")) == 12,
		"两侧栏杆应按 0.8m 间距等距生成栏杆立柱")
	_check(bridge.color.is_equal_approx(
			plan.get_footprint(&"house_l").wall_color.lerp(
				plan.get_footprint(&"house_tower").wall_color, 0.5)),
		"廊桥配色应取两端建筑墙色的中间色")
	_check(int(bridge_visual.get_meta("portal_count")) == 2, "廊桥两端应各生成一个立面门户框")
	var base_aabb := bridge_visual.mesh.get_aabb()
	bridge.width = 3.0
	bridge.height = 4.0
	var resized := generator.build_network(plan, catalog)
	var resized_visual: MeshInstance3D = resized["root"].get_child(0)
	var resized_aabb := resized_visual.mesh.get_aabb()
	_check(resized_aabb.size.z > base_aabb.size.z + 0.8, "加宽后桥身网格应随之变宽")
	_check(resized_aabb.size.y > 3.8 and resized_aabb.size.y < 4.4, "加高后桥身网格应随之变高")
	resized["root"].free()
	bridge.width = 2.0
	bridge.height = 3.0
	result["root"].free()

func _test_window_avoidance(catalog: PCGBuildingComponentCatalog) -> void:
	var plain := PCGBuildingGenerator.new().build_building(
		PCGBuildingPlan.demo().get_footprint(&"house_l"), "seed", catalog)
	_check(plain["errors"].is_empty(), "无避让参数的建筑应正常生成")
	var footprint := PCGBuildingPlan.demo().get_footprint(&"house_l")
	var connector := _connector(&"conn_a", &"house_l", 1, 0.5, 1)
	var avoided := PCGBuildingGenerator.new().build_building(
		footprint, "seed", catalog, [], [connector.exclusion(footprint)])
	_check(avoided["errors"].is_empty(), "带避让参数的建筑应正常生成")
	var plain_count := _edge_floor_windows(plain["root"], 1, 1)
	var avoided_count := _edge_floor_windows(avoided["root"], 1, 1)
	_check(plain_count > 0, "无避让时结合点所在边与楼层应有窗口")
	_check(avoided_count == 0, "结合点所在开间的窗口应被完全避让，实测 %d" % avoided_count)
	_check(_total_windows(avoided["root"]) < _total_windows(plain["root"]),
		"避让后总窗口数应减少并重新排布")
	plain["root"].free()
	avoided["root"].free()

func _test_doorway_cut(catalog: PCGBuildingComponentCatalog) -> void:
	var footprint := PCGBuildingPlan.demo().get_footprint(&"house_l")
	var connector := _connector(&"conn_a", &"house_l", 1, 0.5, 1)
	var plain := PCGBuildingGenerator.new().build_building(footprint, "seed", catalog)
	var cut := PCGBuildingGenerator.new().build_building(footprint, "seed", catalog,
		[], [connector.exclusion(footprint)], null, [connector])
	_check(cut["errors"].is_empty(), "带门洞裁切的建筑应正常生成")
	var inspector := PCGAssetMeshInspector.new()
	var plain_body: MeshInstance3D = plain["root"].get_node("DerivedSolid")
	var cut_body: MeshInstance3D = cut["root"].get_node("DerivedSolid")
	var plain_inspection := inspector.inspect_mesh(plain_body.mesh)
	var cut_inspection := inspector.inspect_mesh(cut_body.mesh)
	_check(plain_inspection["ok"] and cut_inspection["ok"],
		"裁切门洞后的主体仍应封闭无退化面：%s / %s" % [
			"; ".join(plain_inspection["errors"]), "; ".join(cut_inspection["errors"])])
	_check(cut_inspection["stats"]["triangles"] > plain_inspection["stats"]["triangles"],
		"门洞裁切应使主体三角数增加")
	_check(absf(_signed_volume(cut_body.mesh)) < absf(_signed_volume(plain_body.mesh)),
		"门洞内凹裁切应减小主体体积")
	var doorway_frames := 0
	var components: Node3D = cut["root"].get_node("StandardComponents")
	for child in components.get_children():
		var role: int = int(child.get_meta("component_role", -1))
		if role == PCGBuildingComponentDefinition.Role.DOOR \
				or role == PCGBuildingComponentDefinition.Role.DOUBLE_DOOR:
			doorway_frames += 1
	_check(doorway_frames == 1, "建筑侧只保留自身入口，连廊门套应由廊桥生成")
	plain["root"].free()
	cut["root"].free()
	var linked := _crossing_plan(catalog)
	var linked_gen := PCGBuildingGenerator.new()
	var west_fp := linked.get_footprint(&"west")
	linked.get_connector(&"c1").edge_t = 0.5
	linked.get_skybridge(&"bridge_1").width = 3.0
	var openings := linked_gen._facade_openings(west_fp, west_fp.normalized_polygon(),
		west_fp.height(), [linked.get_connector(&"c1")], linked)
	_check(openings.size() == 1 and openings[0]["s1"] - openings[0]["s0"] >= 3.0,
		"门洞宽度应跟随廊桥截面调整")

func _test_node_editing() -> void:
	var bridge := PCGSkybridgeDefinition.new()
	bridge.id = &"bridge_edit"
	bridge.connector_a = &"a"
	bridge.connector_b = &"b"
	bridge.nodes = [
		{"position": Vector3(0, 2.6, 0), "tension": 1.0},
		{"position": Vector3(4, 2.6, 0), "tension": 1.0},
		{"position": Vector3(8, 2.6, 0), "tension": 1.0},
	]
	var straight := bridge.sampled_path(8)
	_check(straight.size() == 17, "三次 Hermite 采样点数应为 跨度×8+1")
	var max_dev := 0.0
	for point in straight:
		max_dev = maxf(max_dev, absf(point.y - 2.6))
	_check(max_dev < 0.001, "共线节点自然采样应保持在桥面高度")
	bridge.nodes[1]["position"] = Vector3(4, 4.6, 2.0)
	var arced := bridge.sampled_path(8)
	var arced_dev := 0.0
	for point in arced:
		arced_dev = maxf(arced_dev, absf(point.z))
	_check(arced_dev > 0.5, "移动中间节点应改变路径走向")
	bridge.set_node_tension(1, 0.0)
	var eased := bridge.sampled_path(8)
	_check(not eased[4].is_equal_approx(arced[4]), "转弯强度变化应改变弧度过渡")
	bridge.set_node_handle(1, &"out", Vector3(0.0, 0.0, 2.0))
	_check(bridge.has_node_handle(1, &"out"), "节点应记录贝塞尔手柄")
	_check(bridge.semantic_data()["nodes"][1].has("out"), "手柄应进入语义数据")
	var handled := bridge.sampled_path(8)
	_check(not handled[12].is_equal_approx(eased[12]), "手柄应改变曲线形状")
	bridge.set_node_tension(1, 1.0)
	_check(not bridge.has_node_handle(1, &"out"), "设置转弯强度应清除该节点手柄")
	var inserted := bridge.insert_node_near(Vector3(6.0, 2.6, 1.0))
	_check(inserted == 2 and bridge.nodes.size() == 4, "应在最近跨度插入新节点")
	_check(not bridge.remove_node(0) and not bridge.remove_node(3), "连接结合点的端点不可删除")
	_check(bridge.remove_node(1) and bridge.nodes.size() == 3, "内部节点应可删除")
	# 规范化补丁/快照中的数组必须还原为 Vector3，否则节点拖拽、采样与主视图编辑全部失效。
	var normalized := {
		"position": [0.0, 2.6, 0.0], "tension": 1.0,
		"in": [0.0, 0.0, 0.0], "out": [1.0, 0.5, 2.0],
	}
	var restored := PCGSkybridgeDefinition.new()
	restored.nodes = [normalized, {"position": Vector3(4, 2.6, 0), "tension": 1.0}]
	_check(restored.node_handle(0, &"out") is Vector3, "数组手柄必须还原为 Vector3")
	_check(restored.sampled_path(8).size() > 0, "数组手柄下曲线采样不应报错")
	_check(restored.node_positions()[0] == Vector3(0, 2.6, 0), "数组位置应还原为 Vector3")
	var plan2 := PCGBuildingPlan.demo()
	var session := BuildingPlanSession.new(plan2, func(_c, _a): pass)
	var session_bridge := PCGSkybridgeDefinition.new()
	session_bridge.id = &"b1"
	session_bridge.connector_a = &"a"
	session_bridge.connector_b = &"b"
	session_bridge.nodes = [
		{"position": Vector3.ZERO, "tension": 1.0},
		{"position": Vector3(4, 0, 0), "tension": 1.0},
	]
	plan2.skybridges.append(session_bridge)
	var before := {
		"nodes": session_bridge.nodes.duplicate(true),
		"auto_lift": 0.0, "width": 2.0, "height": 3.0, "color": session_bridge.color,
	}
	var after := before.duplicate(true)
	after["nodes"] = [
		{"position": Vector3(1, 2, 3), "tension": 1.0, "out": Vector3(0.5, 1.0, 0.0)},
		{"position": Vector3(4, 0, 0), "tension": 1.0},
	]
	session.submit_bridge_action("编辑廊桥手柄", &"b1", before, after)
	_check(plan2.get_skybridge(&"b1").nodes[0]["out"] is Vector3
		and plan2.get_skybridge(&"b1").nodes[0]["position"] == Vector3(1, 2, 3),
		"提交编辑应还原规范化后的节点位置与手柄")
	session.undo()
	_check(not plan2.get_skybridge(&"b1").nodes[0].has("out")
		and plan2.get_skybridge(&"b1").nodes[0]["position"] == Vector3.ZERO,
		"撤销应恢复编辑前节点")
	session.redo()
	_check(plan2.get_skybridge(&"b1").nodes[0]["out"] is Vector3,
		"重做应把手柄数组还原为 Vector3")
	_check(plan2.get_skybridge(&"b1").sampled_path(8).size() > 0,
		"重做后曲线采样不应报错")
	session.history.dispose()
	bridge.auto_lift = 1.5
	_check(is_equal_approx(bridge.node_positions()[0].y, 4.1), "自动错开抬升应叠加到节点高度")
	_check(bridge.semantic_data()["nodes"].size() == 3, "语义数据应包含全部节点")

func _test_adaptive_sampling() -> void:
	var bridge := PCGSkybridgeDefinition.new()
	bridge.nodes = [
		{"position": Vector3.ZERO, "tension": 1.0},
		{"position": Vector3(0.2, 0, 0), "tension": 1.0},
	]
	_check(bridge.adaptive_path().size() == 3, "短直跨度应降为最少两个网格分段")
	bridge.set_node_position(1, Vector3(20, 0, 0))
	var long_path := bridge.adaptive_path()
	_check(long_path.size() > bridge.sampled_path(8).size(), "长跨度应比固定八段采样更密")
	var max_length := 0.0
	for index in range(1, long_path.size()):
		max_length = maxf(max_length, long_path[index].distance_to(long_path[index - 1]))
	_check(max_length <= 0.66, "自适应采样的相邻环距离不应明显超过 0.65m")
	bridge.set_node_position(1, Vector3(8, 0, 0))
	var straight_count := bridge.adaptive_path().size()
	bridge.set_node_handle(0, &"out", Vector3(4, 0, 4))
	bridge.set_node_handle(1, &"in", Vector3(-4, 0, 4))
	var curved_path := bridge.adaptive_path()
	_check(curved_path.size() > straight_count, "弯曲跨度应按长度与转角增加分段")
	_check(curved_path[0] == Vector3.ZERO and curved_path[-1] == Vector3(8, 0, 0),
		"自适应采样应保持桥端点不变")

func _test_sloped_bridge(generator: PCGSkybridgeGenerator, catalog: PCGBuildingComponentCatalog) -> void:
	var plan := PCGBuildingPlan.demo()
	var low := _connector(&"conn_low", &"house_l", 1, 0.3, 1)
	var high := _connector(&"conn_tower", &"house_tower", 3, 0.3, 3)
	plan.connectors.append(low)
	plan.connectors.append(high)
	var bridge: PCGSkybridgeDefinition = generator.make_bridge(plan, low, high, &"bridge_slope", catalog)["bridge"]
	plan.skybridges.append(bridge)
	var rise := bridge.node_positions()[2].y - bridge.node_positions()[0].y
	_check(rise > 4.0, "不同楼层的结合点应产生桥面高差，实测 %.2f" % rise)
	var result := generator.build_network(plan, catalog)
	_check(result["errors"].is_empty(), "坡道廊桥应成功生成：%s" % "; ".join(result["errors"]))
	var visual: MeshInstance3D = result["root"].get_child(0)
	var inspector := PCGAssetMeshInspector.new()
	var inspection := inspector.inspect_mesh(visual.mesh)
	_check(inspection["ok"], "坡道廊桥网格应封闭且无退化面：%s" % "; ".join(inspection["errors"]))
	var deck_min := INF
	var deck_max := -INF
	for point in bridge.sampled_path(8):
		deck_min = minf(deck_min, point.y)
		deck_max = maxf(deck_max, point.y)
	_check(deck_max - deck_min > 4.0, "坡道桥面应沿路径连续爬升")
	result["root"].free()

func _test_cross_merge_and_lift(generator: PCGSkybridgeGenerator, catalog: PCGBuildingComponentCatalog) -> void:
	var merged_plan := _crossing_plan(catalog)
	generator.build_network(merged_plan)
	_check(merged_plan.get_skybridge(&"bridge_1") != null
		and merged_plan.get_skybridge(&"bridge_2") != null, "交叉测试计划应包含两条廊桥")
	var first := generator.build_network(merged_plan, catalog)
	_check(first["errors"].is_empty(), "同层交叉廊桥应成功生成：%s" % "; ".join(first["errors"]))
	_check(first["junctions"].size() == 1, "横截面完全重叠的交叉应合并为一个 cross 结构")
	var junction_boxes := 0
	for child in first["root"].get_children():
		if child.get_meta("bridge_role", "") == "skybridge_junction":
			junction_boxes += 1
	_check(junction_boxes == 2, "cross 结构应由两个方向的交汇盒组成")
	first["root"].free()

	var lifted_plan := _crossing_plan(catalog)
	for node in lifted_plan.get_skybridge(&"bridge_2").nodes:
		var position: Vector3 = node["position"]
		position.y = 4.0
		node["position"] = position
	# 错开属于求解阶段：先 resolve_crossings 写回 auto_lift，build_network 只读取结果。
	var solved := generator.resolve_crossings(lifted_plan, catalog)
	var lift := lifted_plan.get_skybridge(&"bridge_2").auto_lift
	_check(lift > 2.1 and lift < 2.3, "较低廊桥应在求解阶段自动错开到净空上方，实测 %+0.2f" % lift)
	_check(solved["lifted"].has("bridge_2"), "求解结果应标记被抬升的廊桥")
	var second := generator.build_network(lifted_plan, catalog)
	_check(second["junctions"].is_empty(), "垂直重叠不足 60% 的交叉不应合并")
	_check(second["lifted"].has("bridge_2"), "生成结果应上报已错开的廊桥")
	var deck_after := INF
	for point in lifted_plan.get_skybridge(&"bridge_2").sampled_path(8):
		deck_after = minf(deck_after, point.y)
	_check(deck_after >= 5.6 - 0.001, "错开后桥面应位于下层桥顶之上")
	var digest_before: String = second["root"].get_meta("semantic_digest")
	var repeat := generator.build_network(lifted_plan, catalog)
	_check(is_equal_approx(lifted_plan.get_skybridge(&"bridge_2").auto_lift, lift)
			and repeat["root"].get_meta("semantic_digest") == digest_before,
		"重复构建不得再修改 auto_lift，语义摘要必须保持一致")
	second["root"].free()
	repeat["root"].free()

	var boundary_plan := _crossing_plan(catalog)
	for node in boundary_plan.get_skybridge(&"bridge_2").nodes:
		var position: Vector3 = node["position"]
		position.y = 3.5
		node["position"] = position
	var third := generator.build_network(boundary_plan, catalog)
	_check(third["junctions"].size() == 1, "重叠 70%（超过 60%）的交叉仍应合并")
	third["root"].free()

# 截面调整隔离：修改一座桥的宽高，其他桥的数据与网格必须保持不变。
func _test_section_isolation(generator: PCGSkybridgeGenerator, catalog: PCGBuildingComponentCatalog) -> void:
	var plan := _crossing_plan(catalog)
	var first_bridge := plan.get_skybridge(&"bridge_1")
	var second_bridge := plan.get_skybridge(&"bridge_2")
	var second_before := PCGCanonicalSerializer.hash_document(second_bridge.semantic_data())
	var before_root := generator.build_network(plan, catalog)
	var before_aabb := AABB()
	for child in before_root["root"].get_children():
		if child.get_meta("bridge_id", &"") == &"bridge_2":
			before_aabb = child.mesh.get_aabb()
	first_bridge.width = 4.0
	first_bridge.height = 5.0
	var after_root := generator.build_network(plan, catalog)
	_check(is_equal_approx(second_bridge.width, 2.0) and is_equal_approx(second_bridge.height, 3.0),
		"调整一座桥截面不应改变其他桥的宽高数据")
	_check(PCGCanonicalSerializer.hash_document(second_bridge.semantic_data()) == second_before,
		"调整一座桥截面不应改变其他桥的语义摘要")
	var second_visual: MeshInstance3D = null
	for child in after_root["root"].get_children():
		if child.get_meta("bridge_id", &"") == &"bridge_2":
			second_visual = child
	_check(second_visual != null and second_visual.mesh.get_aabb().is_equal_approx(before_aabb),
		"调整一座桥截面不应改变其他桥的网格")
	before_root["root"].free()
	after_root["root"].free()

func _test_determinism(generator: PCGSkybridgeGenerator, catalog: PCGBuildingComponentCatalog) -> void:
	var plan := PCGBuildingPlan.demo()
	var first := _connector(&"conn_a", &"house_l", 1, 0.5, 1)
	var second := _connector(&"conn_b", &"house_tower", 3, 0.5, 1)
	plan.connectors.append(first)
	plan.connectors.append(second)
	plan.skybridges.append(generator.make_bridge(plan, first, second, &"bridge_x", catalog)["bridge"])
	var one := generator.build_network(plan)
	var two := generator.build_network(plan)
	_check(one["errors"].is_empty() and two["errors"].is_empty(), "确定性测试网络应生成成功")
	_check(one["root"].get_meta("semantic_digest") == two["root"].get_meta("semantic_digest"),
		"同输入的廊桥网络语义摘要必须一致")
	one["root"].free()
	two["root"].free()

func _test_workbench_integration() -> void:
	var scene: PackedScene = load("res://scenes/building_workbench.tscn")
	var workbench = scene.instantiate()
	root.add_child(workbench)
	await process_frame
	await physics_frame
	_check(workbench.plan.connectors.size() == 2, "工作台演示应包含两个结合点")
	_check(workbench.plan.skybridges.size() == 1, "工作台演示应包含一条示例廊桥")
	_check(workbench.skybridge_root != null, "工作台应已生成廊桥显示")
	var bridge_nodes := 0
	for child in workbench.skybridge_root.get_children():
		if child.get_meta("bridge_role", "") == "skybridge":
			bridge_nodes += 1
	_check(bridge_nodes == 1, "演示应渲染一条廊桥")
	var inspector := PCGAssetMeshInspector.new()
	for child in workbench.skybridge_root.get_children():
		var inspection := inspector.inspect_mesh(child.mesh)
		_check(inspection["ok"], "廊桥网格应封闭且无退化面：%s / %s" % [child.name, inspection["errors"]])
	workbench._on_connector_placed(&"house_l", 4, 0.5)
	workbench._on_connector_placed(&"house_tower", 1, 0.5)
	_check(workbench.plan.connectors.size() == 4, "标注结合点应加入平面数据")
	workbench._create_skybridge()
	_check(workbench.plan.skybridges.size() == 2, "生成廊桥应连接两个空闲结合点")
	workbench.undo_redo.undo()
	_check(workbench.plan.skybridges.size() == 1, "撤销应移除新生成的廊桥")
	_check(workbench.plan.connectors.size() == 4, "撤销廊桥不应影响结合点")
	workbench.undo_redo.redo()
	_check(workbench.plan.skybridges.size() == 2, "重做应恢复廊桥")
	workbench.plan_editor.selected_bridge_id = &"bridge_2"
	workbench._delete_selected_bridge()
	_check(workbench.plan.skybridges.size() == 1, "删除应移除选中廊桥")
	_check(workbench.plan.connectors.size() == 2, "删除廊桥应级联移除两端入口结合点")
	workbench.undo_redo.undo()
	_check(workbench.plan.skybridges.size() == 2 and workbench.plan.connectors.size() == 4,
		"撤销删除应同时恢复廊桥与两端入口")
	workbench._on_connector_selected(&"conn_l_tower")
	workbench._on_connector_floor_changed(3.0)
	_check(workbench.plan.get_connector(&"conn_l_tower").floor == 3, "修改结合点楼层应写入数据")
	var demo_bridge = workbench.plan.get_skybridge(&"bridge_demo")
	_check(is_equal_approx(demo_bridge.node_positions()[0].y, 3.0 * 2.6),
		"已连接廊桥端点应随结合点楼层升高")
	workbench.undo_redo.undo()
	_check(workbench.plan.get_connector(&"conn_l_tower").floor == 1, "撤销应恢复结合点楼层")
	workbench.undo_redo.redo()
	var bridge = workbench.plan.get_skybridge(&"bridge_2")
	bridge.set_node_tension(1, 0.0)
	bridge.set_node_position(1, Vector3(1.8, 3.4, -1.0))
	workbench._sync_skybridges()
	_check(workbench.skybridge_root != null, "节点编辑后廊桥网络应重建")
	var stable_root: Node3D = workbench.skybridge_root
	workbench._sync_skybridges()
	_check(workbench.skybridge_root == stable_root, "无变化的同步不得重复重建廊桥网络")
	workbench.undo_redo.undo()
	workbench.undo_redo.undo()
	_check(workbench.plan.get_skybridge(&"bridge_2") == null, "连续撤销应回到标注前状态")
	workbench._on_bridge_node_insert(&"bridge_demo", Vector3(1.0, 2.6, -1.0))
	_check(workbench.plan.get_skybridge(&"bridge_demo").nodes.size() == 4, "增加节点应插入桥曲线")
	workbench._on_bridge_node_remove(&"bridge_demo", 1)
	_check(workbench.plan.get_skybridge(&"bridge_demo").nodes.size() == 3, "减少节点应移除内部节点")
	workbench.undo_redo.undo()
	_check(workbench.plan.get_skybridge(&"bridge_demo").nodes.size() == 4, "撤销应恢复被删节点")
	workbench._on_bridge_node_remove(&"bridge_demo", 0)
	_check(workbench.plan.get_skybridge(&"bridge_demo") == null, "删除端点应移除整条廊桥")
	_check(workbench.plan.get_connector(&"conn_l_tower") == null, "删除端点应级联移除入口结合点")
	workbench.undo_redo.undo()
	_check(workbench.plan.get_skybridge(&"bridge_demo") != null
		and workbench.plan.get_connector(&"conn_l_tower") != null, "撤销应恢复廊桥与入口")
	workbench._on_bridge_node_remove(&"bridge_demo",
		workbench.plan.get_skybridge(&"bridge_demo").nodes.size() - 1)
	_check(workbench.plan.get_skybridge(&"bridge_demo") == null
		and workbench.plan.get_connector(&"conn_tower_l") == null, "删除终结点也应删除整条廊桥与入口")
	workbench.undo_redo.undo()
	_check(workbench.plan.get_skybridge(&"bridge_demo") != null, "撤销终结点删除应恢复廊桥")
	_check(workbench.gizmos.grips.size() > 0, "主视图应生成截面与贝塞尔手柄")
	workbench._on_gizmo_toggle(false)
	_check(not workbench.gizmos.visible, "取消勾选手柄开关应隐藏主视图手柄")
	workbench._on_gizmo_toggle(true)
	_check(workbench.gizmos.visible, "勾选手柄开关应重新显示主视图手柄")
	var first_grip: Dictionary = workbench.gizmos.grips[0]
	var grip_screen: Vector2 = workbench.camera.unproject_position(first_grip["position"])
	var picked: Dictionary = workbench.gizmos.pick(grip_screen)
	_check(not picked.is_empty() and picked["bridge_id"] == first_grip["bridge_id"],
		"主视图拾取应命中手柄位置")
	var handle_grip := {}
	for grip in workbench.gizmos.grips:
		if grip["kind"] == "handle":
			handle_grip = grip
			break
	if not handle_grip.is_empty():
		var meta: Dictionary = handle_grip["meta"]
		var base_offset: Vector3 = handle_grip["position"] - meta["node"]
		workbench._main_drag = handle_grip
		workbench._main_drag_start_screen = Vector2(400, 300)
		workbench._main_drag_start_offset = base_offset
		workbench._main_drag_ppm = 0.02
		workbench._drag_main(Vector2(520, 340))
		var edited_bridge = workbench.plan.get_skybridge(handle_grip["bridge_id"])
		var new_offset: Vector3 = edited_bridge.node_handle(int(meta["index"]), meta["handle"])
		_check(is_equal_approx(new_offset.y, base_offset.y - 0.8),
			"主视图手柄上下拖拽应按比例改变垂直分量")
		_check(is_equal_approx(new_offset.x, base_offset.x)
			and is_equal_approx(new_offset.z, base_offset.z),
			"水平鼠标移动不应改变手柄水平分量")
		workbench._main_drag = {}
	else:
		_check(false, "应存在贝塞尔手柄握把")
	var section_grip := {}
	for grip in workbench.gizmos.grips:
		if grip["kind"] == "width":
			section_grip = grip
			break
	if not section_grip.is_empty():
		var drag: Dictionary = workbench.gizmos.drag_value(section_grip,
			workbench.camera.unproject_position(section_grip["position"]))
		_check(drag.has("width"), "截面宽度拖拽应返回宽度数值")
	else:
		_check(false, "应存在截面宽度握把")
	workbench._on_bridge_node_selected(&"bridge_demo", 0)
	workbench._on_node_height_changed(3.0 * 2.6)
	_check(workbench.plan.get_connector(&"conn_l_tower").floor == 3,
		"端点高度调整应换算为楼层写回结合点")
	_check(is_equal_approx(workbench.plan.get_skybridge(&"bridge_demo").node_positions()[0].y, 7.8),
		"桥端点应随高度调整升到新楼层")
	# 联动不应重置用户编辑的中间节点与手柄
	var demo_bridge2 = workbench.plan.get_skybridge(&"bridge_demo")
	demo_bridge2.set_node_position(1, Vector3(1.5, 3.2, -0.5))
	demo_bridge2.set_node_handle(1, &"out", Vector3(0.5, 0.0, 1.0))
	workbench._apply_connector_floor(workbench.plan.get_connector(&"conn_l_tower"), 2)
	_check(demo_bridge2.nodes[1]["position"] == Vector3(1.5, 3.2, -0.5), "结合点联动不应重置中间节点")
	_check(demo_bridge2.has_node_handle(1, &"out"), "结合点联动不应清除贝塞尔手柄")
	# 顶视图手柄对未显式设置的节点也应可拾取（推导手柄）
	var demo_positions = demo_bridge2.node_positions()
	var derived_out: Vector3 = (demo_positions[1] - demo_positions[0]) * (demo_bridge2.node_tension(0) / 3.0)
	var derived_screen: Vector2 = workbench.plan_editor.world_to_screen(
		Vector2(demo_positions[0].x + derived_out.x, demo_positions[0].z + derived_out.z))
	var handle_hit: Dictionary = workbench.plan_editor._pick_bridge_node(derived_screen)
	_check(not handle_hit.is_empty() and handle_hit.get("handle", &"") == &"out",
		"顶视图默认节点也应显示并可拾取推导贝塞尔手柄")
	workbench._on_connector_drag_started(&"conn_l_tower")
	workbench._on_connector_moved(&"conn_l_tower", Vector3(0.2, 0.0, -1.75))
	_check(is_equal_approx(workbench.plan.get_connector(&"conn_l_tower").edge_t, 0.125),
		"结合点应吸附到建筑轮廓最近点")
	_check(absf(workbench.plan.get_skybridge(&"bridge_demo").node_positions()[0].z + 1.75) < 0.001,
		"桥端点应与结合点锁定联动")
	workbench._on_connector_move_finished(&"conn_l_tower")
	workbench._on_bridge_node_moved(&"bridge_demo", 0, Vector3(0.2, 0.0, -0.25))
	_check(is_equal_approx(workbench.plan.get_connector(&"conn_l_tower").edge_t, 0.875),
		"桥端点拖动应约束在建筑轮廓上")
	workbench._on_connector_remove_requested(&"conn_l_tower")
	_check(workbench.plan.get_skybridge(&"bridge_demo") == null, "删除结合点应移除关联廊桥")
	_check(workbench.plan.get_connector(&"conn_tower_l") != null, "另一端结合点应保留以便重新标注")
	workbench.undo_redo.undo()
	_check(workbench.plan.get_skybridge(&"bridge_demo") != null, "撤销应恢复结合点与廊桥")
	workbench._set_editor_mode(PCGBuildingPlanEditor.InteractionMode.BRIDGE_ADD, "")
	_check(workbench._mode_buttons[PCGBuildingPlanEditor.InteractionMode.BRIDGE_ADD].button_pressed
		and not workbench._mode_buttons[PCGBuildingPlanEditor.InteractionMode.BRIDGE_REMOVE].button_pressed,
		"增加节点按钮应高亮且与减少节点互斥")
	_check(workbench._mode_buttons[PCGBuildingPlanEditor.InteractionMode.BRIDGE_NODE].button_pressed,
		"增/减节点激活时桥节点编辑父模式也保持高亮")
	workbench._set_editor_mode(PCGBuildingPlanEditor.InteractionMode.FOOTPRINT, "")
	workbench._on_bridge_section_started(&"bridge_demo")
	workbench._on_bridge_section_changed(&"bridge_demo", &"width", 3.0)
	workbench._on_bridge_section_changed(&"bridge_demo", &"height", 4.0)
	workbench._on_bridge_section_finished(&"bridge_demo")
	_check(is_equal_approx(workbench.plan.get_skybridge(&"bridge_demo").width, 3.0),
		"截面宽度调整应写入桥数据")
	_check(is_equal_approx(workbench.plan.get_skybridge(&"bridge_demo").height, 4.0),
		"截面高度调整应写入桥数据")
	workbench.undo_redo.undo()
	_check(is_equal_approx(workbench.plan.get_skybridge(&"bridge_demo").width, 2.0),
		"撤销应恢复调整前的截面尺寸")
	workbench._on_bridge_node_selected(&"bridge_demo", 0)
	demo_bridge = workbench.plan.get_skybridge(&"bridge_demo")
	var middle_before: Vector3 = demo_bridge.nodes[1]["position"]
	var node_count_before: int = demo_bridge.nodes.size()
	var displaced := Vector3(1.5, 0.4, -0.75)
	var displaced_position: Vector3 = demo_bridge.nodes[0]["position"] + displaced
	demo_bridge.set_node_position(0, displaced_position)
	workbench._sync_skybridges()
	var old_skybridge_root: Node3D = workbench.skybridge_root
	var old_first_building: Node3D = workbench.building_nodes[&"house_l"]
	var old_second_building: Node3D = workbench.building_nodes[&"house_tower"]
	_check(not workbench.regenerate_bridge_button.disabled, "选中廊桥后重新生成按钮应可用")
	workbench.regenerate_bridge_button.pressed.emit()
	var first_anchor: Dictionary = workbench.plan.get_connector(&"conn_l_tower").anchor(
		workbench.plan.get_footprint(&"house_l"))
	var second_anchor: Dictionary = workbench.plan.get_connector(&"conn_tower_l").anchor(
		workbench.plan.get_footprint(&"house_tower"))
	var expected_first: Vector3 = first_anchor["position"] - first_anchor["outward"] * PCGSkybridgeGenerator.RECESS_DEPTH
	var expected_second: Vector3 = second_anchor["position"] - second_anchor["outward"] * PCGSkybridgeGenerator.RECESS_DEPTH
	_check(demo_bridge.nodes[0]["position"].is_equal_approx(expected_first)
		and demo_bridge.nodes[-1]["position"].is_equal_approx(expected_second),
		"重新生成应将两个桥端点重新吸附到建筑结合点")
	_check(demo_bridge.nodes.size() == node_count_before
		and demo_bridge.nodes[1]["position"] == middle_before,
		"重新生成应保留中间节点与用户编辑")
	_check(workbench.building_nodes[&"house_l"] != old_first_building
		and workbench.building_nodes[&"house_tower"] != old_second_building,
		"重新生成应强制重建两端建筑及门框")
	_check(workbench.skybridge_root != old_skybridge_root
		and workbench.skybridge_root.get_child(0).get_meta("path_segment_count")
			== demo_bridge.adaptive_path().size() - 1,
		"重新生成应强制按自适应分段重建桥身")
	workbench.undo_redo.undo()
	_check(workbench.plan.get_skybridge(&"bridge_demo").nodes[0]["position"].is_equal_approx(
		displaced_position), "撤销重新生成应恢复操作前端点")
	workbench.undo_redo.clear_history()
	workbench.queue_free()
	await process_frame

func _signed_volume(mesh: Mesh) -> float:
	var volume := 0.0
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for index in range(0, indices.size(), 3):
			volume += vertices[indices[index]].dot(
				vertices[indices[index + 1]].cross(vertices[indices[index + 2]])) / 6.0
	return volume

func _connector(id: StringName, building: StringName, edge: int, t: float, floor: int) -> PCGSkybridgeConnector:
	var connector := Connector.new()
	connector.id = id
	connector.building_id = building
	connector.edge_index = edge
	connector.edge_t = t
	connector.floor = floor
	return connector

# 两栋相对建筑 + 两条在中段交叉的廊桥。
func _crossing_plan(catalog: PCGBuildingComponentCatalog) -> PCGBuildingPlan:
	var plan := PCGBuildingPlan.new()
	var west := PCGBuildingFootprint.new()
	west.id = &"west"
	west.polygon = PackedVector2Array([
		Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	west.floors = 3
	var east := PCGBuildingFootprint.new()
	east.id = &"east"
	east.polygon = PackedVector2Array([
		Vector2(10, 0), Vector2(14, 0), Vector2(14, 4), Vector2(10, 4)])
	east.floors = 3
	plan.footprints.append(west)
	plan.footprints.append(east)
	var connectors := [
		_connector(&"c1", &"west", 1, 0.2, 1),
		_connector(&"c2", &"east", 3, 0.2, 1),
		_connector(&"c3", &"west", 1, 0.8, 1),
		_connector(&"c4", &"east", 3, 0.8, 1),
	]
	for connector in connectors:
		plan.connectors.append(connector)
	var generator := PCGSkybridgeGenerator.new()
	plan.skybridges.append(generator.make_bridge(plan, connectors[0], connectors[1], &"bridge_1", catalog)["bridge"])
	plan.skybridges.append(generator.make_bridge(plan, connectors[2], connectors[3], &"bridge_2", catalog)["bridge"])
	return plan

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

func _total_windows(building: Node3D) -> int:
	var count := 0
	var components: Node3D = building.get_node("StandardComponents")
	for child in components.get_children():
		if int(child.get_meta("component_role", -1)) == PCGBuildingComponentDefinition.Role.WINDOW:
			count += 1
	return count

func _finish() -> void:
	if checks != 133:
		failures.append("实际执行检查数 %d 与预期 133 不符，可能存在脚本错误中断了测试" % checks)
	if failures.is_empty():
		print("SKYBRIDGE_TEST_RESULT: PASS checks=%d" % checks)
		quit(0)
	else:
		for failure in failures:
			push_error("SKYBRIDGE_TEST: " + failure)
		print("SKYBRIDGE_TEST_RESULT: FAIL checks=%d failures=%d" % [checks, failures.size()])
		quit(1)

func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
