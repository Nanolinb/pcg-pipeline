extends RefCounted
const Ops = preload("res://scripts/building/footprint_geometry_ops.gd")

# Sweep along the courtyard's first edge. Each band cuts the hole open,
# so a nested Clipper path can never become a solid slab.
static func divide(f:PCGBuildingFootprint,hole:PackedVector2Array) -> bool:
	var outer := f.normalized_polygon()
	if hole.size()<3 or not Geometry2D.clip_polygons(hole,outer).is_empty():
		return false
	var frame := Transform2D((hole[1]-hole[0]).angle(),hole[0])
	var local := frame.affine_inverse()*outer
	var yard := frame.affine_inverse()*hole
	var bounds := Ops.polygon_bounds(local).grow(1.)
	var opening := Ops.polygon_bounds(yard)
	var heights := [bounds.position.y,opening.position.y,opening.end.y,bounds.end.y]
	var pieces := []
	var area := 0.
	for i in 3:
		var left := bounds.position.x
		var right := bounds.end.x
		var top:float = heights[i]
		var bottom:float = heights[i+1]
		var band := PackedVector2Array([Vector2(left,top),Vector2(right,top),Vector2(right,bottom),Vector2(left,bottom)])
		for strip in Geometry2D.intersect_polygons(local,band):
			for part in Geometry2D.clip_polygons(strip,yard):
				if absf(PCGBuildingFootprint.signed_area(part))<.001:
					continue
				var wing := f.duplicate(true) as PCGBuildingFootprint
				wing.id = "%s_w%d" % [f.id,pieces.size()+1]
				wing.polygon = frame*part
				wing.polygon = wing.normalized_polygon()
				if not wing.validation_errors().is_empty():
					return false
				pieces.append(wing)
				area += PCGBuildingFootprint.signed_area(wing.polygon)
	var expected := PCGBuildingFootprint.signed_area(outer)-absf(PCGBuildingFootprint.signed_area(hole))
	if pieces.size()<2 or absf(area-expected)>maxf(.01,expected*.0001):
		return false
	f.fused_sections = pieces
	f.fused_floor_offsets.resize(pieces.size())
	return true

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
