extends RefCounted
const Ops = preload("res://scripts/building/footprint_geometry_ops.gd")

# Sweep along the courtyard's first edge. Each band cuts the hole open,
# so a nested Clipper path can never become a solid slab.
static func divide(f:PCGBuildingFootprint,hole:PackedVector2Array) -> bool:
	return divide_all(f,[hole])

static func divide_all(f:PCGBuildingFootprint,holes:Array) -> bool:
	if holes.is_empty() or holes[0].size()<3:
		return false
	# First keep the existing wing boundaries. A slightly rotated yard may
	# leave a tiny spike at a tangent cut. Try cutting through its interior.
	var angle := (Vector2(holes[0][1])-Vector2(holes[0][0])).angle()
	if _divide_bands(f,holes,angle,false): return true
	for axis in [angle,angle+PI*.5,0.,PI*.5]:
		if _divide_bands(f,holes,axis,true): return true
	return false

static func _divide_bands(f:PCGBuildingFootprint,holes:Array,angle:float,middle:bool) -> bool:
	var outer := f.normalized_polygon()
	var frame := Transform2D(angle,holes[0][0])
	var local := frame.affine_inverse()*outer
	var bounds := Ops.polygon_bounds(local).grow(1.)
	var heights := [bounds.position.y,bounds.end.y]
	var yards := []
	var expected := PCGBuildingFootprint.signed_area(outer)
	for hole in holes:
		if hole.size()<3 or not Geometry2D.clip_polygons(hole,outer).is_empty():
			return false
		var yard:PackedVector2Array = frame.affine_inverse()*hole
		for previous in yards:
			if not Geometry2D.intersect_polygons(yard,previous).is_empty():
				return false
		yards.append(yard)
		expected -= absf(PCGBuildingFootprint.signed_area(hole))
		var opening := Ops.polygon_bounds(yard)
		for y in [opening.get_center().y] if middle else [opening.position.y,opening.end.y]:
			if not heights.has(y): heights.append(y)
	heights.sort()
	var pieces := []
	var area := 0.
	for i in heights.size()-1:
		var left := bounds.position.x
		var right := bounds.end.x
		var top:float = heights[i]
		var bottom:float = heights[i+1]
		if bottom-top<.0001: continue
		var band := PackedVector2Array([Vector2(left,top),Vector2(right,top),Vector2(right,bottom),Vector2(left,bottom)])
		var strips:Array = Geometry2D.intersect_polygons(local,band)
		for yard in yards:
			var next := []
			for strip in strips: next.append_array(Geometry2D.clip_polygons(strip,yard))
			strips = next
		for part in strips:
			if absf(PCGBuildingFootprint.signed_area(part))<.001: continue
			var wing := f.duplicate(true) as PCGBuildingFootprint
			wing.id = "%s_w%d" % [f.id,pieces.size()+1]
			wing.polygon = frame*part
			wing.polygon = wing.normalized_polygon()
			if not wing.validation_errors().is_empty() or Ops.wall_rooms(wing.polygon,PCGBuildingInteriorGenerator.WALL_THICKNESS).is_empty(): return false
			pieces.append(wing)
			area += PCGBuildingFootprint.signed_area(wing.polygon)
	if pieces.size()<2 or absf(area-expected)>maxf(.01,expected*.0001): return false
	f.fused_sections = pieces
	f.fused_floor_offsets.resize(pieces.size())
	return true

# Grow a connected exterior independent of the order of the wings. Recompute
# the remaining voids by subtraction, since merging a shell alone fills them.
static func outline(wings:Array,expected:int) -> PackedVector2Array:
	if wings.size()<2: return PackedVector2Array()
	var shell:PackedVector2Array = wings[0].normalized_polygon()
	var todo := wings.slice(1)
	while not todo.is_empty():
		var found := false
		for wing in todo:
			var merged := Geometry2D.merge_polygons(shell,wing.normalized_polygon())
			var exterior := merged.filter(func(r): return not Geometry2D.is_polygon_clockwise(r))
			if exterior.size()!=1: continue
			shell = exterior[0]
			todo.erase(wing)
			found = true
			break
		if not found: return PackedVector2Array()
	var gaps := [shell]
	for wing in wings:
		var remaining := []
		for gap in gaps:
			remaining.append_array(Geometry2D.clip_polygons(gap,wing.normalized_polygon()))
		gaps = remaining
	if gaps.size()!=expected: return PackedVector2Array()
	return shell

# Detach and rejoin the same sections without regenerating their manual data.
# Convert each bridge attachment to a local edge, then back by position.
static func wing_shapes(wings:Array) -> Array:
	var result := []
	for wing in wings:
		result.append(PCGEditCommand.normalize_value(Array(wing.normalized_polygon())))
	return result

static func convert_wings(plan,id:StringName) -> Dictionary:
	const Doc = preload("res://scripts/building/plan_document.gd")
	var next = plan.duplicate(true)
	var d:Dictionary = next.map_data
	var sources:Dictionary = d.get("sources",{})
	var parent_id := String(id)
	var item = next.get_footprint(id)
	if not item: return {"error":"先选择内院建筑或其楼翼"}
	if item.is_fused():
		var record:Dictionary = sources.get(parent_id,{})
		if record.get("geometry",[]).size()<2: return {"error":"请选择地图内院建筑"}
		var ids := []
		for wing in item.fused_sections:
			if next.get_footprint(wing.id): return {"error":"楼翼编号冲突"}
			ids.append(String(wing.id))
		for port in next.connectors_for_building(id):
			var moved := false
			for wing in item.fused_sections:
				var local = port.on_wing(item,wing)
				if local:
					port.building_id = wing.id
					port.edge_index = local.edge_index
					port.edge_t = local.edge_t
					moved = true
					break
			if not moved: return {"error":"廊桥端点无法映射，保留整栋"}
		# Preserve parent-specific metadata even across a save while detached.
		# The live wings (not copies of their old designs) remain authoritative.
		var parent_data := Doc.encode(item)
		parent_data.fused_sections = []
		record.parent_data = parent_data
		record.wing_shapes = wing_shapes(item.fused_sections)
		record.detached = ids
		var start:int = next.footprints.find(item)
		next.footprints.remove_at(start)
		for i in item.fused_sections.size(): next.footprints.insert(start+i,item.fused_sections[i])
		return {"error":"","plan":next,"id":item.fused_sections[0].id}
	for key in sources:
		var record:Dictionary = sources[key]
		if not String(id) in record.get("detached",[]): continue
		if next.get_footprint(key): return {"error":"整栋编号冲突"}
		var wings := []
		for name in record.detached:
			var wing = next.get_footprint(name)
			if not wing or wing.is_fused(): return {"error":"缺少原始楼翼，保留分翼"}
			wings.append(wing)
		var shell := outline(wings,record.geometry.size()-1)
		if shell.is_empty(): return {"error":"楼翼断开或院界改变，保留分翼"}
		var parent := PCGBuildingFootprint.new()
		if record.has("parent_data"):
			if not Doc.decode(record.parent_data,parent) or parent.is_fused() or String(parent.id)!=key:
				return {"error":"内院整栋记录损坏，保留分翼"}
			# Union can change the starting edge and discard collinear edit nodes.
			if record.get("wing_shapes",[])==wing_shapes(wings):
				shell = parent.normalized_polygon()
		parent.id = key
		parent.polygon = shell
		parent.fused_sections = wings
		parent.fused_floor_offsets.resize(wings.size())
		var keep_offsets := parent.fused_floor_offsets.size()==wings.size() and record.has("parent_data")
		for i in wings.size():
			if wings[i].floors+parent.fused_floor_offsets[i]!=parent.floors:
				keep_offsets = false
		if not keep_offsets: reindex(parent)
		for wing in wings:
			for port in next.connectors_for_building(wing.id):
				var world:Vector3 = port.anchor(wing).position
				var point := Vector2(world.x,world.z)
				var found := false
				for i in shell.size():
					var a := shell[i]
					var b := shell[(i+1)%shell.size()]
					if Geometry2D.get_closest_point_to_segment(point,a,b).distance_to(point)>.001: continue
					port.edge_index = i
					port.edge_t = point.distance_to(a)/a.distance_to(b)
					port.building_id = parent.id
					found = port.on_wing(parent,wing)!=null
					break
				if not found: return {"error":"廊桥端点不在整栋外墙，保留分翼"}
		var start:int = next.footprints.find(wings[0])
		for wing in wings: next.footprints.erase(wing)
		next.footprints.insert(mini(start,next.footprints.size()),parent)
		record.erase("detached")
		record.erase("wing_shapes")
		record.erase("parent_data")
		return {"error":"","plan":next,"id":parent.id}
	return {"error":"请选择已拆分的内院楼翼"}

static func toggle(ui):
	var result := convert_wings(ui.plan,ui.selected_id)
	if result.error!="":
		ui.status_label.text = result.error
	elif ui._replace_plan(result.plan,"内院整栋与楼翼转换"):
		ui._select_footprint(result.id)

static func reindex(f:PCGBuildingFootprint):
	var lowest := 64
	f.floors = 1
	for wing in f.fused_sections:
		f.floors = maxi(f.floors,wing.floors)
		lowest = mini(lowest,wing.floors)
	f.fused_uniform_floors = false
	f.fused_min_floors = f.floors-lowest+1
	for i in f.fused_sections.size():
		f.fused_floor_offsets[i] = f.floors-f.fused_sections[i].floors

static func edit(ui):
	var f = ui.plan.get_footprint(ui.selected_id)
	if not f or not f.is_fused():
		ui.status_label.text = "请先选择带内院或已融合的建筑"
		return
	var dlg := ConfirmationDialog.new()
	dlg.title = "分翼编辑  ·  保留整栋连接"
	dlg.dialog_hide_on_ok = false
	var box := VBoxContainer.new()
	dlg.add_child(box)
	var wings := OptionButton.new()
	box.add_child(wings)
	for wing in f.fused_sections:
		wings.add_item(String(wing.id))
		if wing.id==ui.selected_section_id:
			wings.select(wings.item_count-1)
	var floors = ui._spin_row(box,"楼层数",1,64,1)
	var elevation = ui._spin_row(box,"层高（米）",2,24,.05)
	var info := Label.new()
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(info)
	var update := func(i):
		var wing = f.fused_sections[i]
		floors.value = wing.floors
		elevation.value = wing.floor_height
		info.text = "按分翼独立调整，关闭窗口返回整栋编辑"
	wings.item_selected.connect(update)
	update.call(wings.selected)
	var pending := {}
	var confirm := dlg.get_ok_button()
	confirm.text = "检查连接"
	dlg.confirmed.connect(func():
		var fingerprint := [wings.selected,floors.value,elevation.value]
		if pending.get("fingerprint")==fingerprint:
			if ui._replace_plan(pending.plan,"调整楼翼"):
				dlg.hide()
			else:
				info.text = ui.status_label.text
			return
		var next = ui.plan.duplicate(true)
		var owner = next.get_footprint(f.id)
		var wing = owner.fused_sections[wings.selected]
		wing.floors = int(floors.value)
		wing.floor_height = elevation.value
		reindex(owner)
		var errors = owner.validation_errors()
		if not errors.is_empty():
			info.text = " / ".join(errors)
			return
		var built = ui.generator.build_building(owner,next.seed_for(owner),ui.catalog,next.footprints,[],next,next.connectors_for_building(owner.id))
		if not built.errors.is_empty():
			info.text = " / ".join(built.errors)
			return
		var inside = built.root.get_node("InteriorStructure")
		var messages = inside.get_meta("route_warnings")
		var count = inside.get_meta("floor_connection_count")
		built.root.free()
		if not messages.is_empty():
			info.text = "保留原方案 · "+" / ".join(messages)
			return
		pending.plan = next
		pending.fingerprint = fingerprint
		info.text = "预览 · %d 层，层高 %.2f 米，错层梯 %d 处" % [wing.floors,wing.floor_height,count]
		confirm.text = "确认调整")
	ui.add_child(dlg)
	dlg.visibility_changed.connect(func():
		if not dlg.visible: dlg.queue_free())
	dlg.popup_centered(Vector2i(440,270))
