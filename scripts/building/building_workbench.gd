extends Node3D

const Plan = preload("res://scripts/building/building_plan.gd")
const Footprint = preload("res://scripts/building/building_footprint.gd")
const Catalog = preload("res://scripts/building/building_component_catalog.gd")
const Generator = preload("res://scripts/building/building_generator.gd")
const PlanEditor = preload("res://scripts/building/building_plan_editor.gd")
const Connector = preload("res://scripts/building/skybridge_connector.gd")
const SkybridgeGen = preload("res://scripts/building/skybridge_generator.gd")
const Gizmos = preload("res://scripts/building/skybridge_gizmos.gd")
const MeshBuildUtil = preload("res://addons/pcg_shared/mesh_build_util.gd")
const InteriorGen = preload("res://scripts/building/building_interior_generator.gd")
const DetailWindow = preload("res://scripts/building/building_detail_window.gd")
const DecorationRule = preload("res://scripts/building/facade_decoration_rule.gd")
const Attach = preload("res://scripts/building/wall_attach.gd")
const AttachGizmos = preload("res://scripts/building/wall_attach_gizmos.gd")
const RoadController = preload("res://scripts/building/road_controller.gd")
const RoadGenerator = preload("res://scripts/building/road_generator.gd")
const RoadGizmos = preload("res://scripts/building/road_gizmos.gd")

class FitIconButton extends Button:
	func _draw() -> void:
		var center := size * 0.5
		var color := get_theme_color("font_color")
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				var start := center + Vector2(sx, sy) * 9.0
				var direction := -Vector2(sx, sy).normalized()
				var tip := start + direction * 6.0
				var side := Vector2(-direction.y, direction.x) * 2.2
				draw_line(start, tip, color, 1.5, true)
				draw_line(tip, tip - direction * 3.0 + side, color, 1.5, true)
				draw_line(tip, tip - direction * 3.0 - side, color, 1.5, true)

const Doc = preload("res://scripts/building/plan_document.gd")
const Review = preload("res://scripts/building/asset_review.gd")
var assets := preload("res://scripts/building/plan_assets.gd").new()
var project_path := Doc.PATH
var landscape := Node3D.new()
var infrastructure
var tool_scroll: ScrollContainer
var menu := preload("res://scripts/building/workbench_menu.gd").new()
var left_panel: PanelContainer
var title_panel: PanelContainer
var road_node_tools := VBoxContainer.new()
var road_finish: Button
var road_apply: Button
var road_cancel: Button
var road_start: Button
var road_delete: Button
var road_import: Button
var current_floor_button: Button
var ground_road_tools: VBoxContainer
var road_root: Node3D
var road_list := OptionButton.new()
var road_width_spin: SpinBox
var road_kind_option := OptionButton.new()
var road_height_spin: SpinBox
var road_node_height_spin: SpinBox
var road_gizmos: Node3D
var road_impact_root: Node3D
var _road_impact_signature := ""
var _road_drag: Dictionary = {}
var _road_draft_heights: Array = []
var _road_selected_node := -1
var _road_ui_updating := false
var road_policy := OptionButton.new()
var road_status: Label
var road_drawing := false
var road_candidate: PCGGroundRoad
var road_preview_result := {}
var _road_syncing := false
var surface_window: Window
var pipe_pid := -1
var attachment_button := Button.new()
var initial_selection := ""
var plan: PCGBuildingPlan
var catalog := PCGBuildingComponentCatalog.new()
var generator := PCGBuildingGenerator.new()
var skybridge_generator := SkybridgeGen.new()
var building_root: Node3D
var ground: MeshInstance3D
var skybridge_root: Node3D
var building_nodes: Dictionary = {}
# Only populated during the synchronous plan commit. Never goes into undo data.
var _verified_roots := {}
var selected_id: StringName = &""
var selected_section_id: StringName = &""
var selected_ids: Array[StringName] = []
var selected_bridge_id: StringName = &""
var selected_connector_id: StringName = &""
var selected_node_index: int = -1
var camera: Camera3D
var gizmos: PCGSkybridgeGizmos
var attachment_gizmos: Node3D
var selected_attachment_id := ""
var selected_attachment_building_id: StringName = &""
var attachment_place_component := ""
var attachment_panel: VBoxContainer
var attachment_label: Label
var attachment_width_spin: SpinBox
var attachment_height_spin: SpinBox
var attachment_u_spin: SpinBox
var attachment_y_spin: SpinBox
var _attachment_drag: Dictionary = {}
var _attachment_drag_before: Dictionary = {}
var _updating_attachment_ui := false
var right_panel: PanelContainer
var _main_drag: Dictionary = {}
var _main_drag_before: Dictionary = {}
var _main_drag_start_screen := Vector2.ZERO
var _main_drag_start_offset := Vector3.ZERO
var _main_drag_ppm: float = 0.01
var _connector_drag_before: Dictionary = {}
var camera_target := Vector3(0.8, 7.55, 1.0)
var camera_yaw: float = -0.28
var camera_pitch: float = 0.58
var camera_distance: float = 33.0
var orbiting := false
var camera_panning := false
var _last_orbit_position := Vector2.ZERO
var _last_camera_pan_position := Vector2.ZERO
var plan_editor: PCGBuildingPlanEditor
var detail_window: Window
var detail_plan_editor: PCGBuildingPlanEditor
var detail_zoom_label: Label
var detail_selected_label: Label
var detail_floors_spin: SpinBox
var detail_floor_height_spin: SpinBox
var detail_seed_spin: SpinBox
var decoration_panel: VBoxContainer
var detail_decoration_panel: VBoxContainer
var _decoration_controls_updating := false
var fusion_mode_option: OptionButton
var detail_fusion_mode_option: OptionButton
var fusion_height_mode: int = 0
var detail_footprint_tab_button: Button
var detail_skybridge_tab_button: Button
var detail_tension_spin: SpinBox
var detail_node_height_spin: SpinBox
var detail_connector_floor_spin: SpinBox
var detail_regenerate_bridge_button: Button
var detail_delete_bridge_button: Button
var _detail_mode_buttons: Dictionary = {}
var fusion_button: Button
var separate_button: Button
var detail_fusion_button: Button
var detail_separate_button: Button
var mount_editor := preload("res://scripts/building/facade_mount_editor.gd").new()
var floor_tools := preload("res://scripts/building/interior_floor_tools.gd").new()
var floor_tab: Button
var plan_hint: Label
var interior_button: Button
var template_dialog := preload("res://scripts/building/interior_template_editor.gd").new()
var route_dialog := preload("res://scripts/building/interior_editor.gd").new()
var _interior_preview_id: StringName = &""
var _interior_camera_backup: Dictionary = {}
var _interior_material_backup: Dictionary = {}
var _interior_transparent_material: StandardMaterial3D
var footprint_tab_button: Button
var skybridge_tab_button: Button
var regenerate_bridge_button: Button
var status_label: Label
var stats_label: Label
var selected_label: Label
var bridge_info_label: Label
var floors_spin: SpinBox
var floor_height_spin: SpinBox
var seed_spin: SpinBox
var panel_preview_check: CheckBox
var panel_width_spin: SpinBox
var fuse_panels_button: Button
var connector_floor_spin: SpinBox
var tension_spin: SpinBox
var node_height_spin: SpinBox
var session: BuildingPlanSession
# 兼容入口：plan/快照/撤销统一经 BuildingPlanSession 的 PCGEditCommandHistory 适配。
var undo_redo: PCGEditCommandHistory
var _drag_before: Dictionary = {}
var _vertex_edit_valid := true
var _vertex_changed := false
var _anchor_positions := {}
var _original_mounts := {}
var _original_routes := {}
var _bridge_drag_before: Dictionary = {}
var _last_param_snapshot: Dictionary = {}
var _skybridge_digest: String = ""
var _mode_buttons: Dictionary = {}

func _ready() -> void:
	get_window().title = "建筑平面工作台  ·  PCG Pipeline"
	_build_environment()
	_build_camera()
	catalog.load_from("res://assets/building_components")
	if plan == null:
		plan = Plan.demo()
		_setup_demo_skybridge()
	assets.scan()
	add_child(landscape)
	session = BuildingPlanSession.new(plan, _on_session_apply)
	undo_redo = session.history
	building_root = Node3D.new()
	building_root.name = "Buildings"
	add_child(building_root)
	road_root = Node3D.new()
	road_root.name = "GroundRoads"
	add_child(road_root)
	_build_ui()
	_update_terrain()
	gizmos = Gizmos.new()
	gizmos.camera = camera
	add_child(gizmos)
	attachment_gizmos = AttachGizmos.new()
	attachment_gizmos.camera = camera
	add_child(attachment_gizmos)
	road_gizmos = RoadGizmos.new()
	road_gizmos.camera = camera
	add_child(road_gizmos)
	road_impact_root = Node3D.new()
	road_impact_root.name = "RoadImpactPreview"
	add_child(road_impact_root)
	_sync_plan()
	if not plan.footprints.is_empty():
		var first := plan.get_footprint(initial_selection) if initial_selection != "" else null
		if first == null:
			first = plan.footprints[0]
		_select_footprint(first.id)
		if initial_selection != "":
			var mid := (first.polygon[0]+first.polygon[2])*.5
			camera_target = Vector3(mid.x,first.height()*.5,mid.y)
			camera_distance = 31
			plan_editor.fit_to_content()
	_update_camera()

func _setup_demo_skybridge() -> void:
	var first := Connector.new()
	first.id = &"conn_l_tower"
	first.building_id = &"house_l"
	first.edge_index = 1
	first.edge_t = 0.5
	first.floor = 1
	var second := Connector.new()
	second.id = &"conn_tower_l"
	second.building_id = &"house_tower"
	second.edge_index = 3
	second.edge_t = 0.5
	second.floor = 1
	plan.connectors.append(first)
	plan.connectors.append(second)
	var made := skybridge_generator.make_bridge(plan, first, second, &"bridge_demo", catalog)
	if made["errors"].is_empty():
		plan.skybridges.append(made["bridge"])

func _build_environment() -> void:
	var world_environment := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("15242c")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("c5d9df")
	environment.ambient_light_energy = 0.5
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world_environment.environment = environment
	add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -32.0, 0.0)
	sun.light_color = Color("ffe2ba")
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-28.0, 145.0, 0.0)
	fill.light_color = Color("8bbce0")
	fill.light_energy = 0.3
	add_child(fill)
	ground = MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(30.0, 0.2, 30.0)
	ground.mesh = mesh
	ground.position.y = -0.12
	ground.material_override = MaterialLibrary.solid(&"building/ground", Color("283c42"), 0.94)
	add_child(ground)

func _build_camera() -> void:
	camera = Camera3D.new()
	camera.fov = 45.0
	camera.near = 0.05
	camera.far = 2000.0
	camera.current = true
	add_child(camera)

func _build_ui() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	title_panel = PanelContainer.new()
	title_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	title_panel.offset_left = 18.0
	title_panel.offset_top = 16.0
	title_panel.offset_right = -18.0
	title_panel.offset_bottom = 94.0
	canvas.add_child(title_panel)
	var title_box := VBoxContainer.new()
	title_panel.add_child(title_box)
	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation",8)
	title_box.add_child(toolbar)
	var title := Label.new()
	title.text = "  建筑平面工作台"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 21)
	toolbar.add_child(title)
	for item in [["撤销",_history_step.bind(false)],["重做",_history_step.bind(true)],["放大顶视图",_open_detail_window],["表面组件",_open_surface],["管道组件",_open_pipes],["资产需求",_review_assets],["读取方案",_read_plan],["保存方案",_save_plan]]:
		var button := Button.new()
		button.text = item[0]
		button.name = item[0]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(item[1])
		toolbar.add_child(button)
		if item[0]=="放大顶视图":
			button.add_theme_color_override("font_color",Color("8ee9d0"))
	attachment_button.toggle_mode = true
	attachment_button.button_pressed = true
	attachment_button.focus_mode = Control.FOCUS_NONE
	attachment_button.text = "显示自动组件  ✓"
	attachment_button.tooltip_text = "对照建筑白盒与实际生成的门窗、檐口、立面及屋顶组件。仅切换可见性。"
	attachment_button.toggled.connect(_show_attachments)
	toolbar.add_child(attachment_button)
	toolbar.move_child(attachment_button,4)
	var draft := MenuButton.new()
	draft.text = "实验 ▾"
	var actions := [["从黑白图提取建筑轮廓",_open_mask],["切换斜坡演示",_toggle_terrain],["样本沿路布置",_open_sample],["道路草案",_open_layout],["审阅布置提案",_review_layout],
		["添加四层机库示例",mount_editor.add_example]]
	for item in actions:
		draft.get_popup().add_item(item[0])
	draft.get_popup().id_pressed.connect(func(i): actions[i][1].call())
	toolbar.add_child(draft)
	status_label = Label.new()
	status_label.clip_text = true
	status_label.text = "  在左侧顶视图拖动建筑或顶点，Shift 加选相接建筑后可融合。门窗、屋顶与廊桥随平面更新。"
	status_label.add_theme_color_override("font_color", Color("bdd8df"))
	title_box.add_child(status_label)

	left_panel = PanelContainer.new()
	left_panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left_panel.offset_left = 18.0
	left_panel.offset_top = 112.0
	left_panel.offset_right = 354.0
	left_panel.offset_bottom = -18.0
	canvas.add_child(left_panel)
	var left_margin := MarginContainer.new()
	left_margin.add_theme_constant_override("margin_left", 10)
	left_margin.add_theme_constant_override("margin_right", 10)
	left_margin.add_theme_constant_override("margin_top", 10)
	left_margin.add_theme_constant_override("margin_bottom", 10)
	left_panel.add_child(left_margin)
	var left_layout := VBoxContainer.new()
	left_layout.add_theme_constant_override("separation", 8)
	left_margin.add_child(left_layout)
	plan_editor = _make_plan_editor()
	left_layout.add_child(plan_editor)
	_install_view_controls(plan_editor)
	var detail_entry := Button.new()
	detail_entry.name = "OpenDetailEditor"
	detail_entry.text = "放大编辑"
	detail_entry.tooltip_text = "打开独立顶视图编辑窗口，与主窗口共享选择和撤销记录"
	detail_entry.focus_mode = Control.FOCUS_NONE
	detail_entry.position = Vector2(8, 8)
	detail_entry.custom_minimum_size = Vector2(88, 32)
	detail_entry.add_theme_color_override("font_color", Color("8ee9d0"))
	detail_entry.pressed.connect(_open_detail_window)
	plan_editor.add_child(detail_entry)
	_add_hint(left_layout, "拖边移墙 · 双击加点 · 选点开手柄 · 滚轮缩放")
	plan_hint = left_layout.get_child(-1)
	tool_scroll = ScrollContainer.new()
	tool_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tool_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_layout.add_child(tool_scroll)
	left_layout.add_child(menu)
	left_layout.move_child(menu,tool_scroll.get_index())
	var right_scroll := ScrollContainer.new()
	menu.setup(tool_scroll,right_scroll)
	menu.requested.connect(_choose_tool)
	footprint_tab_button = menu.buttons.building
	floor_tab = menu.buttons.interior
	skybridge_tab_button = menu.buttons.bridge
	_build_tools()
	_build_inspector(canvas,right_scroll)
	menu.select("building")

func _build_tools() -> void:
	var building: VBoxContainer = menu.pages.building
	_button(building,"＋ 新增建筑",_add_footprint)
	plan_editor.add_outline_tools(building)
	_button(building,"沿中心轴切分",_split_selected)
	fusion_mode_option = _make_fusion_mode_option()
	building.add_child(fusion_mode_option)
	var combine := HBoxContainer.new()
	building.add_child(combine)
	fusion_button = _button(combine,"合并建筑",_fuse_selected)
	separate_button = _button(combine,"分离建筑",_separate_selected)
	for action in [fusion_button,separate_button]:
		action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action.disabled = true
	_add_hint(building,"按住 Shift 多选相接或相交的建筑后可合并。")
	_button(building,"内院 · 拆为楼翼或重组整栋",func(): preload("res://scripts/map_import/courtyard.gd").toggle(self))
	_button(building,"编辑各楼翼",func(): preload("res://scripts/map_import/courtyard.gd").edit(self))
	var actions := HBoxContainer.new()
	building.add_child(actions)
	_button(actions,"修复建筑",_repair_selected).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(actions,"删除建筑",_delete_selected).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var interior: VBoxContainer = menu.pages.interior
	current_floor_button = _button(interior,"编辑当前层",floor_tools.enter)
	interior.add_child(floor_tools)
	floor_tools.setup(self,plan_editor)
	_button(interior,"编辑标准层",_edit_routes)
	add_child(route_dialog)
	route_dialog.submitted.connect(_submit_routes)
	add_child(template_dialog)
	template_dialog.submitted.connect(_submit_template)
	_button(interior,"布局模板与门洞检查",_templates)
	_button(interior,"导入室内平面图 / JSON",func():
		_templates()
		if template_dialog.visible: template_dialog._browse(false))
	interior_button = _button(interior,"侧视查看内部",_toggle_interior_preview)
	interior_button.disabled = true
	_button(interior,"＋ 添加三层办公楼示例",floor_tools.example)
	var facade: VBoxContainer = menu.pages.facade
	var edit_deco := _button(facade, "窗外装饰 · 空调外机等", _show_decoration_rules)
	edit_deco.name = "EditWindowDecorations"
	edit_deco.add_theme_color_override("font_color",Color("8ee9d0"))
	_add_hint(facade,"右栏手动门窗可开洞。下方仅贴墙展示，自动门窗会避让。")
	var names := PackedStringArray()
	for definition in catalog.definitions:
		if definition.id == &"hangar_door_basic" or definition.is_window_decoration(): continue
		if definition.role in [PCGBuildingComponentDefinition.Role.GATE,PCGBuildingComponentDefinition.Role.DOOR,PCGBuildingComponentDefinition.Role.DOUBLE_DOOR]:
			_button(facade,"放置 · "+definition.display_name.replace(" · 自定义附着",""),_begin_attachment_placement.bind(String(definition.id)))
		else:
			names.append(definition.display_name)
	_button(facade,"取消放置  Esc",_cancel_placement)
	_add_hint(facade,"自动生成 · 仅供查看\n"+"、".join(names))
	for error in catalog.errors:
		_add_hint(facade,error)
	var roof: VBoxContainer = menu.pages.roof
	for pair in [["选择屋顶形状","shape"],["划分屋面","split"],["调整屋顶高度","rise"],["设置阁楼与挑空","space"]]:
		_button(roof,pair[0],_open_roof.bind(pair[1]))
	_add_hint(roof,"单选建筑或楼翼。各入口共用同一份预览，确认后应用。")
	ground_road_tools = menu.pages.road
	road_start = _button(ground_road_tools,"绘制道路",_begin_road_drawing)
	road_finish = _button(ground_road_tools,"完成绘制并预览",_finish_road_drawing)
	road_cancel = _button(ground_road_tools,"取消编辑  Esc",_cancel_road)
	road_import = _button(ground_road_tools,"导入道路 · GeoJSON",_map_import.bind("road"))
	_add_heading(ground_road_tools,"已有道路")
	road_list.item_selected.connect(_on_road_selected)
	road_list.fit_to_longest_item = false
	ground_road_tools.add_child(road_list)
	road_delete = _button(ground_road_tools,"删除选中道路",_delete_road)
	_add_hint(ground_road_tools,"顶视或三维视图逐点绘制，双击或右键完成。选择已有道路可拖动节点。")
	var bridge: VBoxContainer = menu.pages.bridge
	_mode_button(bridge, "标注两端结合点", PCGBuildingPlanEditor.InteractionMode.CONNECTOR,
		"结合点模式：点击建筑立面边缘放置廊桥结合点；点击已有结合点选中后，可用下方“结合点楼层”修改其楼层。")
	connector_floor_spin = _spin_row(bridge, "结合点楼层", 0.0, 11.0, 1.0)
	connector_floor_spin.value = 1.0
	connector_floor_spin.value_changed.connect(_on_connector_floor_changed)
	_button(bridge, "连接两端，生成廊桥", _create_skybridge)
	_mode_button(bridge, "编辑桥形", PCGBuildingPlanEditor.InteractionMode.BRIDGE_NODE,
		"桥节点模式：顶视图拖动节点/手柄调水平弯曲；主视图拖贝塞尔手柄调垂直弯曲，拖中点截面框调宽高；\n拖动结合点沿建筑轮廓移动（端点联动锁定），删除模式下点结合点可删除并重新标注。")
	var node_ops := HBoxContainer.new()
	node_ops.add_theme_constant_override("separation", 6)
	bridge.add_child(node_ops)
	var add_node_button := _mode_button(node_ops, "增加节点", PCGBuildingPlanEditor.InteractionMode.BRIDGE_ADD,
		"增加节点：点击桥曲线在最近位置插入节点；再次点击其他模式退出。")
	add_node_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var remove_node_button := _mode_button(node_ops, "减少节点", PCGBuildingPlanEditor.InteractionMode.BRIDGE_REMOVE,
		"减少节点：点击内部节点删除该节点；点击起点/终点删除整条廊桥及入口（可撤销）。")
	remove_node_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var gizmo_toggle := CheckBox.new()
	gizmo_toggle.text = "显示主视图手柄"
	gizmo_toggle.tooltip_text = "显示或隐藏主视图中的横截面与贝塞尔手柄，默认勾选。"
	gizmo_toggle.button_pressed = true
	gizmo_toggle.focus_mode = Control.FOCUS_NONE
	gizmo_toggle.toggled.connect(_on_gizmo_toggle)
	bridge.add_child(gizmo_toggle)
	regenerate_bridge_button = _button(bridge, "重新生成选中廊桥", _regenerate_selected_bridge)
	regenerate_bridge_button.tooltip_text = "将桥端点重新对齐结合点，重建两端建筑门框，并按长度与曲率优化桥身分段；保留中间节点与手柄。"
	regenerate_bridge_button.disabled = true
	_button(bridge, "删除选中廊桥", _delete_selected_bridge)
	bridge_info_label = Label.new()
	bridge_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bridge_info_label.add_theme_color_override("font_color", Color("9fc4ce"))
	bridge_info_label.text = "尚无廊桥。"
	bridge.add_child(bridge_info_label)
	_add_hint(bridge, "注意：减少节点时点击端点会删除整条廊桥及两端入口，可撤销。")
	var maps: VBoxContainer = menu.pages.map
	_button(maps,"导入地图图片或 GeoJSON",_map_import.bind("local"))
	_button(maps,"按坐标在线查询",_map_import.bind("query"))
	_button(maps,"地图示例与草稿",_map_import)
	_button(maps,"保护手改属性",func(): preload("res://scripts/map_import/map_source.gd").locks_dialog(self))
	var land: VBoxContainer = menu.pages.land
	_button(land,"划定生长区",_map_import.bind("growth"))
	_button(land,"划定禁建区",_map_import.bind("reserved"))
	_button(land,"设置补全策略",_map_import.bind("policy"))
	_add_hint(land,"在现有方案上拖框划定范围。保存约束不会立即改变已有建筑。")

func _build_inspector(canvas: CanvasLayer, right_scroll: ScrollContainer) -> void:
	right_panel = PanelContainer.new()
	right_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	right_panel.offset_left = -320.0
	right_panel.offset_top = 112.0
	right_panel.offset_right = -18.0
	right_panel.offset_bottom = -18.0
	canvas.add_child(right_panel)
	var right_margin := MarginContainer.new()
	right_margin.add_theme_constant_override("margin_left", 12)
	right_margin.add_theme_constant_override("margin_right", 12)
	right_margin.add_theme_constant_override("margin_top", 10)
	right_panel.add_child(right_margin)
	right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_margin.add_child(right_scroll)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	right_scroll.add_child(right)
	var root := right
	right = menu.section(root,["building","roof","interior"])
	_add_heading(right, "建筑参数")
	selected_label = Label.new()
	selected_label.add_theme_color_override("font_color", Color("f4cf83"))
	right.add_child(selected_label)
	floors_spin = _spin_row(right, "楼层数", 1.0, 64.0, 1.0)
	floors_spin.value_changed.connect(_on_floors_changed)
	floor_height_spin = _spin_row(right, "层高（米）", 2.0, 24.0, 0.05)
	floor_height_spin.value_changed.connect(_on_floor_height_changed)
	seed_spin = _spin_row(right, "细节种子", 0.0, 9999.0, 1.0)
	seed_spin.value_changed.connect(_on_seed_changed)
	_add_hint(right, "种子修改后立即自动重建，无需应用按钮。\n每栋建筑使用独立随机流，不影响其他建筑。")
	right = menu.section(root,["facade"])
	mount_editor.setup(self,canvas,right)
	attachment_panel = VBoxContainer.new()
	attachment_panel.add_theme_constant_override("separation",8)
	right.add_child(attachment_panel)
	_add_heading(attachment_panel,"墙面附着")
	attachment_label = Label.new()
	attachment_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	attachment_panel.add_child(attachment_label)
	attachment_width_spin = _spin_row(attachment_panel,"宽度（米）",Attach.MIN_WIDTH,Attach.MAX_WIDTH,.05)
	attachment_height_spin = _spin_row(attachment_panel,"高度（米）",Attach.MIN_HEIGHT,Attach.MAX_HEIGHT,.05)
	attachment_height_spin.tooltip_text = "调整高度时保持门底标高不变。移动整扇门请调整中心高度。"
	attachment_u_spin = _spin_row(attachment_panel,"沿墙位置",0.,1.,.01)
	attachment_y_spin = _spin_row(attachment_panel,"中心高度（米）",0.,200.,.05)
	for pair in [[attachment_width_spin,"width"],[attachment_height_spin,"height"],[attachment_u_spin,"u"],[attachment_y_spin,"center_y"]]:
		pair[0].value_changed.connect(_on_attachment_value_changed.bind(pair[1]))
	_button(attachment_panel,"删除选中附着",_delete_selected_attachment)
	attachment_panel.hide()
	decoration_panel = menu.section(root,["building","interior","roof","facade"])
	decoration_panel.add_theme_constant_override("separation", 8)
	right = menu.section(root,["facade"])
	_add_heading(right, "墙板与融合")
	panel_preview_check = CheckBox.new()
	panel_preview_check.text = "墙板单元预览"
	panel_preview_check.tooltip_text = "开启后按槽位分板并以细缝显示单元边界；细缝仅用于预览，确认融合后恢复整栋墙面。切换与模数修改均可撤销。"
	panel_preview_check.focus_mode = Control.FOCUS_NONE
	panel_preview_check.toggled.connect(_on_panel_preview_toggled)
	right.add_child(panel_preview_check)
	panel_width_spin = _spin_row(right, "墙板模数（米）", 0.8, 4.0, 0.05)
	panel_width_spin.tooltip_text = "派生墙板布局的宽度基准，默认 1.75 m；工程默认值而非美术冻结模数，可在 0.8～4.0 m 内调整。"
	panel_width_spin.value_changed.connect(_on_wall_panel_width_changed)
	fuse_panels_button = _button(right, "确认并融合整栋墙板", _on_fuse_panels_confirmed)
	fuse_panels_button.tooltip_text = "确认当前墙板布局并恢复整栋融合墙板显示；仅切换墙面显示与派生布局，不合并建筑轮廓，也不改变平面、组件与廊桥。"
	_add_hint(right, "模数只调整派生墙板，不改变门窗与廊桥。\n预览与确认融合都可撤销，且只重建选中建筑。\n合并不同建筑请使用“建筑 → 合并建筑”。")
	right = menu.section(root,["bridge"])
	_add_heading(right, "桥节点编辑")
	tension_spin = _spin_row(right, "转弯强度", 0.0, 3.0, 0.05)
	tension_spin.value_changed.connect(_on_tension_changed)
	node_height_spin = _spin_row(right, "桥面高度（米）", 0.0, 40.0, 0.05)
	node_height_spin.value_changed.connect(_on_node_height_changed)
	tension_spin.editable = false
	node_height_spin.editable = false
	_add_hint(right, "先在顶视图进入“桥节点编辑”模式并点击节点或贝塞尔手柄。\n转弯强度 1 为自然穿过，0 为圆角驻停，>1 加强转弯；\n设置转弯强度会清除该节点手柄；自动错开的抬升量也保留在节点高度中，可手动覆盖。")
	_build_road_inspector(menu.section(root,["road"]))
	right = menu.section(root,["map","land"])
	_add_heading(right,"范围与更新")
	_add_hint(right,"地图导入支持追加、替换与增量更新。用地约束随方案保存，绿色为生长区，红色为禁建区。")
	right = root
	_add_heading(right, "生成统计")
	stats_label = Label.new()
	stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stats_label.add_theme_color_override("font_color", Color("a9c6ce"))
	right.add_child(stats_label)
	_button(right, "重置视角 (F)", _reset_camera)
	if initial_selection != "":
		_button(right, "关闭独立副本", func(): get_window().queue_free())
	_add_hint(right, "中键平移 · 右键环绕 · 滚轮缩放\n⌘/Ctrl+Z 撤销 · Shift+⌘/Ctrl+Z 重做")

func _build_road_inspector(box: VBoxContainer) -> void:
	_add_heading(box,"道路属性")
	for pair in [["地面道路","ground"],["服务道路","service"],["步行道路","pedestrian"],["高架道路","elevated"]]:
		road_kind_option.add_item(pair[0])
		road_kind_option.set_item_metadata(road_kind_option.item_count-1,pair[1])
	road_kind_option.item_selected.connect(_on_road_kind_changed)
	box.add_child(road_kind_option)
	road_width_spin = _spin_row(box,"道路宽度（米）",2.,32.,.5)
	road_width_spin.value = 6.
	road_width_spin.value_changed.connect(_on_road_width_changed)
	road_height_spin = _spin_row(box,"新节点标高（米）",-20.,200.,.1)
	box.add_child(road_node_tools)
	_add_heading(road_node_tools,"节点属性")
	road_node_height_spin = _spin_row(road_node_tools,"节点标高（米）",-20.,200.,.1)
	road_node_height_spin.value_changed.connect(_on_road_node_height_changed)
	_button(road_node_tools,"删除选中节点",_delete_road_node)
	_add_heading(box,"建筑影响")
	for pair in [["保护已有建筑","protect"],["相交建筑退让","retreat"],["重排可移动建筑","replan"]]:
		road_policy.add_item(pair[0])
		road_policy.set_item_metadata(road_policy.item_count-1,pair[1])
	road_policy.item_selected.connect(func(_index):
		if road_candidate: _preview_road())
	box.add_child(road_policy)
	road_status = Label.new()
	road_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	road_status.add_theme_color_override("font_color",Color("9fc4ce"))
	box.add_child(road_status)
	_button(box,"预览道路影响",_preview_road)
	road_apply = _button(box,"应用道路",_apply_road)
	_update_road_tools()

func _update_road_tools() -> void:
	var editing := road_candidate != null or road_drawing
	road_start.disabled = editing
	road_finish.visible = road_drawing
	road_import.disabled = editing
	road_cancel.visible = editing
	road_list.disabled = editing
	road_delete.visible = road_list.selected > 0 and not road_drawing
	road_delete.text = "删除整条道路"
	road_apply.disabled = not road_preview_result.get("ok",false)
	road_apply.text = "更新道路" if road_candidate!=null and plan.ground_roads.any(func(road): return road.id==road_candidate.id) else "创建道路"
	road_cancel.text = "结束编辑  Esc" if road_candidate!=null and plan.ground_roads.any(func(road): return road.id==road_candidate.id) else "取消编辑  Esc"
	road_node_tools.visible = road_candidate != null and _road_selected_node >= 0

func _pending_road() -> bool:
	if road_drawing or road_candidate != null:
		status_label.text = "请先应用道路，或按 Esc 取消本次编辑。"
		return true
	return false

func _history_step(redo: bool) -> void:
	if _pending_road(): return
	if redo:
		undo_redo.redo()
	else:
		undo_redo.undo()

func _cancel_road() -> void:
	_clear_road_preview()
	road_status.text = "已取消道路编辑。"
	status_label.text = road_status.text

func _cancel_placement() -> void:
	mount_editor.clear()
	attachment_place_component = ""
	status_label.text = "已退出立面放置。"

func _open_roof(field: String) -> void:
	var dialog := preload("res://scripts/building/roof_editor.gd").new()
	dialog.edit(self)
	if not dialog.visible or dialog.is_queued_for_deletion(): return
	match field:
		"shape": dialog.choices[dialog.kind].grab_focus()
		"split": dialog.split.grab_focus()
		"rise": dialog.fields.rise.get_line_edit().grab_focus()
		"space": dialog.space.grab_focus()

func _make_plan_editor() -> PCGBuildingPlanEditor:
	var editor := PlanEditor.new()
	editor.footprint_selected.connect(_select_footprint)
	editor.section_selected.connect(_on_section_selected)
	editor.outline_selected.connect(_focus_knot)
	editor.vertex_drag_started.connect(_on_vertex_drag_started)
	editor.slide_error.connect(func(message): status_label.text = message)
	editor.footprint_edited.connect(_on_plan_edited)
	editor.footprint_move_started.connect(_on_building_move_started)
	editor.footprint_moved.connect(_on_building_moved)
	editor.footprint_move_finished.connect(_on_building_move_finished)
	editor.vertex_drag_finished.connect(_on_vertex_drag_finished)
	editor.connector_placed.connect(_on_connector_placed)
	editor.connector_selected.connect(_on_connector_selected)
	editor.connector_drag_started.connect(_on_connector_drag_started)
	editor.connector_moved.connect(_on_connector_moved)
	editor.connector_move_finished.connect(_on_connector_move_finished)
	editor.connector_remove_requested.connect(_on_connector_remove_requested)
	editor.bridge_node_selected.connect(_on_bridge_node_selected)
	editor.bridge_node_moved.connect(_on_bridge_node_moved)
	editor.bridge_node_drag_finished.connect(_on_bridge_node_drag_finished)
	editor.bridge_node_insert_requested.connect(_on_bridge_node_insert)
	editor.bridge_node_remove_requested.connect(_on_bridge_node_remove)
	editor.bridge_handle_moved.connect(_on_bridge_handle_moved)
	editor.zoom_changed.connect(_on_detail_zoom_changed)
	return editor

func _install_view_controls(editor: PCGBuildingPlanEditor) -> void:
	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 3)
	controls.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	controls.offset_left = -112.0
	controls.offset_top = 8.0
	controls.offset_right = -8.0
	controls.offset_bottom = 40.0
	controls.z_index = 20
	editor.add_child(controls)
	_view_button(controls, "−", func(): editor.zoom_at(editor.size * 0.5, 1.0 / 1.2))
	_view_button(controls, "+", func(): editor.zoom_at(editor.size * 0.5, 1.2))
	controls.get_child(0).tooltip_text = "缩小视图"
	controls.get_child(1).tooltip_text = "放大视图"
	var fit := FitIconButton.new()
	fit.custom_minimum_size = Vector2(32.0, 30.0)
	fit.focus_mode = Control.FOCUS_NONE
	fit.tooltip_text = "适配全部建筑、结合点与廊桥"
	fit.pressed.connect(editor.fit_to_content)
	controls.add_child(fit)

func _view_button(parent: HBoxContainer, text: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(callback)
	parent.add_child(button)

func _open_detail_window() -> void:
	if _pending_road(): return
	if detail_window == null:
		detail_window = DetailWindow.new()
		detail_window.edit_shortcut.connect(_on_detail_edit_shortcut)
		detail_window.hide()
		detail_window.title = "建筑平面细节 · 共享编辑"
		detail_window.force_native = true
		detail_window.size = Vector2i(1000, 800)
		detail_window.position = get_window().position + Vector2i(80, 60)
		detail_window.close_requested.connect(detail_window.hide)
		add_child(detail_window)
		var margin := MarginContainer.new()
		margin.set_anchors_preset(Control.PRESET_FULL_RECT)
		margin.add_theme_constant_override("margin_left", 12)
		margin.add_theme_constant_override("margin_right", 12)
		margin.add_theme_constant_override("margin_top", 12)
		margin.add_theme_constant_override("margin_bottom", 12)
		detail_window.add_child(margin)
		var content := VBoxContainer.new()
		content.add_theme_constant_override("separation", 10)
		margin.add_child(content)
		var mode_tabs := HBoxContainer.new()
		mode_tabs.add_theme_constant_override("separation", 6)
		content.add_child(mode_tabs)
		var tab_group := ButtonGroup.new()
		detail_footprint_tab_button = _editor_tab(mode_tabs, "主体平面", tab_group)
		detail_footprint_tab_button.pressed.connect(func(): _set_editor_mode(
			PCGBuildingPlanEditor.InteractionMode.FOOTPRINT, "主体平面：拖动建筑或轮廓节点，编辑非标准楼栋。"))
		detail_skybridge_tab_button = _editor_tab(mode_tabs, "廊桥编辑", tab_group)
		detail_skybridge_tab_button.pressed.connect(func(): _set_editor_mode(
			PCGBuildingPlanEditor.InteractionMode.BRIDGE_NODE, "廊桥编辑：选择桥节点、结合点或贝塞尔手柄。"))
		detail_zoom_label = Label.new()
		detail_zoom_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail_zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		detail_zoom_label.add_theme_color_override("font_color", Color("9fc4ce"))
		mode_tabs.add_child(detail_zoom_label)
		var workspace := HBoxContainer.new()
		workspace.size_flags_vertical = Control.SIZE_EXPAND_FILL
		workspace.add_theme_constant_override("separation", 10)
		content.add_child(workspace)
		detail_plan_editor = _make_plan_editor()
		detail_plan_editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		workspace.add_child(detail_plan_editor)
		_install_view_controls(detail_plan_editor)
		detail_plan_editor.add_outline_tools(content)
		var sidebar := PanelContainer.new()
		sidebar.custom_minimum_size.x = 270.0
		workspace.add_child(sidebar)
		var inspector_scroll := ScrollContainer.new()
		inspector_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sidebar.add_child(inspector_scroll)
		var inspector := VBoxContainer.new()
		inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inspector.add_theme_constant_override("separation", 10)
		inspector_scroll.add_child(inspector)
		_add_heading(inspector, "选中楼栋参数")
		detail_selected_label = Label.new()
		detail_selected_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail_selected_label.add_theme_color_override("font_color", Color("f4cf83"))
		inspector.add_child(detail_selected_label)
		detail_floors_spin = _spin_row(inspector, "楼层数", 1.0, 64.0, 1.0)
		detail_floors_spin.value_changed.connect(_on_floors_changed)
		detail_floor_height_spin = _spin_row(inspector, "层高（米）", 2.0, 24.0, 0.05)
		detail_floor_height_spin.value_changed.connect(_on_floor_height_changed)
		detail_seed_spin = _spin_row(inspector, "细节种子", 0.0, 9999.0, 1.0)
		detail_seed_spin.value_changed.connect(_on_seed_changed)
		_add_hint(inspector, "与主窗口右侧参数及撤销历史共享。\n复合建筑保留各分区层高和种子，只统一调整总楼层数。")
		detail_decoration_panel = VBoxContainer.new()
		detail_decoration_panel.add_theme_constant_override("separation", 8)
		inspector.add_child(detail_decoration_panel)
		_add_heading(inspector, "融合规则（下次融合）")
		detail_fusion_mode_option = _make_fusion_mode_option()
		inspector.add_child(detail_fusion_mode_option)
		_add_heading(inspector, "廊桥顶点编辑")
		_detail_mode_button(inspector, "标注两端结合点", PCGBuildingPlanEditor.InteractionMode.CONNECTOR)
		_detail_mode_button(inspector, "编辑桥形", PCGBuildingPlanEditor.InteractionMode.BRIDGE_NODE)
		var node_ops := HBoxContainer.new()
		node_ops.add_theme_constant_override("separation", 6)
		inspector.add_child(node_ops)
		_detail_mode_button(node_ops, "增加节点", PCGBuildingPlanEditor.InteractionMode.BRIDGE_ADD)
		_detail_mode_button(node_ops, "减少节点", PCGBuildingPlanEditor.InteractionMode.BRIDGE_REMOVE)
		detail_connector_floor_spin = _spin_row(inspector, "结合点楼层", 0.0, 11.0, 1.0)
		detail_connector_floor_spin.value_changed.connect(_on_connector_floor_changed)
		detail_tension_spin = _spin_row(inspector, "转弯强度", 0.0, 3.0, 0.05)
		detail_tension_spin.value_changed.connect(_on_tension_changed)
		detail_node_height_spin = _spin_row(inspector, "桥面高度（米）", 0.0, 40.0, 0.05)
		detail_node_height_spin.value_changed.connect(_on_node_height_changed)
		detail_regenerate_bridge_button = _button(inspector, "重新生成选中廊桥", _regenerate_selected_bridge)
		detail_delete_bridge_button = _button(inspector, "删除选中廊桥", _delete_selected_bridge)
		var hint := Label.new()
		hint.text = "滚轮以光标为中心缩放；拖动空白、右键或中键平移。与原顶视图共享编辑数据。"
		content.add_child(hint)
		var actions := GridContainer.new()
		actions.columns = 3
		actions.add_theme_constant_override("h_separation", 8)
		actions.add_theme_constant_override("v_separation", 8)
		content.add_child(actions)
		_button(actions, "新增面岛", _add_footprint).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_button(actions, "循环切分", _split_selected).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail_fusion_button = _button(actions, "融合选中建筑", _fuse_selected)
		detail_fusion_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail_separate_button = _button(actions, "分离融合建筑", _separate_selected)
		detail_separate_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_button(actions, "删除选中面岛", _delete_selected).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_button(actions, "轮廓节点编辑", func(): _set_editor_mode(
			PCGBuildingPlanEditor.InteractionMode.FOOTPRINT,
			"轮廓节点编辑：独立面岛或复合建筑来源分区均可拖动顶点。")).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_plan_editor.set_plan(plan)
	detail_plan_editor.set_selection(selected_ids, selected_id)
	detail_plan_editor.focus_knot(plan_editor.outline_focus)
	detail_plan_editor.set_interaction_mode(plan_editor.interaction_mode)
	detail_plan_editor.selected_bridge_id = plan_editor.selected_bridge_id
	detail_plan_editor.selected_node_index = plan_editor.selected_node_index
	if not detail_window.visible:
		detail_plan_editor.fit_to_content()
	_set_editor_mode(plan_editor.interaction_mode, status_label.text, "bridge" if menu.current=="bridge" else "building")
	_update_node_editor()
	_update_inspector()
	_update_fusion_button()
	if detail_window.mode == Window.MODE_MINIMIZED:
		detail_window.mode = Window.MODE_WINDOWED
	detail_window.show()
	if DisplayServer.get_name() != "headless":
		detail_window.move_to_foreground()
		detail_window.grab_focus()
	status_label.text = "已打开独立细节窗口；两个视图共享平面、操作按钮与编辑历史。"

func _on_detail_edit_shortcut(event: InputEvent) -> void:
	_input(event)

func _make_fusion_mode_option() -> OptionButton:
	var option := OptionButton.new()
	option.add_item("合并时保留高差", 0)
	option.add_item("统一为最高楼层", 1)
	option.selected = fusion_height_mode
	option.focus_mode = Control.FOCUS_NONE
	option.tooltip_text = "仅影响下次融合；保留顶部差，或将所有来源分区统一为最高楼层。"
	option.item_selected.connect(_on_fusion_mode_selected)
	return option

func _on_fusion_mode_selected(index: int) -> void:
	fusion_height_mode = clampi(index, 0, 1)
	if fusion_mode_option != null:
		fusion_mode_option.selected = fusion_height_mode
	if detail_fusion_mode_option != null:
		detail_fusion_mode_option.selected = fusion_height_mode
	status_label.text = "下次融合将统一所有来源分区为最高楼层。" if fusion_height_mode == 1 else "下次融合将保留各来源分区的顶部差。"

func _detail_mode_button(parent: Container, text: String, mode: int) -> Button:
	var button := _button(parent, text, func(): _set_editor_mode(mode, "%s：与主窗口和独立顶视图共享编辑状态。" % text))
	button.toggle_mode = true
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_mode_buttons[mode] = button
	return button

func _on_detail_zoom_changed(value: float) -> void:
	if detail_zoom_label != null:
		detail_zoom_label.text = "缩放 %d%% · 1%%～800%%" % roundi(value * 100.0)

func _spin_row(parent: VBoxContainer, text: String, minimum: float, maximum: float, step: float) -> SpinBox:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var spin := SpinBox.new()
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = step
	row.add_child(spin)
	return spin

func _button(parent: Container, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _choose_tool(key: String) -> void:
	if key == menu.current:
		menu.select(key)
		if key == "interior" and not floor_tools.visible:
			floor_tools.enter()
		return
	if key == "bridge":
		_set_editor_mode(PlanEditor.InteractionMode.BRIDGE_NODE,"标注两个结合点生成廊桥，或选中已有桥节点调整桥形。")
	else:
		_set_editor_mode(PlanEditor.InteractionMode.FOOTPRINT,"",key)
	if key == "interior" and menu.current == key:
		floor_tools.enter()

func _add_heading(parent: VBoxContainer, text: String) -> void:
	var separator := HSeparator.new()
	parent.add_child(separator)
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 19)
	parent.add_child(label)

func _add_hint(parent: VBoxContainer, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color("91acb5"))
	parent.add_child(label)

# Facade meshes are anchored 25 mm outside an edge, with scale <= 1.
# A conservative band from their actual bounds avoids testing every distant
# footprint at every window while retaining exact polygon tests nearby.
func _neighbors(layout:PCGBuildingPlan) -> Dictionary:
	var radius := 0.
	for definition in catalog.definitions:
		var box := definition.get_mesh().get_aabb()
		var extent := box.position.abs().max(box.end.abs())
		radius = maxf(radius,Vector2(extent.x,extent.z).length()+.026)
	var bounds := {}
	var result := {}
	for f in layout.footprints:
		bounds[f.id] = _polygon_bounds(f.normalized_polygon())
		result[f.id] = []
	var sorted := layout.footprints.duplicate()
	sorted.sort_custom(func(a,b):return bounds[a.id].position.x<bounds[b.id].position.x)
	for i in sorted.size():
		var f = sorted[i]
		var band:Rect2 = bounds[f.id].grow(radius)
		for j in range(i+1,sorted.size()):
			var other = sorted[j]
			if bounds[other.id].position.x>band.end.x: break
			if band.intersects(bounds[other.id],true):
				result[f.id].append(other)
				result[other.id].append(f)
	return result

func _nearby_key(list:Array) -> String:
	var shapes := []
	for f in list:
		shapes.append([String(f.id),Array(f.normalized_polygon()),f.height()])
	return str(shapes).sha256_text()

# Trim draw calls in large overview views only. Mesh data, bindings,
# collision and the inspector stay available at all distances.
func _overview_detail(building:Node3D) -> void:
	var distance := 180. if plan.footprints.size()>=100 else 0.
	if building.get_meta("detail_distance",0.)==distance: return
	building.set_meta("detail_distance",distance)
	for group_name in ["StandardComponents","InteriorStructure"]:
		for group in building.find_children(group_name,"Node3D",true,false):
			for mesh in group.find_children("*","MeshInstance3D",true,false):
				mesh.visibility_range_end = distance

func _sync_plan() -> bool:
	var errors := plan.validation_errors()
	errors.append_array(catalog.errors)
	if not errors.is_empty():
		status_label.text = "生成已停止：%s" % "; ".join(errors)
		return false
	var valid: Dictionary = {}
	var nearby := _neighbors(plan)
	for footprint in plan.footprints:
		valid[footprint.id] = true
		var cached:Node3D = building_nodes.get(footprint.id)
		if not _can_reuse(cached,footprint,plan,nearby[footprint.id]):
			if not _rebuild_building(footprint.id,nearby,false):
				return false
		else:
			cached.set_meta("nearby",_nearby_key(nearby[footprint.id]))
	for id in building_nodes.keys():
		_overview_detail(building_nodes[id])
		if not valid.has(id):
			if id==_interior_preview_id: _exit_interior_preview()
			var node: Node3D = building_nodes[id]
			building_root.remove_child(node)
			node.queue_free()
			building_nodes.erase(id)
	_sync_skybridges()
	_sync_site()
	_sync_roads()
	plan_editor.set_plan(plan)
	if detail_plan_editor != null:
		detail_plan_editor.set_plan(plan)
	_update_stats()
	_update_fusion_button()
	floor_tools.refresh()
	_sync_attachment_views()
	return true

func _rebuild_building(id: StringName, nearby := {},refresh_stats := true) -> bool:
	var reviewing := id == _interior_preview_id
	var footprint := plan.get_footprint(id)
	if footprint == null:
		return false
	if nearby.is_empty():
		nearby = _neighbors(plan)
	var building:Node3D = _verified_roots.get(id)
	if building!=null and _can_reuse(building,footprint,plan,nearby[id]):
		_verified_roots.erase(id)
	else:
		var result := generator.build_building(footprint, plan.seed_for(footprint), catalog,
			nearby[id], plan.facade_exclusions_for(id), plan, plan.connectors_for_building(id))
		if not result["errors"].is_empty():
			status_label.text = "保留上一份有效网格：" + " / ".join(result.errors)
			return false
		building = result.root
	if building_nodes.has(id):
		var old: Node3D = building_nodes[id]
		if reviewing: _set_exterior_transparency(old,0.)
		building_root.remove_child(old)
		old.queue_free()
	building_root.add_child(building)
	building_nodes[id] = building
	if not attachment_button.button_pressed:
		_set_attachment_visibility(building,false)
	_overview_detail(building)
	building.set_meta("seed_source",plan.seed_for(footprint))
	building.set_meta("nearby",_nearby_key(nearby[id]))
	building.set_meta("wall_color",footprint.wall_color)
	if not plan.bindings.is_empty():
		assets.display(plan,building,catalog)
	if not _interior_preview_id.is_empty():
		building.visible = reviewing
		if reviewing: _set_exterior_transparency(building,.84)
	if id == selected_id and decoration_panel != null:
		# A door resize can enter or leave hangar mode without changing selection.
		if Generator.industrial_hangar(footprint) != decoration_panel.has_node("HangarStatus"):
			_update_decoration_controls(footprint)
		else:
			_update_hangar_status()
	if refresh_stats: _update_stats()
	return true

func _sync_skybridges(force: bool = false) -> bool:
	# 交叉错开属于求解阶段：先按当前路径重算 auto_lift，再取摘要，保证 digest 与求解结果一致。
	skybridge_generator.resolve_crossings(plan, catalog)
	var digest := PCGCanonicalSerializer.hash_document(
		skybridge_generator.network_semantic_data(plan))
	if not force and digest == _skybridge_digest and skybridge_root != null:
		return true
	var result := skybridge_generator.build_network(plan, catalog)
	if not result["errors"].is_empty():
		status_label.text = "廊桥保留上一份有效网格：%s" % "; ".join(result["errors"])
		return false
	_skybridge_digest = digest
	if skybridge_root != null:
		remove_child(skybridge_root)
		skybridge_root.queue_free()
	skybridge_root = result["root"]
	add_child(skybridge_root)
	if not _interior_preview_id.is_empty(): skybridge_root.hide()
	if gizmos != null:
		gizmos.rebuild(plan)
	_update_bridge_info(result)
	_update_stats()
	return true

func _update_bridge_info(result: Dictionary) -> void:
	if bridge_info_label == null:
		return
	if plan.skybridges.is_empty():
		bridge_info_label.text = "尚无廊桥。"
		return
	var lines: PackedStringArray = []
	var merged: Array = result.get("merged", [])
	var lifted: Array = result.get("lifted", [])
	var junctions: Array = result.get("junctions", [])
	for bridge in plan.skybridges:
		if bridge == null:
			continue
		var tags: PackedStringArray = []
		if merged.has(String(bridge.id)):
			tags.append("已合并 cross 结构")
		if lifted.has(String(bridge.id)):
			tags.append("已自动错开 %+0.2fm" % bridge.auto_lift)
		lines.append("%s：%s → %s%s" % [
			bridge.id, bridge.connector_a, bridge.connector_b,
			("（%s）" % "、".join(tags)) if not tags.is_empty() else ""])
	if junctions.size() > 0:
		lines.append("交叉合并结构：%d 处" % junctions.size())
	bridge_info_label.text = "\n".join(lines)

func _set_editor_mode(mode: int, hint: String, page := "building") -> void:
	if mode != PlanEditor.InteractionMode.FOOTPRINT:
		page = "bridge"
	if page != "road" and _pending_road():
		menu.select("road")
		return
	if page != "facade":
		mount_editor.clear()
		attachment_place_component = ""
		if not selected_attachment_id.is_empty():
			selected_attachment_id = ""
			selected_attachment_building_id = &""
			_sync_attachment_views()
	if page != "interior" and not _interior_preview_id.is_empty():
		_exit_interior_preview()
	floor_tools.leave()
	menu.select(page)
	plan_hint.text = {
		"building":"拖边移墙 · 双击加点 · 选点开手柄 · 滚轮缩放",
		"interior":"单选建筑或楼翼 · 当前层修改仅影响该层",
		"facade":"三维视图点墙放置 · Esc 取消",
		"roof":"选择建筑或楼翼后编辑屋顶",
		"road":"青色手柄移节点 · 黄色手柄调标高",
		"bridge":"顶视图调曲线 · 三维视图调高度",
		"map":"导入前可预览建筑与道路",
		"land":"生长区允许补建 · 禁建区限制新增与移动",
	}[page]
	for known in _mode_buttons:
		var highlighted: bool = known == mode
		# 增/减节点属于桥节点编辑的子工具：父模式按钮同时保持高亮。
		if known == PCGBuildingPlanEditor.InteractionMode.BRIDGE_NODE and mode in [
				PCGBuildingPlanEditor.InteractionMode.BRIDGE_ADD,
				PCGBuildingPlanEditor.InteractionMode.BRIDGE_REMOVE]:
			highlighted = true
		_mode_buttons[known].set_pressed_no_signal(highlighted)
	if detail_footprint_tab_button != null:
		detail_footprint_tab_button.set_pressed_no_signal(mode == PCGBuildingPlanEditor.InteractionMode.FOOTPRINT)
		detail_skybridge_tab_button.set_pressed_no_signal(mode != PCGBuildingPlanEditor.InteractionMode.FOOTPRINT)
		detail_footprint_tab_button.modulate = Color.WHITE if mode == PCGBuildingPlanEditor.InteractionMode.FOOTPRINT else Color(0.55, 0.55, 0.55)
		detail_skybridge_tab_button.modulate = Color.WHITE if mode != PCGBuildingPlanEditor.InteractionMode.FOOTPRINT else Color(0.55, 0.55, 0.55)
	for known in _detail_mode_buttons:
		var highlighted: bool = known == mode or (known == PCGBuildingPlanEditor.InteractionMode.BRIDGE_NODE and mode in [
			PCGBuildingPlanEditor.InteractionMode.BRIDGE_ADD, PCGBuildingPlanEditor.InteractionMode.BRIDGE_REMOVE])
		_detail_mode_buttons[known].set_pressed_no_signal(highlighted)
		_detail_mode_buttons[known].modulate = Color.WHITE if highlighted else Color(0.55, 0.55, 0.55)
	plan_editor.set_interaction_mode(mode)
	if detail_plan_editor != null:
		detail_plan_editor.set_interaction_mode(mode)
	if mode != PCGBuildingPlanEditor.InteractionMode.BRIDGE_NODE \
			and mode != PCGBuildingPlanEditor.InteractionMode.BRIDGE_ADD \
			and mode != PCGBuildingPlanEditor.InteractionMode.BRIDGE_REMOVE:
		selected_bridge_id = &""
		selected_node_index = -1
		_update_node_editor()
	status_label.text = hint

func _editor_tab(parent: HBoxContainer, text: String, group: ButtonGroup) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.button_group = group
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(button)
	return button

func _mode_button(parent: Container, text: String, mode: int, hint: String) -> Button:
	var button := _button(parent, text, func(): _set_editor_mode(mode, hint))
	button.toggle_mode = true
	_mode_buttons[mode] = button
	return button

func _on_connector_selected(connector_id: StringName) -> void:
	selected_connector_id = connector_id
	var connector := plan.get_connector(connector_id)
	if connector == null:
		return
	connector_floor_spin.set_value_no_signal(connector.floor)
	if detail_connector_floor_spin != null:
		detail_connector_floor_spin.set_value_no_signal(connector.floor)
	status_label.text = "已选中结合点 %s（%s · F%d）；修改“结合点楼层”即可调整其高度。" % [
		connector.id, connector.building_id, connector.floor]

func _on_connector_floor_changed(value: float) -> void:
	var connector := plan.get_connector(selected_connector_id)
	if connector == null:
		return
	var floor := _apply_connector_floor(connector, int(value))
	if floor >= 0:
		connector_floor_spin.set_value_no_signal(floor)
		if detail_connector_floor_spin != null:
			detail_connector_floor_spin.set_value_no_signal(floor)

# 写回结合点楼层并联动已连接廊桥端点；返回实际生效楼层（失败返回 -1）。
func _apply_connector_floor(connector: PCGSkybridgeConnector, floor_value: int) -> int:
	var footprint := plan.get_footprint(connector.building_id)
	if footprint == null:
		return -1
	var before := _plan_snapshot()
	connector.floor = clampi(floor_value, 0, footprint.floors - 1)
	_follow_connector_anchor(connector)
	_sync_plan()
	_register_plan_action("修改结合点楼层", before, _plan_snapshot(), &"connector_floor:%s" % connector.id)
	status_label.text = "结合点 %s 楼层已改为 F%d；门洞与已连接廊桥已联动。" % [connector.id, connector.floor]
	return connector.floor

# 结合点与桥端点锁定：只移动端点，不重置中间节点与用户已编辑的手柄/曲线形状。
func _follow_connector_anchor(connector: PCGSkybridgeConnector) -> void:
	var footprint := plan.get_footprint(connector.building_id)
	var anchor := connector.anchor(footprint)
	var end_position: Vector3 = anchor["position"] - anchor["outward"] * SkybridgeGen.RECESS_DEPTH
	for bridge in plan.skybridges:
		if bridge == null:
			continue
		var index := -1
		if bridge.connector_a == connector.id:
			index = 0
		elif bridge.connector_b == connector.id:
			index = bridge.nodes.size() - 1
		if index >= 0:
			bridge.set_node_position(index, end_position)

# 把世界坐标投影到宿主建筑轮廓上，约束结合点位置（可跨边），并联动桥端点。
func _apply_connector_position(connector: PCGSkybridgeConnector, world_point: Vector3) -> void:
	var footprint := plan.get_footprint(connector.building_id)
	if footprint == null:
		return
	var polygon := footprint.normalized_polygon()
	if polygon.size() < 3:
		return
	var point := Vector2(world_point.x, world_point.z)
	var best := {}
	var best_distance := INF
	for edge_index in polygon.size():
		var a := polygon[edge_index]
		var b := polygon[(edge_index + 1) % polygon.size()]
		var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
		var distance := closest.distance_to(point)
		if distance < best_distance:
			best_distance = distance
			var length := maxf(a.distance_to(b), 0.001)
			best = {
				"edge_index": edge_index,
				"edge_t": clampf(a.distance_to(closest) / length, 0.02, 0.98),
			}
	if not best.is_empty():
		connector.edge_index = best["edge_index"]
		connector.edge_t = best["edge_t"]
		_follow_connector_anchor(connector)

func _on_connector_drag_started(connector_id: StringName) -> void:
	_connector_drag_before = _plan_snapshot()
	_on_connector_selected(connector_id)

func _on_connector_moved(connector_id: StringName, position: Vector3) -> void:
	var connector := plan.get_connector(connector_id)
	if connector == null:
		return
	_apply_connector_position(connector, position)
	_sync_skybridges()
	plan_editor.set_plan(plan)
	if detail_plan_editor != null:
		detail_plan_editor.set_plan(plan)

func _on_connector_move_finished(connector_id: StringName) -> void:
	if _connector_drag_before.is_empty():
		return
	_register_plan_action("移动廊桥结合点", _connector_drag_before, _plan_snapshot(),
		&"connector_move:%s" % connector_id)
	_connector_drag_before = {}
	status_label.text = "结合点已沿建筑轮廓移动；门洞与桥端点同步更新。"

# 删除结合点：若已被廊桥使用则同时删除该桥，另一端结合点保留，可重新标注连接。
func _on_connector_remove_requested(connector_id: StringName) -> void:
	var connector := plan.get_connector(connector_id)
	if connector == null:
		return
	var before := _plan_snapshot()
	var dead_bridges: Array = []
	for bridge in plan.skybridges:
		if bridge != null and (bridge.connector_a == connector_id or bridge.connector_b == connector_id):
			dead_bridges.append(bridge)
	for bridge in dead_bridges:
		plan.skybridges.erase(bridge)
	plan.connectors.erase(connector)
	if selected_connector_id == connector_id:
		selected_connector_id = &""
	plan_editor.selected_connector_id = &""
	_sync_plan()
	_register_plan_action("删除廊桥结合点", before, _plan_snapshot())
	status_label.text = "已删除结合点 %s%s；可在“标注结合点”模式下重新标注。" % [
		connector_id, "及关联廊桥" if not dead_bridges.is_empty() else ""]

func _on_connector_placed(building_id: StringName, edge_index: int, edge_t: float) -> void:
	var footprint := plan.get_footprint(building_id)
	if footprint == null:
		return
	var before := _plan_snapshot()
	var connector := Connector.new()
	connector.building_id = building_id
	connector.edge_index = edge_index
	connector.edge_t = edge_t
	connector.floor = clampi(int(connector_floor_spin.value), 0, footprint.floors - 1)
	var index := plan.connectors.size() + 1
	connector.id = &"conn_%d" % index
	while plan.get_connector(connector.id) != null:
		index += 1
		connector.id = &"conn_%d" % index
	plan.connectors.append(connector)
	selected_connector_id = &""
	_sync_plan()
	_register_plan_action("标注廊桥结合点", before, _plan_snapshot())
	status_label.text = "已在 %s 边缘标注结合点 %s（F%d）；再标注一个结合点即可生成廊桥。" % [
		building_id, connector.id, connector.floor]

func _create_skybridge() -> void:
	var used: Dictionary = {}
	for bridge in plan.skybridges:
		if bridge != null:
			used[bridge.connector_a] = true
			used[bridge.connector_b] = true
	var free: Array[PCGSkybridgeConnector] = []
	for connector in plan.connectors:
		if connector != null and not used.has(connector.id):
			free.append(connector)
	if free.size() < 2:
		status_label.text = "需要两个尚未连接的结合点；请先在“标注结合点”模式下放置。"
		return
	var before := _plan_snapshot()
	var index := plan.skybridges.size() + 1
	var bridge_id := &"bridge_%d" % index
	while plan.get_skybridge(bridge_id) != null:
		index += 1
		bridge_id = &"bridge_%d" % index
	var made := skybridge_generator.make_bridge(plan, free[0], free[1], bridge_id, catalog)
	if not made["errors"].is_empty():
		status_label.text = "生成失败：%s" % "; ".join(made["errors"])
		return
	plan.skybridges.append(made["bridge"])
	_sync_plan()
	_register_plan_action("生成廊桥", before, _plan_snapshot())
	plan_editor.selected_bridge_id = bridge_id
	plan_editor.queue_redraw()
	if detail_plan_editor != null:
		detail_plan_editor.selected_bridge_id = bridge_id
		detail_plan_editor.queue_redraw()
	status_label.text = "已生成廊桥 %s：%s ↔ %s；立面窗口已自动避让，可进入桥节点编辑模式调整弧度。" % [
		bridge_id, free[0].id, free[1].id]

func _regenerate_selected_bridge() -> void:
	var bridge_id := selected_bridge_id if selected_bridge_id != &"" else plan_editor.selected_bridge_id
	var bridge := plan.get_skybridge(bridge_id)
	if bridge == null:
		status_label.text = "请先在顶视图点击要重新生成的廊桥。"
		return
	var before := _plan_snapshot()
	var affected_buildings: Dictionary = {}
	for index in [0, bridge.nodes.size() - 1]:
		var connector_id := bridge.connector_a if index == 0 else bridge.connector_b
		var connector := plan.get_connector(connector_id)
		var footprint := plan.get_footprint(connector.building_id) if connector != null else null
		if connector == null or footprint == null:
			status_label.text = "重新生成失败：廊桥 %s 的结合点或建筑不存在。" % bridge_id
			return
		var anchor := connector.anchor(footprint)
		bridge.set_node_position(index, anchor["position"] - anchor["outward"] * SkybridgeGen.RECESS_DEPTH)
		affected_buildings[footprint.id] = true
	for building_id in affected_buildings:
		_rebuild_building(building_id)
	_sync_skybridges(true)
	plan_editor.set_plan(plan)
	if detail_plan_editor != null:
		detail_plan_editor.set_plan(plan)
	_register_plan_action("重新生成廊桥", before, _plan_snapshot())
	status_label.text = "已重新生成廊桥 %s：端点与两端门框已对齐，桥身已按长度与曲率重新分配分段。" % bridge_id

func _delete_selected_bridge() -> void:
	var bridge_id := plan_editor.selected_bridge_id
	var bridge := plan.get_skybridge(bridge_id)
	if bridge == null:
		status_label.text = "请先在顶视图点击要选中的廊桥（桥节点编辑模式）。"
		return
	var before := _plan_snapshot()
	plan.skybridges.erase(bridge)
	# 级联删除两端结合点：门洞与门套由结合点驱动，删除后主体自动重建恢复墙面。
	for connector_id in [bridge.connector_a, bridge.connector_b]:
		var still_used := false
		for other in plan.skybridges:
			if other != null and (other.connector_a == connector_id or other.connector_b == connector_id):
				still_used = true
				break
		if not still_used:
			var connector := plan.get_connector(connector_id)
			if connector != null:
				if connector.id == selected_connector_id:
					selected_connector_id = &""
				plan.connectors.erase(connector)
	plan_editor.selected_bridge_id = &""
	plan_editor.selected_node_index = -1
	if detail_plan_editor != null:
		detail_plan_editor.selected_bridge_id = &""
		detail_plan_editor.selected_node_index = -1
		detail_plan_editor.queue_redraw()
	selected_bridge_id = &""
	selected_node_index = -1
	_update_node_editor()
	_sync_plan()
	_register_plan_action("删除廊桥", before, _plan_snapshot())
	status_label.text = "已删除廊桥 %s 及其两端入口（结合点），主体墙面随之恢复，可通过撤销找回。" % bridge_id

func _on_bridge_node_selected(bridge_id: StringName, node_index: int) -> void:
	selected_bridge_id = bridge_id
	selected_node_index = node_index
	plan_editor.selected_bridge_id = bridge_id
	plan_editor.selected_node_index = node_index
	plan_editor.queue_redraw()
	if detail_plan_editor != null:
		detail_plan_editor.selected_bridge_id = bridge_id
		detail_plan_editor.selected_node_index = node_index
		detail_plan_editor.queue_redraw()
	_bridge_drag_before = _bridge_snapshot(plan.get_skybridge(bridge_id))
	_update_node_editor()

func _on_bridge_node_moved(bridge_id: StringName, node_index: int, position: Vector3) -> void:
	var bridge := plan.get_skybridge(bridge_id)
	if bridge == null:
		return
	if node_index == 0 or node_index == bridge.nodes.size() - 1:
		# 端点与结合点锁定：端点拖动投影到宿主建筑轮廓，结合点与端点一起移动。
		var connector := plan.get_connector(
			bridge.connector_a if node_index == 0 else bridge.connector_b)
		if connector != null:
			_apply_connector_position(connector, position)
			_sync_skybridges()
			plan_editor.set_plan(plan)
			if detail_plan_editor != null:
				detail_plan_editor.set_plan(plan)
			return
	bridge.set_node_position(node_index, position)
	_sync_skybridges()
	plan_editor.set_plan(plan)
	if detail_plan_editor != null:
		detail_plan_editor.set_plan(plan)

func _on_bridge_node_drag_finished(bridge_id: StringName) -> void:
	var bridge := plan.get_skybridge(bridge_id)
	if bridge == null:
		_bridge_drag_before = {}
		return
	var after := _bridge_snapshot(bridge)
	_register_bridge_action("拖动廊桥节点", bridge_id, _bridge_drag_before, after, &"drag_bridge_node:%s" % bridge_id)
	_bridge_drag_before = {}
	status_label.text = "廊桥节点已更新；路径、交叉合并与错开已重新求解。"

func _on_bridge_node_insert(bridge_id: StringName, position: Vector3) -> void:
	var bridge := plan.get_skybridge(bridge_id)
	if bridge == null:
		return
	var before := _bridge_snapshot(bridge)
	var index := bridge.insert_node_near(position)
	if index < 0:
		return
	_after_bridge_edit("增加桥节点", bridge, before)
	selected_bridge_id = bridge_id
	selected_node_index = index
	plan_editor.selected_bridge_id = bridge_id
	plan_editor.selected_node_index = index
	_update_node_editor()
	plan_editor.queue_redraw()
	status_label.text = "已在桥曲线插入节点 %d；拖动它或贝塞尔手柄可继续调整形状。" % index

func _on_bridge_node_remove(bridge_id: StringName, index: int) -> void:
	var bridge := plan.get_skybridge(bridge_id)
	if bridge == null:
		return
	if index <= 0 or index >= bridge.nodes.size() - 1:
		# 端点连接结合点：删除端点即删除整条廊桥及其两端入口，不留下悬空连接。
		plan_editor.selected_bridge_id = bridge_id
		_delete_selected_bridge()
		status_label.text = "已删除端点所在廊桥 %s 及其两端入口，可通过撤销恢复。" % bridge_id
		return
	if bridge.nodes.size() <= 2:
		status_label.text = "廊桥至少需要保留两个节点。"
		return
	var before := _bridge_snapshot(bridge)
	if not bridge.remove_node(index):
		return
	_after_bridge_edit("删除桥节点", bridge, before)
	selected_node_index = clampi(index - 1, 0, bridge.nodes.size() - 1)
	plan_editor.selected_node_index = selected_node_index
	_update_node_editor()
	plan_editor.queue_redraw()
	status_label.text = "已删除桥节点 %d；交叉合并与错开已重新求解。" % index

func _on_bridge_handle_moved(bridge_id: StringName, node_index: int, kind: StringName,
			offset: Vector3) -> void:
	var bridge := plan.get_skybridge(bridge_id)
	if bridge == null:
		return
	bridge.set_node_handle(node_index, kind, offset)
	_sync_skybridges()
	plan_editor.set_plan(plan)
	if detail_plan_editor != null:
		detail_plan_editor.set_plan(plan)

func _on_bridge_section_started(bridge_id: StringName) -> void:
	var bridge := plan.get_skybridge(bridge_id)
	_main_drag_before = _bridge_snapshot(bridge) if bridge != null else {}

func _on_bridge_section_finished(bridge_id: StringName) -> void:
	var bridge := plan.get_skybridge(bridge_id)
	if bridge == null or _main_drag_before.is_empty():
		_main_drag_before = {}
		return
	var after := _bridge_snapshot(bridge)
	_register_bridge_action("调整廊桥截面", bridge_id, _main_drag_before, after,
		&"drag_bridge_section:%s" % bridge_id)
	_main_drag_before = {}
	status_label.text = "廊桥 %s 截面已调整为 %.1f m 宽 × %.1f m 高（以底板为基准）。" % [
		bridge_id, bridge.width, bridge.height]

func _on_bridge_section_changed(bridge_id: StringName, kind: StringName, value: float) -> void:
	var bridge := plan.get_skybridge(bridge_id)
	if bridge == null:
		return
	if kind == &"width":
		bridge.width = value
	else:
		bridge.height = value
	_sync_skybridges()
	plan_editor.set_plan(plan)
	if detail_plan_editor != null:
		detail_plan_editor.set_plan(plan)

func _on_tension_changed(value: float) -> void:
	var bridge := plan.get_skybridge(selected_bridge_id)
	if bridge == null or selected_node_index < 0:
		return
	var before := _bridge_snapshot(bridge)
	bridge.set_node_tension(selected_node_index, value)
	_after_bridge_edit("调整转弯强度", bridge, before)

func _on_node_height_changed(value: float) -> void:
	var bridge := plan.get_skybridge(selected_bridge_id)
	if bridge == null or selected_node_index < 0:
		return
	var index := selected_node_index
	if index == 0 or index == bridge.nodes.size() - 1:
		# 端点与结合点绑定：高度换算为楼层写回结合点，端点、门洞与廊桥一起移动。
		var connector_id := bridge.connector_a if index == 0 else bridge.connector_b
		var connector := plan.get_connector(connector_id)
		var footprint := plan.get_footprint(connector.building_id) if connector != null else null
		if connector != null and footprint != null and footprint.floor_height > 0.0:
			var floor := _apply_connector_floor(connector, roundi(value / footprint.floor_height))
			if floor >= 0:
				selected_connector_id = connector.id
				connector_floor_spin.set_value_no_signal(floor)
				node_height_spin.set_value_no_signal(floor * footprint.floor_height)
				if detail_connector_floor_spin != null:
					detail_connector_floor_spin.set_value_no_signal(floor)
					detail_node_height_spin.set_value_no_signal(floor * footprint.floor_height)
				return
	var before := _bridge_snapshot(bridge)
	var position: Vector3 = bridge.nodes[index].get("position", Vector3.ZERO)
	position.y = value
	bridge.set_node_position(index, position)
	_after_bridge_edit("调整桥面高度", bridge, before)

func _after_bridge_edit(name: String, bridge: PCGSkybridgeDefinition, before: Dictionary) -> void:
	var after := _bridge_snapshot(bridge)
	_register_bridge_action(name, bridge.id, before, after)
	_sync_skybridges()
	plan_editor.set_plan(plan)
	if detail_plan_editor != null:
		detail_plan_editor.set_plan(plan)

func _update_node_editor() -> void:
	var bridge := plan.get_skybridge(selected_bridge_id)
	regenerate_bridge_button.disabled = bridge == null
	var enabled := bridge != null and selected_node_index >= 0
	tension_spin.editable = enabled
	node_height_spin.editable = enabled
	if detail_tension_spin != null:
		detail_tension_spin.editable = enabled
		detail_node_height_spin.editable = enabled
		detail_regenerate_bridge_button.disabled = bridge == null
		detail_delete_bridge_button.disabled = bridge == null
	if not enabled:
		return
	tension_spin.set_value_no_signal(bridge.node_tension(selected_node_index))
	var position: Vector3 = bridge.nodes[selected_node_index].get("position", Vector3.ZERO)
	node_height_spin.set_value_no_signal(position.y)
	if detail_tension_spin != null:
		detail_tension_spin.set_value_no_signal(tension_spin.value)
		detail_node_height_spin.set_value_no_signal(position.y)

func _repair_selected() -> void:
	var footprint := plan.get_footprint(selected_id)
	if footprint == null:
		status_label.text = "请先选择需要修复的建筑。"
		return
	if _rebuild_building(selected_id):
		var building: Node3D = building_nodes[selected_id]
		var rejected := int(building.get_meta("rejected_decorations", 0))
		status_label.text = "已修复选中建筑：重排门窗并避开占用冲突；阻止 %d 处立面组件放置。" % rejected

func _toggle_interior_preview() -> void:
	if floor_tools.visible:
		floor_tools.leave()
	if not _interior_preview_id.is_empty():
		_exit_interior_preview()
		return
	var footprint := plan.get_footprint(selected_id)
	if footprint == null or selected_ids.size() != 1 or not building_nodes.has(selected_id):
		status_label.text = "请先选中一栋建筑，再进入内部结构查看。"
		return
	var building: Node3D = building_nodes[selected_id]
	if building.get_node_or_null("InteriorStructure") == null:
		var interior := InteriorGen.new().build([footprint])
		building.add_child(interior["root"])
	_interior_preview_id = selected_id
	_interior_camera_backup = {
		"projection": camera.projection, "size": camera.size,
		"target": camera_target, "yaw": camera_yaw, "pitch": camera_pitch,
		"distance": camera_distance, "gizmos": gizmos.visible,
	}
	for id in building_nodes:
		building_nodes[id].visible = id == selected_id
	if skybridge_root != null:
		skybridge_root.visible = false
	gizmos.visible = false
	_set_exterior_transparency(building, 0.84)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = maxf(footprint.height() * 1.25, maxf(8.,_polygon_bounds(footprint.normalized_polygon()).size.x*1.3))
	var bounds := _polygon_bounds(footprint.normalized_polygon())
	camera_target = Vector3(bounds.get_center().x, footprint.ground_elevation + footprint.height() * 0.5, bounds.get_center().y)
	camera_yaw = 0.0
	camera_pitch = 0.0
	camera_distance = maxf(20.0, footprint.height() * 1.5)
	_update_camera()
	_update_inspector()
	status_label.text = "内部结构侧视：外墙与附着组件半透明，楼板、柱网和台阶实体显示；再次点击退出。"

func _exit_interior_preview() -> void:
	if _interior_preview_id.is_empty():
		return
	if building_nodes.has(_interior_preview_id):
		_set_exterior_transparency(building_nodes[_interior_preview_id], 0.0)
	for building in building_nodes.values():
		building.visible = true
	if skybridge_root != null:
		skybridge_root.visible = true
	camera.projection = int(_interior_camera_backup.get("projection", Camera3D.PROJECTION_PERSPECTIVE))
	camera.size = float(_interior_camera_backup.get("size", 20.0))
	camera_target = _interior_camera_backup.get("target", camera_target)
	camera_yaw = float(_interior_camera_backup.get("yaw", camera_yaw))
	camera_pitch = float(_interior_camera_backup.get("pitch", camera_pitch))
	camera_distance = float(_interior_camera_backup.get("distance", camera_distance))
	gizmos.visible = bool(_interior_camera_backup.get("gizmos", true))
	_interior_preview_id = &""
	_interior_camera_backup.clear()
	_update_camera()
	_update_inspector()
	status_label.text = "已恢复建筑外观和原相机视角。"

func _set_exterior_transparency(node: Node, value: float) -> void:
	if node.name == "InteriorStructure" or node.get_meta("wall_role", &"") == &"interior":
		return
	if node is MeshInstance3D:
		var id := node.get_instance_id()
		if value > 0.0:
			if _interior_transparent_material == null:
				_interior_transparent_material = StandardMaterial3D.new()
				_interior_transparent_material.albedo_color = Color(0.72, 0.84, 0.88, 0.16)
				_interior_transparent_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				_interior_transparent_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				_interior_transparent_material.cull_mode = BaseMaterial3D.CULL_DISABLED
			if not _interior_material_backup.has(id):
				var surfaces: Array = []
				for surface in node.mesh.get_surface_count():
					surfaces.append(node.get_surface_override_material(surface))
				_interior_material_backup[id] = {"override": node.material_override, "surfaces": surfaces}
			node.material_override = _interior_transparent_material
			for surface in node.mesh.get_surface_count():
				node.set_surface_override_material(surface, _interior_transparent_material)
		elif _interior_material_backup.has(id):
			var backup: Dictionary = _interior_material_backup[id]
			node.material_override = backup["override"]
			for surface in backup["surfaces"].size():
				node.set_surface_override_material(surface, backup["surfaces"][surface])
			_interior_material_backup.erase(id)
	for child in node.get_children():
		_set_exterior_transparency(child, value)

func _select_footprint(id: StringName, additive: bool = false) -> void:
	if id!=selected_id:
		selected_attachment_id = ""
		selected_attachment_building_id = &""
		_sync_attachment_views()
	if not _interior_preview_id.is_empty() and (additive or id != _interior_preview_id):
		_exit_interior_preview()
	if additive or id != selected_id:
		selected_section_id = &""
	if additive:
		if selected_ids.has(id):
			selected_ids.erase(id)
		else:
			selected_ids.append(id)
		selected_id = id if selected_ids.has(id) else (selected_ids[-1] if not selected_ids.is_empty() else &"")
	else:
		selected_ids.assign([id] if not id.is_empty() else [])
		selected_id = id
	plan_editor.set_selection(selected_ids, selected_id)
	if detail_plan_editor != null:
		detail_plan_editor.set_selection(selected_ids, selected_id)
	_update_inspector()
	_update_fusion_button()

func _focus_knot(hit: Dictionary):
	plan_editor.focus_knot(hit)
	if detail_plan_editor:
		detail_plan_editor.focus_knot(hit)

func _on_section_selected(id: StringName) -> void:
	selected_section_id = id
	plan_editor.selected_section_id = id
	if detail_plan_editor != null:
		detail_plan_editor.selected_section_id = id
	plan_editor.queue_redraw()
	if detail_plan_editor != null:
		detail_plan_editor.queue_redraw()

func _update_inspector() -> void:
	mount_editor.refresh()
	floor_tools.refresh()
	var footprint := plan.get_footprint(selected_id)
	var enabled := footprint != null
	var composite := enabled and footprint.is_fused()
	var guarded: Array[SpinBox] = [floors_spin, floor_height_spin, seed_spin,
		detail_floors_spin, detail_floor_height_spin, detail_seed_spin]
	for spin in guarded:
		if spin != null:
			spin.set_block_signals(true)
	floors_spin.editable = enabled
	floors_spin.min_value = footprint.minimum_floors() if composite else 1.0
	floor_height_spin.editable = enabled and not composite
	seed_spin.editable = enabled and not composite
	if detail_floors_spin != null:
		detail_floors_spin.editable = enabled
		detail_floors_spin.min_value = floors_spin.min_value
		detail_floor_height_spin.editable = floor_height_spin.editable
		detail_seed_spin.editable = seed_spin.editable
	if panel_preview_check != null:
		panel_preview_check.disabled = not enabled or composite
		panel_width_spin.editable = enabled and not composite
		fuse_panels_button.disabled = not enabled or composite or footprint.wall_panels_fused
	interior_button.disabled = not enabled or selected_ids.size() != 1
	interior_button.text = "退出内部结构查看" if not _interior_preview_id.is_empty() else "侧视查看内部"
	_update_decoration_controls(footprint)
	if not enabled:
		selected_label.text = "未选择建筑"
		if detail_selected_label != null:
			detail_selected_label.text = selected_label.text
		_last_param_snapshot = {}
		for spin in guarded:
			if spin != null:
				spin.set_block_signals(false)
		return
	if composite:
		var sections: PackedStringArray = []
		for section in footprint.fused_sections:
			sections.append("%s: %d层 / 层高%.2fm" % [section.id, section.floors, section.floor_height])
		var rule := "统一楼层模式，最低总楼层数 %d" if footprint.fused_uniform_floors else "总楼层数最低 %d，顶部差保持不变"
		selected_label.text = "%s · %d个分区 · %.2fm 高\n%s\n%s" % [
			footprint.id, footprint.fused_sections.size(), footprint.height(),
			"\n".join(sections), rule % footprint.minimum_floors()]
	else:
		var source:Dictionary = plan.map_data.get("sources",{}).get(String(footprint.id),{})
		var display_name := str(source.get("properties",{}).get("name",source.get("key",footprint.id)))
		selected_label.text = "%s · %.2f m 高" % [display_name.left(21), footprint.height()+preload("res://scripts/building/roof.gd").rise(footprint.roof)]
	if detail_selected_label != null:
		detail_selected_label.text = selected_label.text
	floors_spin.set_value_no_signal(footprint.floors)
	floor_height_spin.set_value_no_signal(footprint.floor_height)
	seed_spin.set_value_no_signal(footprint.seed)
	if detail_floors_spin != null:
		detail_floors_spin.set_value_no_signal(footprint.floors)
		detail_floor_height_spin.set_value_no_signal(footprint.floor_height)
		detail_seed_spin.set_value_no_signal(footprint.seed)
	panel_preview_check.set_pressed_no_signal(not footprint.wall_panels_fused)
	panel_width_spin.set_value_no_signal(footprint.wall_panel_width)
	_last_param_snapshot = _footprint_snapshot(footprint)
	for spin in guarded:
		if spin != null:
			spin.set_block_signals(false)

func _update_stats() -> void:
	if stats_label == null:
		return
	var components := 0
	var triangles := 0
	var wall_panels := 0
	var panel_preview_buildings := 0
	for node in building_nodes.values():
		components += int(node.get_meta("component_count", 0))
		triangles += int(node.get_meta("triangle_count", 0))
		wall_panels += int(node.get_meta("wall_panel_count", 0))
		if not bool(node.get_meta("wall_panel_fused", true)):
			panel_preview_buildings += 1
	var bridges := 0
	var junctions := 0
	if skybridge_root != null:
		for child in skybridge_root.get_children():
			match String(child.get_meta("bridge_role", "")):
				"skybridge":
					bridges += 1
					triangles += MeshBuildUtil.triangle_count(child.mesh)
				"skybridge_junction":
					junctions += 1
					triangles += MeshBuildUtil.triangle_count(child.mesh)
	stats_label.text = "%d 栋建筑 · %d 条道路\n%d 个标准组件实例\n%d 条廊桥 · %d 个交叉合并结构\n%d 块派生墙板 · %d 栋分板显示\n约 %d 个三角形（含实例）" % [
		building_nodes.size(), plan.ground_roads.size(), components, bridges, junctions, wall_panels,
		panel_preview_buildings, triangles]
	if building_nodes.size()>=100:
		stats_label.text += "\n远景简化 · 180 m 内显示室内和附着"

func _on_building_move_started(id: StringName) -> void:
	if not plan_editor.selected_ids.has(id):
		_select_footprint(id)
	_drag_before = _footprint_snapshot(plan.get_footprint(id))

func _on_building_moved(id: StringName, delta: Vector2) -> void:
	var footprint := plan.get_footprint(id)
	if footprint == null:
		return
	var issue := preload("res://scripts/map_import/map_source.gd").new().placement_error(plan,footprint,Transform2D(0,delta)*footprint.normalized_polygon())
	if issue!="":
		status_label.text = issue
		return
	var polygon := footprint.polygon.duplicate()
	for index in polygon.size():
		polygon[index] += delta
	footprint.polygon = polygon
	for section in footprint.fused_sections:
		var section_polygon: PackedVector2Array = section.polygon.duplicate()
		for index in section_polygon.size():
			section_polygon[index] += delta
		section.polygon = section_polygon
	_sync_plan()
	status_label.text = "建筑已平移 %.2f, %.2f m；主体与连接关系已同步。" % [delta.x, delta.y]

func _on_building_move_finished(id: StringName) -> void:
	var after := _footprint_snapshot(plan.get_footprint(id))
	if _drag_before.get("polygon")!=after.get("polygon"):
		_register_footprint_action("平移建筑", id, _drag_before, after, &"move_building:%s" % id)
	_drag_before = {}

func _on_vertex_drag_started(id: StringName) -> void:
	_select_footprint(id)
	_vertex_edit_valid = true
	_vertex_changed = false
	var f := plan.get_footprint(id)
	_anchor_positions.clear()
	_original_mounts.clear()
	_original_routes.clear()
	for section in f.fused_sections if f.is_fused() else [f]:
		if not section.mounts.is_empty():
			_original_mounts[section.id] = [section.normalized_polygon(),section.mounts.duplicate(true)]
		if section.interior_design!=InteriorGen.Routes.DEFAULT:
			_original_routes[section.id] = [InteriorGen.Routes.frame(section),section.interior_design.duplicate(true)]
	for connector in plan.connectors_for_building(id):
		_anchor_positions[connector.id] = connector.anchor(f).position
	_drag_before = _footprint_snapshot(f) if _anchor_positions.is_empty() else _plan_snapshot()

func _on_plan_edited(id: StringName) -> void:
	var f := plan.get_footprint(id)
	if not f or not _vertex_edit_valid:
		return
	_vertex_changed = true
	# A wall slide already remapped attached partitions in the new frame.
	var anchored := true
	var sliding:bool = plan_editor.edge_drag or (detail_plan_editor!=null and detail_plan_editor.edge_drag)
	for section in f.fused_sections if f.is_fused() else [f]:
		if _original_mounts.has(section.id):
			var anchors:Array = _original_mounts[section.id]
			if section.normalized_polygon().size()!=anchors[0].size():
				anchored = anchored and preload("res://scripts/building/facade_mount.gd").reanchor(section,anchors[0],anchors[1])
		if not sliding and _original_routes.has(section.id):
			var original: Array = _original_routes[section.id]
			InteriorGen.Routes.reframe(section,original[0],original[1])
	var valid := anchored and (not f.is_fused() or _refresh_fused_outline(f)) and f.validation_errors().is_empty()
	if valid and not plan.map_data.is_empty():
		valid = preload("res://scripts/map_import/map_source.gd").new().placement_error(plan,f,f.normalized_polygon())==""
	if valid:
		# Changing tessellation changes edge indices. Always project the
		# original anchor, so intermediate mouse positions cannot accumulate drift.
		for connector in plan.connectors_for_building(id):
			_apply_connector_position(connector,_anchor_positions[connector.id])
		valid = _rebuild_building(id)
	if not valid:
		_vertex_edit_valid = false
		if _anchor_positions.is_empty():
			session.restore_footprint(id,_drag_before)
		else:
			session.restore(_drag_before)
		for view in [plan_editor,detail_plan_editor]:
			if view:
				view.cancel_vertex_drag()
		_sync_plan()
		status_label.text = "轮廓、分区连接或室内路线无效，已恢复编辑前状态。"
		return
	if not _anchor_positions.is_empty():
		for connector in plan.connectors_for_building(id):
			_follow_connector_anchor(connector)
		_sync_skybridges()
	plan_editor.queue_redraw()
	if detail_plan_editor:
		detail_plan_editor.queue_redraw()
	_update_inspector()

func _refresh_fused_outline(footprint: PCGBuildingFootprint) -> bool:
	if footprint.fused_sections.size() < 2:
		return false
	var primary: PackedVector2Array = footprint.fused_sections[0].normalized_polygon()
	var others: Array = []
	for index in range(1, footprint.fused_sections.size()):
		others.append(footprint.fused_sections[index].normalized_polygon())
	var rings:Array = plan.map_data.get("sources",{}).get(String(footprint.id),{}).get("geometry",[])
	if rings.size()>1:
		var exterior := preload("res://scripts/map_import/courtyard.gd").outline(footprint.fused_sections,rings.size()-1)
		if exterior.is_empty(): return false
		footprint.polygon = exterior
		return true
	if not FootprintGeometryOps.can_fuse(primary, others):
		return false
	footprint.polygon = FootprintGeometryOps.fuse(primary, others)
	return footprint.validation_errors().is_empty()

func _on_vertex_drag_finished(id: StringName) -> void:
	if _vertex_edit_valid and _vertex_changed:
		var section_id := selected_section_id
		var focus := plan_editor.outline_focus
		if _anchor_positions.is_empty():
			_register_footprint_action("编辑建筑轮廓",id,_drag_before,_footprint_snapshot(plan.get_footprint(id)))
		else:
			_register_plan_action("编辑建筑轮廓与结合点",_drag_before,_plan_snapshot())
		_focus_knot(focus)
		_on_section_selected(section_id)
		status_label.text = "轮廓已更新 · 双击边线加点，选中节点可开关贝塞尔手柄。"
	_drag_before = {}
	_anchor_positions.clear()
	_vertex_changed = false

func _on_floors_changed(value: float) -> void:
	_change_parameter("floors", int(value))

func _on_floor_height_changed(value: float) -> void:
	_change_parameter("floor_height", value)

func _on_seed_changed(value: float) -> void:
	_change_parameter("seed", int(value))

func _on_panel_preview_toggled(pressed: bool) -> void:
	var footprint := plan.get_footprint(selected_id)
	if footprint == null:
		return
	_change_parameter("wall_panels_fused", not pressed)
	if pressed:
		status_label.text = "已开启 %s 的墙板单元预览：按槽位分板显示整栋墙面，可改墙板模数后再确认融合。" % selected_id
	else:
		status_label.text = "已恢复 %s 为整栋融合墙板（DerivedSolid）显示；平面、组件与廊桥不受影响。" % selected_id

func _on_wall_panel_width_changed(value: float) -> void:
	_change_parameter("wall_panel_width", value)

func _on_fuse_panels_confirmed() -> void:
	var footprint := plan.get_footprint(selected_id)
	if footprint == null:
		status_label.text = "请先选择需要确认融合墙板的建筑。"
		return
	if footprint.wall_panels_fused:
		status_label.text = "%s 已是整栋融合墙板显示，无需再确认；如需分板显示请勾选“墙板单元预览”。" % selected_id
		return
	_change_parameter("wall_panels_fused", true)
	status_label.text = "已确认并融合 %s 的整栋墙板：恢复 DerivedSolid 显示；未合并建筑轮廓，平面、组件与廊桥不变，可撤销。" % selected_id

func _show_decoration_rules() -> void:
	_cancel_placement()
	selected_attachment_id = ""
	selected_attachment_building_id = &""
	_sync_attachment_views()
	menu.inspector.ensure_control_visible(decoration_panel)
	status_label.text = "选中建筑后，在右侧调整每种窗外装饰的开关与生成概率。"

func _update_hangar_status() -> void:
	if decoration_panel == null or not decoration_panel.has_node("HangarStatus"): return
	var building: Node = building_nodes.get(selected_id)
	if building == null: return
	var count := 0
	for node in building.get_node("StandardComponents").get_children():
		if node.get_meta("component_role") == PCGBuildingComponentDefinition.Role.AIR_CONDITIONER and not node.get_meta("occluded_by_passage",false):
			count += 1
	var message := "机库外机 · 已生成 %d 台" % count
	if not attachment_button.button_pressed:
		message += "（已隐藏）\n请在顶栏开启「显示自动组件」。"
	else:
		message += "\n默认挂在二层及以上的自动窗位。"
	for panel in [decoration_panel,detail_decoration_panel]:
		if panel != null and panel.has_node("HangarStatus"):
			panel.get_node("HangarStatus").text = message

func _update_decoration_controls(footprint: PCGBuildingFootprint) -> void:
	if decoration_panel == null:
		return
	_decoration_controls_updating = true
	var industrial := footprint != null and Generator.industrial_hangar(footprint)
	for panel in [decoration_panel, detail_decoration_panel]:
		if panel == null:
			continue
		for child in panel.get_children():
			panel.remove_child(child)
			child.queue_free()
		_add_heading(panel, "窗外挂载装饰")
		if footprint == null:
			_add_hint(panel, "选中建筑后可调整类型与分布密度。")
			continue
		if industrial:
			_add_hint(panel, "")
			panel.get_child(-1).name = "HangarStatus"
		else:
			_add_hint(panel, "各类型独立抽样；0% 不生成，100% 尽量生成。\n修改后立即重建当前建筑并支持撤销。")
		for rule in _decoration_rule_entries(footprint):
			var definition := catalog.get_definition(rule.component_id)
			if definition == null or (industrial and not Generator.allowed_on_hangar(definition)):
				continue
			var row := HBoxContainer.new()
			row.name = String(rule.component_id)
			row.add_theme_constant_override("separation", 5)
			panel.add_child(row)
			var enabled := CheckBox.new()
			enabled.button_pressed = rule.enabled
			enabled.focus_mode = Control.FOCUS_NONE
			enabled.tooltip_text = "启用或停用该窗外装饰类型"
			enabled.toggled.connect(_on_decoration_enabled_changed.bind(rule.component_id))
			row.add_child(enabled)
			var label := Label.new()
			label.text = definition.display_name
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.add_theme_font_size_override("font_size", 13)
			row.add_child(label)
			var probability := SpinBox.new()
			probability.min_value = 0.0
			probability.max_value = 100.0
			probability.step = 1.0
			probability.suffix = "%"
			probability.value = rule.probability * 100.0
			probability.custom_minimum_size.x = 86.0
			probability.value_changed.connect(_on_decoration_probability_changed.bind(rule.component_id))
			row.add_child(probability)
		_button(panel, "恢复默认分布", _reset_decoration_rules)
	_decoration_controls_updating = false
	if industrial: _update_hangar_status()

func _decoration_rule_entries(footprint: PCGBuildingFootprint) -> Array:
	var entries := footprint.resolved_decoration_rules().duplicate()
	var existing: Dictionary = {}
	for rule in entries:
		existing[rule.component_id] = true
	for definition in catalog.decoration_definitions():
		if existing.has(definition.id):
			continue
		var rule := DecorationRule.new()
		rule.component_id = definition.id
		rule.floor_scope = DecorationRule.FloorScope.UPPER
		rule.probability = 0.2
		entries.append(rule)
	return entries

func _decoration_rule_after_edit(component_id: StringName, field: StringName, value: Variant) -> Array:
	var footprint := plan.get_footprint(selected_id)
	if footprint == null:
		return []
	var rules := footprint.resolved_decoration_rules()
	var edited: Array = []
	var found := false
	for rule in rules:
		var copy := rule.duplicate(true) as DecorationRule
		if copy.component_id == component_id:
			copy.set(field, value)
			found = true
		edited.append(copy)
	if not found:
		var addition := DecorationRule.new()
		addition.component_id = component_id
		addition.floor_scope = DecorationRule.FloorScope.UPPER
		addition.probability = 0.2
		addition.set(field, value)
		edited.append(addition)
	return edited

func _on_decoration_enabled_changed(value: bool, component_id: StringName) -> void:
	if _decoration_controls_updating:
		return
	_change_parameter("decoration_rules", _decoration_rule_after_edit(component_id, &"enabled", value))

func _on_decoration_probability_changed(value: float, component_id: StringName) -> void:
	if _decoration_controls_updating:
		return
	_change_parameter("decoration_rules",
		_decoration_rule_after_edit(component_id, &"probability", clampf(value / 100.0, 0.0, 1.0)))

func _reset_decoration_rules() -> void:
	var footprint := plan.get_footprint(selected_id)
	if footprint == null:
		return
	_change_parameter("decoration_rules", footprint.default_decoration_rules())
	status_label.text = "已恢复默认窗外装饰类型与分布密度。"

func _change_parameter(property: StringName, value: Variant) -> void:
	var footprint := plan.get_footprint(selected_id)
	if footprint == null:
		return
	if footprint.is_fused() and property in [&"floor_height", &"seed", &"wall_panel_width", &"wall_panels_fused"]:
		status_label.text = "复合建筑按来源分区保留层高、种子和墙板设置；总楼层数可统一调整。"
		return
	var before := _last_param_snapshot.duplicate(true)
	var before_digest := PCGCanonicalSerializer.hash_document(footprint.semantic_data())
	if property == &"floors" and footprint.is_fused():
		footprint.set_fused_floors(int(value))
	else:
		footprint.set(property, value)
	if before_digest == PCGCanonicalSerializer.hash_document(footprint.semantic_data()):
		_update_inspector()
		return
	var problems := footprint.validation_errors()
	if not problems.is_empty():
		session.restore_footprint(selected_id,before)
		_update_inspector()
		status_label.text = problems[0]
		return
	var after := _footprint_snapshot(footprint)
	_register_footprint_action("修改建筑参数", selected_id, before, after, &"param:%s:%s" % [selected_id, property])
	_last_param_snapshot = after
	_rebuild_building(selected_id)
	_update_inspector()

func _add_footprint() -> void:
	var before := _plan_snapshot()
	var footprint := Footprint.new()
	var index := plan.footprints.size() + 1
	footprint.id = &"house_%d" % index
	while plan.get_footprint(footprint.id) != null:
		index += 1
		footprint.id = &"house_%d" % index
	var random := PCGDeterministicRng.create_stream(plan.master_seed, {
		"building": footprint.id, "purpose": &"layout",
	})
	footprint.polygon = _density_aware_shape(random, footprint.id)
	footprint.floors = random.randi_range(2, 6)
	footprint.seed = random.randi_range(0, 9999)
	var palette: Array[Color] = [Color("c39a78"), Color("a8b1a0"), Color("b98065"), Color("b7a48b"), Color("91a7ad")]
	footprint.wall_color = palette[random.pick_index(palette.size())]
	footprint.wall_material_id = &"building/wall/%s" % footprint.id
	plan.footprints.append(footprint)
	selected_id = footprint.id
	_sync_plan()
	_select_footprint(selected_id)
	_register_plan_action("新增建筑", before, _plan_snapshot())
	status_label.text = "已在低密度区域新增 %s：%d 层；位置、轮廓和参数可复现。" % [footprint.id, footprint.floors]

func _density_aware_shape(random: PCGRandomStream, id: StringName) -> PackedVector2Array:
	return FootprintGeometryOps.density_aware_shape(random, _plan_polygons())

func _plan_polygons() -> Array:
	var polygons: Array = []
	for footprint in plan.footprints:
		if footprint != null:
			polygons.append(footprint.normalized_polygon())
	return polygons

func _density_at(point: Vector2) -> float:
	return FootprintGeometryOps.density_at(point, _plan_polygons())

func _shape_overlaps(shape: PackedVector2Array, point: Vector2) -> bool:
	return FootprintGeometryOps.shape_overlaps(shape, point, _plan_polygons())

func _fuse_selected() -> void:
	if selected_ids.size() < 2:
		status_label.text = "请先按住 Shift 选择至少两栋建筑。"
		return
	if not _can_fuse_selection():
		status_label.text = "选中的建筑必须轮廓相交或相接，才能融合。"
		return
	var targets: Array[PCGBuildingFootprint] = []
	for id in selected_ids:
		var item := plan.get_footprint(id)
		if item == null:
			return
		if not plan.connectors_for_building(id).is_empty():
			status_label.text = "%s 仍有廊桥结合点；请先移除连接，再融合。" % id
			return
		targets.append(item)
	var before := _plan_snapshot()
	var footprint := plan.get_footprint(selected_id)
	var others: Array = []
	var sections: Array[PCGBuildingFootprint] = []
	for target in targets:
		if target.id != footprint.id:
			others.append(target.normalized_polygon())
		if target.is_fused():
			for section in target.fused_sections:
				sections.append(section.duplicate(true) as PCGBuildingFootprint)
		else:
			sections.append(target.duplicate(true) as PCGBuildingFootprint)
	var top_floors := 1
	var lowest_floors := sections[0].floors
	for section in sections:
		top_floors = maxi(top_floors, section.floors)
		lowest_floors = mini(lowest_floors, section.floors)
	var offsets := PackedInt32Array()
	footprint.fused_uniform_floors = fusion_height_mode == 1
	for section in sections:
		offsets.append(0 if footprint.fused_uniform_floors else top_floors - section.floors)
	footprint.polygon = FootprintGeometryOps.fuse(footprint.normalized_polygon(), others)
	footprint.mounts = []
	footprint.handles = PackedVector2Array()
	footprint.fused_sections = sections
	footprint.fused_floor_offsets = offsets
	footprint.fused_min_floors = 1 if footprint.fused_uniform_floors else top_floors - lowest_floors + 1
	footprint.set_fused_floors(top_floors)
	for other in targets:
		if other.id != footprint.id:
			plan.footprints.erase(other)
	if not _sync_plan():
		var reason := status_label.text
		session.restore(before)
		_sync_plan()
		status_label.text = reason
		return
	selected_ids.assign([footprint.id])
	_select_footprint(footprint.id)
	_register_plan_action("融合选中建筑", before, _plan_snapshot())
	status_label.text = "已按统一楼层融合 %d 个分区到 %s；所有分区均为 %d 层，可整体调整或撤销。" % [sections.size(), footprint.id, footprint.floors] if footprint.fused_uniform_floors else "已融合 %d 个分区到 %s；保留原顶部差、层高、门窗布局与内部标高，可整体调整楼层或撤销。" % [sections.size(), footprint.id]

func _separate_selected() -> void:
	var footprint := plan.get_footprint(selected_id)
	if footprint == null or not footprint.is_fused():
		status_label.text = "请先选中一个已融合建筑，再执行分离。"
		return
	if not plan.connectors_for_building(selected_id).is_empty():
		status_label.text = "%s 仍有廊桥结合点；请先移除连接，再分离。" % selected_id
		return
	var before := _plan_snapshot()
	var index := plan.footprints.find(footprint)
	var restored: Array[PCGBuildingFootprint] = []
	for section in footprint.fused_sections:
		restored.append(section.duplicate(true) as PCGBuildingFootprint)
	plan.footprints.remove_at(index)
	for offset in restored.size():
		plan.footprints.insert(index + offset, restored[offset])
	_sync_plan()
	_select_footprint(restored[0].id)
	_register_plan_action("分离融合建筑", before, _plan_snapshot())
	status_label.text = "已将复合建筑分离为 %d 栋独立建筑；各分区参数与立面布局保持不变，可撤销。" % restored.size()

func _can_fuse_selection() -> bool:
	if selected_ids.size() < 2:
		return false
	var primary := plan.get_footprint(selected_id)
	if primary == null:
		return false
	var others: Array = []
	for id in selected_ids:
		if id == selected_id:
			continue
		var other := plan.get_footprint(id)
		if other == null:
			return false
		others.append(other.normalized_polygon())
	return FootprintGeometryOps.can_fuse(primary.normalized_polygon(), others)

func _update_fusion_button() -> void:
	if fusion_button == null:
		return
	var can_fuse := _can_fuse_selection()
	fusion_button.disabled = not can_fuse
	fusion_button.tooltip_text = "选择至少两栋相交或相接的建筑后可用。" if not can_fuse else "融合当前选中的建筑，可撤销。"
	var footprint := plan.get_footprint(selected_id)
	var cannot_separate := selected_ids.size() != 1 or footprint == null or not footprint.is_fused()
	separate_button.disabled = cannot_separate
	if detail_fusion_button != null:
		detail_fusion_button.disabled = not can_fuse
		detail_separate_button.disabled = cannot_separate

func _split_selected() -> void:
	var footprint := plan.get_footprint(selected_id)
	if footprint == null:
		return
	if footprint.is_fused():
		_split_fused_section(footprint)
		return
	if not plan.connectors_for_building(selected_id).is_empty():
		status_label.text = "%s 仍有廊桥结合点；切分会改变立面边序号，请先移除连接，再切分。" % selected_id
		return
	var parts := FootprintGeometryOps.split_centered(footprint.normalized_polygon())
	var first: PackedVector2Array = parts["first"]
	var second: PackedVector2Array = parts["second"]
	if first.is_empty() or second.is_empty():
		status_label.text = "当前轮廓无法沿中心轴切分，请先调整平面。"
		return
	var mounts := preload("res://scripts/building/facade_mount.gd").split(footprint,first,second)
	if mounts.error!="":
		status_label.text = mounts.error
		return
	var divided := InteriorGen.Routes.split(footprint,first,second)
	if divided.error!="":
		status_label.text = divided.error
		return
	var before := _plan_snapshot()
	footprint.handles = PackedVector2Array()
	footprint.polygon = first
	var addition := footprint.duplicate(true) as PCGBuildingFootprint
	addition.id = &"%s_b" % footprint.id
	var suffix := 2
	while plan.get_footprint(addition.id) != null:
		addition.id = &"%s_b%d" % [footprint.id, suffix]
		suffix += 1
	addition.polygon = second
	footprint.mounts = mounts.first
	addition.mounts = mounts.second
	footprint.interior_design = divided.first
	addition.interior_design = divided.second
	plan.footprints.append(addition)
	if not _sync_plan():
		session.restore(before)
		_sync_plan()
		return
	_select_footprint(addition.id)
	_register_plan_action("切分面岛", before, _plan_snapshot())
	status_label.text = "已沿中心轴切分为两个独立面岛，原有 ID 保留给第一部分。"

func _split_fused_section(footprint: PCGBuildingFootprint) -> void:
	if not plan.connectors_for_building(footprint.id).is_empty():
		status_label.text = "%s 仍有廊桥结合点；请先移除连接，再切分。" % footprint.id
		return
	var section: PCGBuildingFootprint = null
	for candidate in footprint.fused_sections:
		if candidate.id == selected_section_id:
			section = candidate
			break
	if section == null:
		status_label.text = "请先在复合建筑内点击需要切分的来源分区或其中一个顶点。"
		return
	var parts := FootprintGeometryOps.split_centered(section.normalized_polygon())
	var first: PackedVector2Array = parts["first"]
	var second: PackedVector2Array = parts["second"]
	if first.is_empty() or second.is_empty():
		status_label.text = "当前来源分区无法沿中心轴切分，请先调整轮廓。"
		return
	var mounts := preload("res://scripts/building/facade_mount.gd").split(section,first,second)
	if mounts.error!="":
		status_label.text = mounts.error
		return
	var divided := InteriorGen.Routes.split(section,first,second)
	if divided.error!="":
		status_label.text = divided.error
		return
	var before := _plan_snapshot()
	var index := footprint.fused_sections.find(section)
	var addition := section.duplicate(true) as PCGBuildingFootprint
	addition.id = &"%s_b" % section.id
	var suffix := 2
	while plan.get_footprint(addition.id) != null or footprint.fused_sections.any(func(item): return item.id == addition.id):
		addition.id = &"%s_b%d" % [section.id, suffix]
		suffix += 1
	section.handles = PackedVector2Array()
	addition.handles = PackedVector2Array()
	section.polygon = first
	addition.polygon = second
	section.mounts = mounts.first
	addition.mounts = mounts.second
	section.interior_design = divided.first
	addition.interior_design = divided.second
	footprint.fused_sections.insert(index + 1, addition)
	footprint.fused_floor_offsets.insert(index + 1, footprint.fused_floor_offsets[index])
	if not _refresh_fused_outline(footprint):
		session.restore(before)
		_sync_plan()
		status_label.text = "切分后无法保持连续复合轮廓，已恢复原状态。"
		return
	_sync_plan()
	_select_footprint(footprint.id)
	_on_section_selected(addition.id)
	_register_plan_action("切分融合分区", before, _plan_snapshot())
	status_label.text = "已将 %s 切分为两个来源分区；其余分区、楼层模式和立面参数保持不变。" % section.id

func _delete_selected() -> void:
	var footprint := plan.get_footprint(selected_id)
	if footprint == null:
		return
	var before := _plan_snapshot()
	plan.footprints.erase(footprint)
	var orphan_connectors: Array = []
	for connector in plan.connectors:
		if connector != null and connector.building_id == footprint.id:
			orphan_connectors.append(connector)
	for connector in orphan_connectors:
		plan.connectors.erase(connector)
	var dead_bridges: Array = []
	for bridge in plan.skybridges:
		if bridge != null and (
				not plan.get_connector(bridge.connector_a)
				or not plan.get_connector(bridge.connector_b)):
			dead_bridges.append(bridge)
	for bridge in dead_bridges:
		plan.skybridges.erase(bridge)
	selected_id = plan.footprints[0].id if not plan.footprints.is_empty() else &""
	_sync_plan()
	_select_footprint(selected_id)
	_register_plan_action("删除面岛", before, _plan_snapshot())
	status_label.text = "已删除选中面岛及其结合点与廊桥，可通过撤销恢复。"

func _footprint_snapshot(footprint: PCGBuildingFootprint) -> Dictionary:
	if footprint == null:
		return {}
	var sections: Array = []
	for section in footprint.fused_sections:
		sections.append(section.duplicate(true))
	var decoration_rules: Array = []
	for rule in footprint.decoration_rules:
		decoration_rules.append(rule.duplicate(true))
	return {
		"polygon": footprint.polygon.duplicate(), "handles": footprint.handles.duplicate(),
		"mounts":footprint.mounts.duplicate(true), "interior_design": footprint.interior_design.duplicate(true), "floors": footprint.floors,
		"floor_height": footprint.floor_height, "seed": footprint.seed,
		"wall_color": footprint.wall_color, "wall_material_id": footprint.wall_material_id,
		"wall_panel_width": footprint.wall_panel_width,
		"wall_panels_fused": footprint.wall_panels_fused,
		"fused_sections": sections,
		"fused_floor_offsets": Array(footprint.fused_floor_offsets),
		"fused_min_floors": footprint.fused_min_floors,
		"fused_uniform_floors": footprint.fused_uniform_floors,
		"decoration_rules": decoration_rules,
	}

func _register_footprint_action(name: String, id: StringName, before: Dictionary, after: Dictionary, merge_key: StringName = &"") -> void:
	session.submit_footprint_action(name, id, before, after, merge_key)

func _bridge_snapshot(bridge: PCGSkybridgeDefinition) -> Dictionary:
	if bridge == null:
		return {}
	return {
		"nodes": bridge.nodes.duplicate(true),
		"auto_lift": bridge.auto_lift,
		"width": bridge.width,
		"height": bridge.height,
		"color": bridge.color,
	}

func _register_bridge_action(name: String, id: StringName, before: Dictionary, after: Dictionary, merge_key: StringName = &"") -> void:
	session.submit_bridge_action(name, id, before, after, merge_key)

func _plan_snapshot() -> Dictionary:
	return session.snapshot()

func _register_plan_action(name: String, before: Dictionary, after: Dictionary, merge_key: StringName = &"") -> void:
	session.submit_plan_action(name, before, after, merge_key)

# 会话历史应用入口：plan 数据已由 BuildingPlanSession 恢复，这里只做 UI/场景同步。
func _on_session_apply(command: PCGEditCommand, use_after: bool) -> void:
	_focus_knot({})
	match StringName(command.scope.get("op", &"")):
		&"plan":
			_update_terrain()
			if plan.get_footprint(selected_id) == null:
				selected_id = plan.footprints[0].id if not plan.footprints.is_empty() else &""
			if plan.get_skybridge(selected_bridge_id) == null:
				selected_bridge_id = &""
				selected_node_index = -1
			_sync_plan()
			if command.before.get("bindings",{})!=command.after.get("bindings",{}):
				for root in building_nodes.values():
					assets.display(plan,root,catalog)
			_select_footprint(selected_id)
			_update_node_editor()
		&"footprint":
			_rebuild_building(command.target_id)
			_select_footprint(command.target_id)
		&"bridge":
			_sync_skybridges()
			plan_editor.set_plan(plan)
			if detail_plan_editor != null:
				detail_plan_editor.set_plan(plan)
			_update_node_editor()
		&"terrain":
			_update_terrain()
			_sync_plan()

func _polygon_bounds(polygon: PackedVector2Array) -> Rect2:
	return FootprintGeometryOps.polygon_bounds(polygon)

func _plan_bounds() -> Rect2:
	var polygons := _plan_polygons()
	var bounds := FootprintGeometryOps.plan_bounds(polygons)
	var has_bounds := not polygons.is_empty()
	for road in plan.ground_roads:
		for point in road.points:
			if not has_bounds:
				bounds = Rect2(point,Vector2.ZERO)
				has_bounds = true
			else:
				bounds = bounds.expand(point)
	return bounds

func _show_roads(roads: Array) -> void:
	if road_root==null:
		return
	for child in road_root.get_children():
		road_root.remove_child(child)
		child.free()
	var generated := RoadGenerator.build(roads,plan)
	for child in generated.get_children():
		generated.remove_child(child)
		road_root.add_child(child)
	generated.free()

func _sync_roads() -> void:
	if road_root==null:
		return
	_show_roads(plan.ground_roads)
	_road_syncing = true
	road_list.clear()
	road_list.add_item("选择已有道路")
	for road in plan.ground_roads:
		var kind := String(road.kind)
		for i in road_kind_option.item_count:
			if road_kind_option.get_item_metadata(i)==kind:
				kind = road_kind_option.get_item_text(i)
				break
		road_list.add_item("%s · %s · %.1fm" % [road.id,kind,road.width])
	if road_candidate!=null:
		for index in plan.ground_roads.size():
			if plan.ground_roads[index].id==road_candidate.id:
				road_list.select(index+1)
	road_list.set_block_signals(false)
	_road_syncing = false
	_update_road_tools()
	if road_candidate==null and road_gizmos!=null:
		road_gizmos.rebuild(null)

func _begin_road_drawing() -> void:
	_set_editor_mode(PCGBuildingPlanEditor.InteractionMode.FOOTPRINT,"","road")
	road_list.select(0)
	road_drawing = true
	road_candidate = null
	road_preview_result.clear()
	_road_draft_heights.clear()
	_road_selected_node = -1
	_road_drag.clear()
	plan_editor.road_draft = PackedVector2Array()
	plan_editor.road_preview = null
	plan_editor.road_preview_outlines = []
	plan_editor.queue_redraw()
	if road_gizmos!=null: road_gizmos.rebuild(null)
	_update_road_tools()
	road_status.text = "在顶视或主视逐点绘制；主视按新节点标高落点，双击或右键完成，Esc 取消。"

func _select_road_at_top(event: InputEvent) -> bool:
	if road_drawing or menu.current!="road" or not event is InputEventMouseButton or not event.pressed or event.button_index!=MOUSE_BUTTON_LEFT:
		return false
	if not plan_editor.get_global_rect().has_point(event.position):
		return false
	var local: Vector2 = event.position-plan_editor.global_position
	var best_index := -1
	var best_distance := 16.
	for road_index in plan.ground_roads.size():
		var road := plan.ground_roads[road_index]
		for index in road.points.size()-1:
			var a := plan_editor.world_to_screen(road.points[index])
			var b := plan_editor.world_to_screen(road.points[index+1])
			var closest := Geometry2D.get_closest_point_to_segment(local,a,b)
			var distance: float = local.distance_to(closest)
			if distance<best_distance:
				best_distance = distance
				best_index = road_index
	if best_index<0:
		return false
	_on_road_selected(best_index+1)
	return true

func _road_input(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
		if road_drawing or road_candidate!=null:
			_cancel_road()
			return true
	if not road_drawing or not event is InputEventMouseButton or not event.pressed:
		return false
	var in_plan := plan_editor.get_global_rect().has_point(event.position)
	if in_plan:
		for control in plan_editor.get_children():
			if control is Control and control.is_visible_in_tree() and control.get_global_rect().has_point(event.position) and (control is Button or control is HBoxContainer):
				return false
	if not in_plan and _over_ui(event.position):
		return false
	if event.button_index==MOUSE_BUTTON_RIGHT or event.button_index==MOUSE_BUTTON_LEFT and event.double_click:
		_finish_road_drawing()
		return true
	if event.button_index!=MOUSE_BUTTON_LEFT:
		return false
	if in_plan:
		var point := plan_editor.screen_to_world(event.position-plan_editor.global_position)
		_append_road_draft_point(point,road_height_spin.value)
		return true
	var height := float(road_height_spin.value)
	var origin := camera.project_ray_origin(event.position)
	var direction := camera.project_ray_normal(event.position)
	var hit: Variant = Plane(Vector3.UP,height).intersects_ray(origin,direction)
	if hit!=null:
		_append_road_draft_point(Vector2(hit.x,hit.z),height)
	else:
		road_status.text = "当前视线无法落到指定标高平面，请调整相机。"
	return true

func _append_road_draft_point(point: Vector2,height: float) -> void:
	if not plan_editor.road_draft.is_empty() and point.distance_to(plan_editor.road_draft[-1])<.5:
		return
	plan_editor.road_draft.append(point)
	_road_draft_heights.append(height)
	plan_editor.queue_redraw()
	road_status.text = "已绘制 %d 个节点 · 最后标高 %.1fm；双击或右键完成。" % [plan_editor.road_draft.size(),height]

func _finish_road_drawing() -> void:
	if not road_drawing and road_candidate!=null:
		_preview_road()
		return
	if plan_editor.road_draft.size()<2:
		road_status.text = "道路至少需要两个相距 0.5 m 的节点。"
		return
	road_candidate = PCGGroundRoad.new()
	var index := plan.ground_roads.size()+1
	var existing := plan.ground_roads.map(func(road): return road.id)
	while StringName("road_%d" % index) in existing:
		index += 1
	road_candidate.id = StringName("road_%d" % index)
	road_candidate.points = plan_editor.road_draft.duplicate()
	road_candidate.heights = PackedFloat32Array(_road_draft_heights)
	road_candidate.width = road_width_spin.value
	road_candidate.kind = road_kind_option.get_item_metadata(maxi(0,road_kind_option.selected))
	road_candidate.elevation = road_height_spin.value
	road_drawing = false
	plan_editor.road_draft = PackedVector2Array()
	_road_draft_heights.clear()
	_preview_road()

func _on_road_selected(index: int) -> void:
	if _road_syncing or index>plan.ground_roads.size():
		return
	if index<=0:
		_cancel_road()
		return
	_choose_tool("road")
	road_list.select(index)
	road_candidate = plan.ground_roads[index-1].duplicate(true)
	_road_selected_node = -1
	road_width_spin.set_value_no_signal(road_candidate.width)
	road_height_spin.set_value_no_signal(road_candidate.elevation)
	for option in road_kind_option.item_count:
		if road_kind_option.get_item_metadata(option)==road_candidate.kind:
			road_kind_option.select(option)
			break
	_preview_road()

func _on_road_width_changed(value: float) -> void:
	if road_candidate!=null:
		road_candidate.width = value
		_preview_road()

func _on_road_kind_changed(index: int) -> void:
	var kind: String = road_kind_option.get_item_metadata(index)
	if kind=="elevated" and road_height_spin.value<1.:
		road_height_spin.value = 6.
	if road_candidate!=null:
		road_candidate.kind = kind
		road_candidate.ensure_heights()
		if kind=="elevated":
			var needs_height := true
			for height in road_candidate.heights:
				if height>=1.: needs_height = false
			if needs_height:
				for node in road_candidate.heights.size(): road_candidate.heights[node] = road_height_spin.value
		_preview_road()

func _on_road_node_height_changed(value: float) -> void:
	if _road_ui_updating or road_candidate==null or _road_selected_node<0:
		return
	road_candidate.set_point_height(_road_selected_node,value)
	_preview_road()

func _delete_road_node() -> void:
	if road_candidate==null or _road_selected_node<0 or road_candidate.points.size()<=2:
		road_status.text = "道路至少保留两个节点。"
		return
	road_candidate.ensure_heights()
	road_candidate.points.remove_at(_road_selected_node)
	road_candidate.heights.remove_at(_road_selected_node)
	_road_selected_node = -1
	_preview_road()

func _preview_road() -> void:
	if road_candidate==null:
		road_status.text = "请先绘制或选择一条道路。"
		return
	var problems := road_candidate.validation_errors()
	if not problems.is_empty():
		road_preview_result = {"ok":false,"conflicts":[{"building":"道路","reason":problems[0]}],"moved":[]}
	else:
		var policy: String = road_policy.get_item_metadata(maxi(0,road_policy.selected))
		road_preview_result = RoadController.apply(plan,road_candidate,policy)
	var outlines := []
	var impacts := []
	if road_preview_result.has("plan"):
		for id in road_preview_result.get("moved",[]):
			outlines.append(road_preview_result.plan.get_footprint(id).normalized_polygon())
			impacts.append({"id":id,"kind":"move","from":_road_building_center(plan.get_footprint(id),Vector3.ZERO),"to":_road_building_center(road_preview_result.plan.get_footprint(id),Vector3.ZERO)})
		for conflict in road_preview_result.get("conflicts",[]):
			var f = plan.get_footprint(conflict.building)
			if f!=null: impacts.append({"id":conflict.building,"kind":"conflict","from":_road_building_center(f,Vector3.ZERO),"to":_road_building_center(f,Vector3.ZERO)})
		_show_roads(road_preview_result.plan.ground_roads)
	else:
		_show_roads(plan.ground_roads+[road_candidate])
	for editor in [plan_editor,detail_plan_editor]:
		if editor!=null:
			editor.road_preview = road_candidate
			editor.road_preview_outlines = outlines
			editor.road_preview_impacts = impacts
			editor.queue_redraw()
	_sync_road_impacts(impacts)
	if road_gizmos!=null:
		road_gizmos.rebuild(road_candidate,true)
		road_gizmos.selected_node = _road_selected_node
	_road_ui_updating = true
	if _road_selected_node>=0 and _road_selected_node<road_candidate.points.size():
		road_node_height_spin.set_value_no_signal(road_candidate.point_height(_road_selected_node))
	_road_ui_updating = false
	_update_road_tools()
	var moved: Array = road_preview_result.get("moved",[])
	var conflicts: Array = road_preview_result.get("conflicts",[])
	road_status.text = "预览：%d 节点 · %d 栋退让 / 重排 · %d 项冲突。" % [road_candidate.points.size(),moved.size(),conflicts.size()]
	if not conflicts.is_empty():
		road_status.text += "\n%s：%s" % [conflicts[0].building,conflicts[0].reason]
	elif moved.is_empty():
		road_status.text += " 道路不占压建筑。"

func _road_building_center(f, fallback: Vector3) -> Vector3:
	if f==null:
		return fallback
	var bounds := FootprintGeometryOps.polygon_bounds(f.normalized_polygon())
	var center := bounds.get_center()
	return Vector3(center.x,f.ground_elevation+f.height()*.5,center.y)

func _sync_road_impacts(impacts: Array) -> void:
	if road_impact_root==null:
		return
	var signature := str(impacts).sha256_text()
	if signature==_road_impact_signature:
		return
	_road_impact_signature = signature
	for child in road_impact_root.get_children():
		road_impact_root.remove_child(child)
		child.free()
	if DisplayServer.get_name()=="headless":
		return
	var materials := {
		"move":_road_ghost_material(Color("70e1d1")),
		"conflict":_road_ghost_material(Color("ef9867")),
	}
	var count := 0
	for impact in impacts:
		if count>=24:
			break
		var kind: String = impact.get("kind","move")
		var source = building_nodes.get(impact.get("id",&""))
		if source==null:
			continue
		var ghost = _clone_road_ghost(source,materials[kind])
		if kind=="move":
			ghost.position += impact.to-impact.from
		road_impact_root.add_child(ghost)
		_road_impact_label("退让目标" if kind=="move" else "冲突",impact.to if kind=="move" else impact.from,materials[kind].albedo_color)
		count += 1

func _road_ghost_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color,.3)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	return material

func _clone_road_ghost(node: Node3D,material: Material) -> Node3D:
	var clone := Node3D.new()
	clone.transform = node.transform
	for child in node.get_children():
		if child is MeshInstance3D and child.mesh!=null:
			var visual := MeshInstance3D.new()
			visual.mesh = child.mesh
			visual.transform = child.transform
			visual.material_override = material
			for surface in visual.mesh.get_surface_count():
				visual.set_surface_override_material(surface,material)
			clone.add_child(visual)
		elif child is Node3D:
			clone.add_child(_clone_road_ghost(child,material))
	return clone

func _road_impact_label(text: String,position: Vector3,color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.font_size = 64
	label.pixel_size = .008
	label.outline_size = 10
	label.modulate = color
	label.position = position+Vector3.UP*2.2
	road_impact_root.add_child(label)

func _apply_road() -> void:
	if road_candidate==null:
		road_status.text = "请先绘制或选择一条道路。"
		return
	_preview_road()
	if not road_preview_result.get("ok",false):
		status_label.text = "道路仍有冲突，未修改方案；请改线、调宽、调整标高或更换策略。"
		return
	var next: PCGBuildingPlan = road_preview_result.plan
	var applied_id := road_candidate.id
	var label := "应用三维道路与建筑影响规则"
	_clear_road_preview()
	if _replace_plan(next,label):
		for index in plan.ground_roads.size():
			if plan.ground_roads[index].id==applied_id:
				_on_road_selected(index+1)
				break
		road_status.text = "道路已保存；当前选中可继续编辑、删除或结束编辑。"
		status_label.text = label+" · 已完成"

func _delete_road() -> void:
	var index := road_list.selected-1
	if index<0 or index>=plan.ground_roads.size():
		road_status.text = "请先选择要删除的道路。"
		return
	var next := plan.duplicate(true) as PCGBuildingPlan
	next.ground_roads.remove_at(index)
	_clear_road_preview()
	_replace_plan(next,"删除三维道路")

func _clear_road_preview() -> void:
	road_list.select(0)
	road_candidate = null
	road_preview_result.clear()
	road_drawing = false
	_road_drag.clear()
	_road_draft_heights.clear()
	_road_selected_node = -1
	_road_impact_signature = ""
	if road_impact_root!=null:
		for child in road_impact_root.get_children():
			road_impact_root.remove_child(child)
			child.free()
	_update_road_tools()
	if road_gizmos!=null: road_gizmos.rebuild(null)
	_show_roads(plan.ground_roads)
	for editor in [plan_editor,detail_plan_editor]:
		if editor!=null:
			editor.road_preview = null
			editor.road_preview_outlines = []
			editor.road_preview_impacts = []
			editor.road_draft = PackedVector2Array()
			editor.queue_redraw()

func _attachment_footprint():
	for footprint in plan.footprints:
		if footprint.id==selected_attachment_building_id:
			return footprint
		for section in footprint.fused_sections:
			if section.id==selected_attachment_building_id:
				return section
	return null

func _begin_attachment_placement(component_id: String) -> void:
	_choose_tool("facade")
	if menu.current != "facade": return
	mount_editor.clear()
	attachment_place_component = component_id
	status_label.text = "点击主视图中的一段墙面放置 %s；右侧可改宽高，Esc 可退出放置。" % component_id

func _place_attachment(screen_position: Vector2) -> bool:
	var definition := catalog.get_definition(StringName(attachment_place_component))
	if definition==null:
		return false
	var origin := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	var best := {}
	var target = null
	var best_distance := INF
	for footprint in plan.footprints:
		for section in footprint.fused_sections if footprint.is_fused() else [footprint]:
			var hit := Attach.raycast_facade(section,origin,direction)
			if hit.is_empty():
				continue
			var distance := origin.distance_to(hit.point)
			if distance<best_distance:
				best_distance = distance
				best = hit
				target = section
	if target==null:
		status_label.text = "未点中建筑墙面，请调整视角后再试。"
		return false
	var polygon: PackedVector2Array = target.normalized_polygon()
	var length := polygon[best.edge].distance_to(polygon[(best.edge+1)%polygon.size()])
	var width := minf(definition.size.x,length-Attach.EDGE_MARGIN*2.)
	var height := minf(definition.size.y,target.height()-.04)
	if width<Attach.MIN_WIDTH or height<Attach.MIN_HEIGHT:
		status_label.text = "墙面尺寸不足以容纳该组件。"
		return false
	var half_u := width*.5/length
	var item := Attach.make(String(definition.id),best.edge,clampf(best.u,half_u+Attach.EDGE_MARGIN/length,1.-half_u-Attach.EDGE_MARGIN/length),
		clampf(best.center_y,height*.5+.02,target.height()-height*.5),width,height,Attach.next_id(target,String(definition.id)))
	var before := _plan_snapshot()
	target.custom_attachments.append(item)
	if not _sync_plan():
		session.restore(before)
		_sync_plan()
		return false
	selected_attachment_building_id = target.id
	selected_attachment_id = item.id
	attachment_place_component = ""
	_register_plan_action("放置自定义墙面附着",before,_plan_snapshot())
	_sync_attachment_views()
	status_label.text = "已放置 %s；拖动黄色手柄调宽高，青色手柄移动，右侧可输入精确数值。" % item.id
	return true

func _start_mount_edit() -> void:
	_choose_tool("facade")
	attachment_place_component = ""
	selected_attachment_id = ""
	selected_attachment_building_id = &""
	_sync_attachment_views()

func _select_attachment(f,id: String) -> void:
	_choose_tool("facade")
	if menu.current != "facade": return
	mount_editor.clear()
	selected_attachment_building_id = f.id
	selected_attachment_id = id
	attachment_place_component = ""
	_sync_attachment_views()
	status_label.text = "已选中墙面附着 %s。" % id

func _sync_attachment_views() -> void:
	if attachment_gizmos!=null:
		attachment_gizmos.rebuild(_attachment_footprint(),selected_attachment_id)
	_update_attachment_panel()

func _update_attachment_panel() -> void:
	if attachment_panel==null:
		return
	var f = _attachment_footprint()
	var item := Attach.find(f,selected_attachment_id) if f!=null else {}
	attachment_panel.visible = not item.is_empty()
	if item.is_empty():
		return
	_updating_attachment_ui = true
	attachment_label.text = "%s / %s\n%s · 立面边 %d" % [f.id,item.id,item.component_id,item.edge]
	attachment_width_spin.value = item.width
	attachment_height_spin.value = item.height
	attachment_u_spin.value = item.u
	attachment_y_spin.value = item.center_y
	_updating_attachment_ui = false

func _on_attachment_value_changed(value: float,field: String) -> void:
	if _updating_attachment_ui:
		return
	var f = _attachment_footprint()
	var item := Attach.find(f,selected_attachment_id) if f!=null else {}
	if item.is_empty():
		return
	var before := _plan_snapshot()
	var previous := item.duplicate()
	if field == "height":
		item.merge(Attach.resized_height(item,value),true)
	else:
		item[field] = value
	var problems := Attach.validation_errors(f,catalog)
	if not problems.is_empty() or not _sync_plan():
		item.merge(previous,true)
		_sync_plan()
		status_label.text = problems[0] if not problems.is_empty() else "附着尺寸无效，已保留上一份有效显示。"
		_update_attachment_panel()
		return
	_register_plan_action("修改墙面附着尺寸与位置",before,_plan_snapshot(),StringName("attachment:%s:%s" % [selected_attachment_id,field]))
	_sync_attachment_views()

func _delete_selected_attachment() -> void:
	var f = _attachment_footprint()
	var item := Attach.find(f,selected_attachment_id) if f!=null else {}
	if item.is_empty():
		return
	var before := _plan_snapshot()
	f.custom_attachments.erase(item)
	selected_attachment_id = ""
	_register_plan_action("删除自定义墙面附着",before,_plan_snapshot())
	_sync_attachment_views()

func _role_name(role: int) -> String:
	return ["立面窗", "入口", "屋顶边线", "墙角", "立面出挑", "屋顶设备", "屋顶晾衣", "窗外晾衣", "小阳台", "双门入口", "廊桥", "自定义大门", "空调外机"][role]

func _input(event: InputEvent) -> void:
	if _road_input(event):
		get_viewport().set_input_as_handled()
		return
	if _select_road_at_top(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE and not attachment_place_component.is_empty():
		_cancel_placement()
		get_viewport().set_input_as_handled()
		return
	if menu.current in ["building","facade"] and attachment_place_component.is_empty() and mount_editor.is_inside_tree() and not template_dialog.visible and not route_dialog.visible and mount_editor.handle(event):
		get_viewport().set_input_as_handled()
		return
	if floor_tools.visible and floor_tools.mode=="room" and not template_dialog.visible and not route_dialog.visible \
			and floor_tools.rooms.rotate_key(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.is_command_or_control_pressed() and event.keycode==KEY_S:
		_save_plan()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo \
			and (event.ctrl_pressed or event.meta_pressed) and event.keycode in [KEY_1, KEY_2]:
		if event.keycode == KEY_1 and initial_selection == "":
			_open_surface()
		else:
			status_label.text = "当前已是建筑平面 / 廊桥工作台；Ctrl/⌘+1 进入表面组件。"
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_Z and (event.ctrl_pressed or event.meta_pressed):
		if template_dialog.visible:
			if template_dialog.editor.visible:
				template_dialog.editor.history_shortcut(event.shift_pressed)
			return
		if route_dialog.visible:
			route_dialog.history_shortcut(event.shift_pressed)
			get_viewport().set_input_as_handled()
			return
		for view in [plan_editor,detail_plan_editor]:
			if view and view._drag_vertex>=0:
				var id: StringName = view._drag_id
				view.cancel_vertex_drag()
				if _anchor_positions.is_empty():
					session.restore_footprint(id,_drag_before)
				else:
					session.restore(_drag_before)
				_sync_plan()
				_focus_knot({})
				_vertex_changed = false
				get_viewport().set_input_as_handled()
				return
		if floor_tools.visible and (floor_tools.dragging or floor_tools.rooms.pressed):
			floor_tools.rooms.cancel()
			floor_tools.dragging = false
			plan_editor.queue_redraw()
			get_viewport().set_input_as_handled()
			return
		_history_step(event.shift_pressed)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE:
		var was_panning := camera_panning
		if event.pressed:
			camera_panning = not plan_editor.get_global_rect().has_point(event.position)
			_last_camera_pan_position = event.position
		else:
			camera_panning = false
		if was_panning or camera_panning:
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and camera_panning:
		var pan_delta: Vector2 = event.position - _last_camera_pan_position
		_last_camera_pan_position = event.position
		var world_per_pixel := camera_distance * 0.0015
		camera_target -= camera.global_basis.x.normalized() * pan_delta.x * world_per_pixel
		camera_target += camera.global_basis.y.normalized() * pan_delta.y * world_per_pixel
		_update_camera()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		var was_orbiting := orbiting
		if event.pressed:
			orbiting = not plan_editor.get_global_rect().has_point(event.position)
			_last_orbit_position = event.position
		else:
			orbiting = false
		if was_orbiting or orbiting:
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and orbiting:
		var delta: Vector2 = event.position - _last_orbit_position
		_last_orbit_position = event.position
		camera_yaw -= delta.x * 0.006
		camera_pitch = clampf(camera_pitch + delta.y * 0.005, 0.12, 1.35)
		_update_camera()
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if not _over_ui(event.position) and road_candidate!=null and not road_drawing and road_gizmos!=null:
					var road_hit: Dictionary = road_gizmos.pick(event.position)
					if not road_hit.is_empty():
						_road_drag = road_hit
						_road_selected_node = road_hit.index
						_update_road_tools()
						road_gizmos.selected_node = _road_selected_node
						road_node_height_spin.set_value_no_signal(road_candidate.point_height(_road_selected_node))
						get_viewport().set_input_as_handled()
						return
				if not _over_ui(event.position) and menu.current=="road":
					var selected_road := RoadGizmos.pick_saved_road(plan.ground_roads,camera,event.position)
					if not selected_road.is_empty():
						for road_index in plan.ground_roads.size():
							if plan.ground_roads[road_index]==selected_road.road:
								_on_road_selected(road_index+1)
								get_viewport().set_input_as_handled()
								return
				if not _over_ui(event.position) and not attachment_place_component.is_empty():
					_place_attachment(event.position)
					get_viewport().set_input_as_handled()
					return
				if not _over_ui(event.position) and attachment_gizmos!=null:
					var attachment_hit: Dictionary = attachment_gizmos.pick(event.position)
					if not attachment_hit.is_empty():
						_attachment_drag = attachment_hit
						_attachment_drag_before = _plan_snapshot()
						get_viewport().set_input_as_handled()
						return
					var selected: Dictionary = attachment_gizmos.pick_attachment(event.position)
					if not selected.is_empty():
						var target = _attachment_footprint()
						if target!=null:
							_select_attachment(target,selected.id)
							get_viewport().set_input_as_handled()
							return
				if not _over_ui(event.position) and gizmos.visible and menu.current in ["building","bridge"]:
					var hit := gizmos.pick(event.position)
					if not hit.is_empty():
						_choose_tool("bridge")
						_main_drag = hit
						_main_drag_before = _bridge_snapshot(plan.get_skybridge(hit["bridge_id"]))
						_main_drag_start_screen = event.position
						if hit["kind"] == "handle":
							var meta: Dictionary = hit["meta"]
							_main_drag_start_offset = hit["position"] - meta["node"]
							_main_drag_ppm = _meters_per_pixel(hit["position"])
						gizmos.set_hover(hit)
						status_label.text = "已选中 %s 的贝塞尔手柄：上下拖动调垂直弯曲，水平移动不影响。" % hit["bridge_id"]
						get_viewport().set_input_as_handled()
			else:
				if not _road_drag.is_empty():
					_road_drag.clear()
					get_viewport().set_input_as_handled()
				if not _attachment_drag.is_empty():
					_attachment_drag.clear()
					_register_plan_action("拖动墙面附着",_attachment_drag_before,_plan_snapshot())
					_attachment_drag_before.clear()
					_sync_attachment_views()
					get_viewport().set_input_as_handled()
				if not _main_drag.is_empty():
					_finish_main_drag()
					get_viewport().set_input_as_handled()
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			camera_distance = maxf(7.0, camera_distance * 0.9)
			_update_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			camera_distance = minf(maxf(500.0,camera.far*.6), camera_distance * 1.1)
			_update_camera()
	elif event is InputEventMouseMotion and not _road_drag.is_empty():
		if road_candidate!=null:
			var values: Dictionary = road_gizmos.drag_value(_road_drag,event.position)
			if values.has("position"):
				road_candidate.set_point_position(_road_drag.index,values.position)
			if values.has("height"):
				road_candidate.set_point_height(_road_drag.index,values.height)
				road_node_height_spin.set_value_no_signal(values.height)
			if not values.is_empty(): _preview_road()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and not _attachment_drag.is_empty():
		var f = _attachment_footprint()
		var item := Attach.find(f,selected_attachment_id) if f!=null else {}
		if not item.is_empty():
			var values: Dictionary = attachment_gizmos.drag_value(_attachment_drag,f,event.position)
			if not values.is_empty():
				var previous := item.duplicate()
				item.merge(values,true)
				if not _sync_plan():
					item.merge(previous,true)
					_sync_plan()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and not _main_drag.is_empty():
		_drag_main(event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F:
			_reset_camera()
		elif event.keycode == KEY_DELETE:
			if menu.current == "road" and _road_selected_node >= 0:
				_delete_road_node()
			elif not selected_attachment_id.is_empty():
				_delete_selected_attachment()
			elif menu.current != "building":
				return
			elif not plan_editor.outline_focus.is_empty():
				plan_editor._edit_knot(true)
			else:
				_delete_selected()

func _over_ui(position: Vector2) -> bool:
	if left_panel.get_global_rect().has_point(position) or title_panel.get_global_rect().has_point(position):
		return true
	if plan_editor.get_global_rect().has_point(position):
		return true
	if right_panel != null and right_panel.get_global_rect().has_point(position):
		return true
	return false

func _on_gizmo_toggle(pressed: bool) -> void:
	if gizmos != null:
		gizmos.visible = pressed

# 手柄所在深度上 1 米对应的屏幕像素数，保证拖拽行程与手柄行程成比例。
func _meters_per_pixel(world_pos: Vector3) -> float:
	var a: Vector2 = camera.unproject_position(world_pos)
	var b: Vector2 = camera.unproject_position(world_pos + Vector3.UP)
	var dy := absf(b.y - a.y)
	return 1.0 / dy if dy > 0.001 else 0.01

func _drag_main(screen_position: Vector2) -> void:
	var value := gizmos.drag_value(_main_drag, screen_position)
	var bridge := plan.get_skybridge(_main_drag["bridge_id"])
	if bridge == null:
		return
	if _main_drag["kind"] != "handle" and value.is_empty():
		return
	match String(_main_drag["kind"]):
		"handle":
			# 起点锚定 + 屏幕纵向增量：只在上下方向响应，按手柄深度换算比例，横向移动无效、不跳变。
			var meta: Dictionary = _main_drag["meta"]
			var offset := _main_drag_start_offset
			offset.y = _main_drag_start_offset.y - (screen_position.y - _main_drag_start_screen.y) * _main_drag_ppm
			bridge.set_node_handle(int(meta["index"]), meta["handle"], offset)
			_sync_skybridges()
		"width":
			_on_bridge_section_changed(bridge.id, &"width", value["width"])
		"height":
			_on_bridge_section_changed(bridge.id, &"height", value["height"])
	plan_editor.set_plan(plan)
	if detail_plan_editor != null:
		detail_plan_editor.set_plan(plan)

func _finish_main_drag() -> void:
	var bridge_id: StringName = _main_drag["bridge_id"]
	var bridge := plan.get_skybridge(bridge_id)
	if bridge != null and not _main_drag_before.is_empty():
		var after := _bridge_snapshot(bridge)
		var action_name := "拖动贝塞尔手柄" if _main_drag["kind"] == "handle" else "调整廊桥截面"
		_register_bridge_action(action_name, bridge_id, _main_drag_before, after,
			&"main_drag_bridge:%s" % bridge_id)
		status_label.text = "手柄编辑已提交；交叉合并与错开已重新求解。"
	_main_drag = {}
	_main_drag_before = {}

func _update_camera() -> void:
	mount_editor.queue_redraw()
	if camera == null:
		return
	var offset := Vector3(
		cos(camera_pitch) * sin(camera_yaw),
		sin(camera_pitch),
		cos(camera_pitch) * cos(camera_yaw)
	) * camera_distance
	camera.position = camera_target + offset
	camera.look_at(camera_target, Vector3.UP)

func _toggle_terrain() -> void:
	var before := plan.terrain_slope
	var after := Vector2.ZERO if not before.is_zero_approx() else Vector2(0.14, 0.08)
	_set_terrain_slope(after)
	session.submit_terrain_action("切换斜坡地形", before, after)
	status_label.text = "已切换为水平地面。" if after.is_zero_approx() else "斜坡演示：移动建筑会自动更新标高、基础和廊桥连接。"

func _set_terrain_slope(value: Vector2) -> void:
	plan.terrain_slope = value
	_update_terrain()
	_sync_plan()

func _update_terrain() -> void:
	if ground == null:
		return
	var normal := Vector3(-plan.terrain_slope.x, 1.0, -plan.terrain_slope.y).normalized()
	ground.quaternion = Quaternion(Vector3.UP, normal)

func _reset_camera() -> void:
	if _plan_bounds().size.length()>23:
		_frame_plan()
		return
	camera_target = Vector3(0.8, 7.55, 1.0)
	camera_yaw = -0.28
	camera_pitch = 0.58
	camera_distance = 33.0
	_update_camera()

func _exit_tree() -> void:
	if is_instance_valid(undo_redo):
		undo_redo.dispose()
	undo_redo = null
	session = null

func _route_target() -> PCGBuildingFootprint:
	var target := plan.get_footprint(selected_id)
	if target and target.is_fused():
		for section in target.fused_sections:
			if section.id==selected_section_id:
				return section
		return null
	return target

func _templates():
	template_dialog.open(_route_target(),floor_tools.level if floor_tools.visible else -1)

func _edit_routes():
	var target := _route_target()
	if not target:
		status_label.text = "请先在平面图内点选建筑或融合来源分区。"
		return
	route_dialog.edit(target)

func _submit_template(id: StringName,spec: Dictionary):
	if _submit_routes(id,spec) and not floor_tools.visible and _interior_preview_id.is_empty():
		_toggle_interior_preview()

func _submit_routes(id: StringName,spec: Dictionary) -> bool:
	var target := plan.get_footprint(selected_id)
	if not target:
		return false
	if target.is_fused():
		for section in target.fused_sections:
			if section.id==id:
				target = section
				break
	if target.id!=id or target.is_fused():
		return false
	var before := _plan_snapshot()
	target.interior_design = spec.duplicate(true)
	if not _sync_plan():
		var problem := status_label.text
		session.restore(before)
		_sync_plan()
		status_label.text = problem
		return false
	_register_plan_action("编辑建筑用途与室内路线",before,_plan_snapshot())
	if not floor_tools.visible and _interior_preview_id.is_empty():
		status_label.text = "%s 室内布局已应用，可在内部结构侧视中查看。" % id
	return true

func _review_assets():
	_exit_interior_preview()
	var window := Review.new()
	window.editor = self
	add_child(window)
	window.popup_centered_clamped()

func set_art(field: String,next: Dictionary):
	if field not in ["bindings","briefs"] or plan.get(field)==next:
		return
	var after := session.snapshot()
	after[field] = next
	session.submit_plan_action("更新美术要求与绑定",session.snapshot(),after)

func _save_plan():
	if _pending_road(): return
	var err := Doc.save(plan,catalog,project_path)
	status_label.text = err if err!="" else "已保存  ·  "+ProjectSettings.globalize_path(project_path)

func _read_plan():
	if _pending_road(): return
	var result := Doc.read(catalog,project_path)
	if result.error!="":
		status_label.text = result.error
		return
	assets.scan()
	_replace_plan(result.plan,"读取方案")

func _can_reuse(cached:Node3D,f:PCGBuildingFootprint,next:PCGBuildingPlan,nearby:Array) -> bool:
	return cached!=null and (cached.get_meta("nearby","")==_nearby_key(nearby) or not generator.obstacles_changed(cached,f.id,nearby)) \
		and cached.get_meta("semantic_digest","")==PCGCanonicalSerializer.hash_document(next.facade_signature_for(f.id)) \
		and cached.get_meta("seed_source","")==next.seed_for(f) and cached.get_meta("wall_color")==f.wall_color

func _replace_plan(next: PCGBuildingPlan,label: String) -> bool:
	var problem := Doc.validate(next,catalog)
	if problem!="":
		status_label.text = problem
		return false
	# Verify actual mesh construction off-tree before changing the shared session.
	var nearby := _neighbors(next)
	var prepared := {}
	for f in next.footprints:
		var cached:Node3D = building_nodes.get(f.id)
		if _can_reuse(cached,f,next,nearby[f.id]):
			continue
		var result := generator.build_building(f,next.seed_for(f),catalog,nearby[f.id],
			next.facade_exclusions_for(f.id),next,next.connectors_for_building(f.id))
		if not result.errors.is_empty():
			status_label.text = String(f.id)+" · "+" / ".join(result.errors)
			for node in prepared.values(): node.free()
			return false
		result.root.set_meta("nearby",_nearby_key(nearby[f.id]))
		result.root.set_meta("seed_source",next.seed_for(f))
		result.root.set_meta("wall_color",f.wall_color)
		prepared[f.id] = result.root
	if floor_tools.visible:
		_set_editor_mode(PCGBuildingPlanEditor.InteractionMode.FOOTPRINT,"")
	_exit_interior_preview()
	var source := BuildingPlanSession.new(next,Callable())
	_verified_roots = prepared
	session.submit_plan_action(label,session.snapshot(),source.snapshot())
	for unused in _verified_roots.values(): unused.free()
	_verified_roots.clear()
	source.history.dispose()
	_frame_plan()
	var active := 0
	if not plan.bindings.is_empty():
		for root in building_nodes.values():
			active += assets.display(plan,root,catalog)
	status_label.text = "%s  ·  %d 栋  ·  %d 个显示绑定生效，%d 个待复核  ·  可撤销" % [label,plan.footprints.size(),active,plan.bindings.size()-active]
	return true

func _frame_plan():
	var bounds := _plan_bounds()
	var center := bounds.get_center()
	camera_target = Vector3(center.x,3.8,center.y)
	camera_distance = maxf(21,bounds.size.length()*1.5)
	camera.far = maxf(2000.,camera_distance*2.)
	camera_pitch = .86
	camera_yaw = -.32
	plan_editor.fit_to_content()
	_update_camera()

func _open_layout():
	var w := Window.new()
	w.size = Vector2i(1220,800)
	w.transient = true
	w.exclusive = true
	w.close_requested.connect(w.queue_free)
	add_child(w)
	var ui = load("res://scenes/district_draft.tscn").instantiate()
	if plan.site.has("lots"):
		ui.d.state = plan.site.duplicate(true)
	w.add_child(ui)
	ui.submitted.connect(func(next):
		var review := ConfirmationDialog.new()
		review.title = "以布置草案重建方案"
		review.dialog_text = "用草案的 %d 栋建筑替换当前 %d 栋及其廊桥、精修和绑定。\n可撤销。若只更新道路与设施，请选下方保留建筑。" % [next.footprints.size(),plan.footprints.size()]
		var keep := review.add_button("仅更新道路与设施",true,"site")
		keep.disabled = next.site.road.kind=="plan"
		review.custom_action.connect(func(_action):
			var updated := plan.duplicate(true) as PCGBuildingPlan
			updated.site = next.site
			if _road_conflict(updated):
				review.dialog_text = "道路与现有建筑相交或地面有坡度。请取消并调整道路。"
				return
			if _replace_plan(updated,"更新道路与设施"):
				w.queue_free())
		review.confirmed.connect(func():
			if _replace_plan(next,"载入布置草案"):
				w.queue_free()
			else:
				ui._note(status_label.text,true))
		w.add_child(review)
		review.popup_centered())
	w.popup_centered_clamped()

const Site = preload("res://scripts/district/site.gd")

func _road_conflict(doc: PCGBuildingPlan) -> bool:
	if not doc.terrain_slope.is_zero_approx():
		return true
	var road: Dictionary = doc.site.road
	for i in Site.STEPS:
		var t := float(i)/Site.STEPS
		var u := float(i+1)/Site.STEPS
		var h: float = road.width*.5+1.1
		var strip := PackedVector2Array([Site.point(road,t,h),Site.point(road,t,-h),Site.point(road,u,-h),Site.point(road,u,h)])
		for f in doc.footprints:
			if not Geometry2D.intersect_polygons(strip,f.polygon).is_empty():
				return true
	return false

func _sync_site():
	landscape.visible = not plan.site.is_empty() and plan.terrain_slope.is_zero_approx()
	ground.visible = not landscape.visible
	if ground.visible:
		var span := _plan_bounds()
		ground.mesh.size = Vector3(maxf(30,span.size.x+10),.2,maxf(30,span.size.y+10))
		ground.position = Vector3(span.get_center().x,plan.terrain_height_at(span.get_center())-.12,span.get_center().y)
		return
	if not infrastructure:
		infrastructure = preload("res://scripts/district/infrastructure.gd").new(preload("res://scripts/district/district_art.gd").new())
		infrastructure.styles = JSON.parse_string(FileAccess.get_file_as_string("res://assets/district/styles.json"))
	var doors := {}
	for root in building_nodes.values():
		for part in root.find_children("*","MeshInstance3D",true,false):
			if part.get_meta("component_role",-1) in [PCGBuildingComponentDefinition.Role.DOOR,PCGBuildingComponentDefinition.Role.DOUBLE_DOOR]:
				doors[part.get_instance_id()] = {"door":part.position}
	infrastructure.refresh(landscape,plan.site,doors)

func _map_import(entry := ""):
	var dlg := preload("res://scripts/map_import/map_panel.gd").new()
	add_child(dlg)
	dlg.open(self,entry)

func _open_mask():
	var picker := FileDialog.new()
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; 平面图"])
	picker.title = "选择浅底、深色实心建筑轮廓图"
	add_child(picker)
	picker.file_selected.connect(_preview_mask)
	picker.visibility_changed.connect(func():
		if not picker.visible: picker.queue_free())
	picker.popup_centered_ratio(.72)

func _preview_mask(path: String):
	var dlg := ConfirmationDialog.new()
	dlg.title = "校准图宽并确认轮廓  ·  替换当前方案，可撤销"
	var box := VBoxContainer.new()
	dlg.add_child(box)
	var trace := preload("res://scripts/district/plan_trace.gd").new()
	trace.polygon_mode = true
	box.add_child(trace)
	var issue := trace.load_image(path)
	if issue!="":
		status_label.text = issue
		dlg.free()
		return
	var width := _spin_row(box,"全图宽度（米）",1,500,.1)
	width.value = 80
	var hint := Label.new()
	box.add_child(hint)
	var update := func():
		hint.text = "识别 %d 栋  ·  右键排除，拖框补画。确认后可拖动顶点、切分或融合。" % trace.boxes.size()
		dlg.get_ok_button().disabled = trace.boxes.is_empty()
	trace.changed.connect(update)
	update.call()
	dlg.confirmed.connect(func(): _replace_plan(trace.to_plan(width.value),"导入平面轮廓"))
	add_child(dlg)
	dlg.visibility_changed.connect(func():
		if not dlg.visible: dlg.queue_free())
	dlg.popup_centered(Vector2i(850,590))

func _open_sample(proposal := {}):
	if not plan.get_footprint(selected_id):
		status_label.text = "请先选择作为样本的建筑"
		return
	var window := preload("res://scripts/building/sample_layout.gd").new()
	window.editor = self
	window.proposal = proposal
	add_child(window)
	window.popup_centered_clamped(Vector2i(940,565))

func _review_layout():
	var layout = preload("res://scripts/building/sample_layout.gd")
	if not FileAccess.file_exists(layout.OFFER):
		status_label.text = "尚无沿路布置提案。先保存方案，再请 AI 使用 building_layout 提交。"
		return
	var proposal: Variant = JSON.parse_string(FileAccess.get_file_as_string(layout.OFFER))
	var error: String = layout.validate_offer(plan,proposal)
	if error!="":
		status_label.text = error
		return
	_select_footprint(proposal.sample)
	_open_sample(proposal)

func _set_attachment_visibility(building: Node3D, enabled: bool) -> void:
	for group in building.find_children("StandardComponents","Node3D",true,false):
		var manual := group.get_children().any(func(c): return c.has_meta("mount_index"))
		group.visible = enabled or manual
		if manual:
			for child in group.get_children():
				if not child.has_meta("mount_index") and not child.get_meta("occluded_by_passage",false):
					child.visible = enabled

func _show_attachments(enabled: bool) -> void:
	var total := 0
	for building in building_nodes.values():
		_set_attachment_visibility(building,enabled)
		total += int(building.get_meta("component_count",0))
	_update_hangar_status()
	attachment_button.text = "显示自动组件  ✓" if enabled else "显示自动组件  ○"
	status_label.text = ("显示" if enabled else "暂时隐藏")+" %d 个自动附着组件  ·  门窗、阳台、晾衣、女儿墙与屋顶构件  ·  平面和洞口保持不变" % total

func _open_surface() -> void:
	if not is_instance_valid(surface_window):
		surface_window = Window.new()
		surface_window.hide()
		surface_window.force_native = true
		surface_window.own_world_3d = true
		surface_window.title = "表面组件  ·  PCG Pipeline"
		surface_window.size = Vector2i(1280,820)
		surface_window.close_requested.connect(surface_window.hide)
		add_child(surface_window)
		var tool = load("res://scenes/main.tscn").instantiate()
		tool.return_to_building = surface_window.hide
		surface_window.add_child(tool)
	surface_window.show()
	surface_window.grab_focus()

func _open_pipes() -> void:
	if pipe_pid>0 and OS.is_process_running(pipe_pid):
		status_label.text = "PipeWeaver 已打开，请切到管道组件窗口。"
		return
	var path := ProjectSettings.globalize_path("res://PipeWeaver")
	if not FileAccess.file_exists(path.path_join("project.godot")):
		status_label.text = "缺少 PipeWeaver 工程，请检查仓库是否完整。"
		return
	if OS.get_name() in ["macOS","Linux"]:
		var launcher := ProjectSettings.globalize_path("res://tools/launch_workbench.sh")
		pipe_pid = OS.create_process("/usr/bin/env",["GODOT_BIN="+OS.get_executable_path(),"/bin/bash",launcher,"pipe"])
	else:
		pipe_pid = OS.create_process(OS.get_executable_path(),["--path",path])
	status_label.text = "已启动独立 PipeWeaver 工程。可在管道窗口绘制、编辑和固化路径。" if pipe_pid>0 else "无法启动 PipeWeaver，请用 Godot 打开其 project.godot。"
