extends RefCounted
var roads := []
var blocks := []
var trace := PackedVector2Array()
var tool := OptionButton.new()
var start := Vector2.ZERO
var marking := false
var active := false
var panel
var areas := []

func setup(host):
	panel = host
	for text in ["逐栋选择","矩形框选","多边形 · 双击结束","连续点选道路街区","裁切到矩形","画出生长区","画出禁建区"]:
		tool.add_item(text)
	panel.sidebar.add_child(tool)
	tool.item_selected.connect(func(_index): clear_trace())
	panel.button("重置范围与裁切",func(): panel.load_data(panel.raw,panel.filename.text,panel.photo.visible))

func clear_trace():
	trace.clear()
	marking = false
	panel.preview.queue_redraw()

func reset(data):
	blocks.clear()
	roads.clear()
	areas.clear()
	active = false
	clear_trace()
	tool.select(0)
	if not data is Dictionary or not data.get("blocks") is Array:
		return
	var lines = data.get("roads",[])
	if lines is Array and (panel.src.local or not panel.src.origin.is_empty()):
		for line in lines:
			if not line is Array or line.size()<2: continue
			var segment := PackedVector2Array()
			for point in line:
				if not panel.src.pair(point):
					segment.clear()
					break
				segment.append(panel.src.project(point))
			if segment.size()>1:
				roads.append(segment)
				panel.src.road_bands.append_array(Geometry2D.offset_polyline(segment,3.5,Geometry2D.JOIN_ROUND,Geometry2D.END_ROUND))
	for ring in data.blocks:
		if not ring is Array or ring.size()<3:
			continue
		var poly := PackedVector2Array()
		for p in ring:
			if not panel.src.pair(p) or (not panel.src.local and panel.src.origin.is_empty()):
				poly.clear()
				break
			poly.append(panel.src.project(p))
		if poly.size()>=3:
			blocks.append(poly)

func apply_region(poly:PackedVector2Array,subtract:bool,clip:bool):
	if Geometry2D.triangulate_polygon(poly).is_empty():
		panel.notice.text = "选区无效，请重新圈选"
		return
	var rejected := 0
	var clipped := 0
	var extra := []
	for row in panel.src.rows:
		if not active and not subtract and not clip:
			row.selected = false
		var pieces := Geometry2D.intersect_polygons(row.poly,poly)
		if pieces.is_empty():
			continue
		if clip:
			if not row.selected:
				continue
			if panel.ui.plan.map_data.get("sources",{}).has("map_"+row.key.sha256_text().left(16)) or row.get("estimate",false):
				rejected += 1
				continue
			var candidates := clip_row(row,pieces)
			if candidates.is_empty():
				rejected += 1
				continue
			row.merge(candidates[0],true)
			extra.append_array(candidates.slice(1))
			clipped += 1
		else:
			row.selected = not subtract
	panel.src.rows.append_array(extra)
	if not clip:
		active = true
	areas.append([poly,subtract])
	panel.refresh()
	if clip:
		panel.issues.text = "裁切 %d 栋 · 保留复杂或已编辑轮廓 %d 栋\n" % [clipped,rejected]+panel.issues.text

# A partial courtyard becomes a notch. Disconnected outputs stay separate.
# Validate the complete set before replacing any part of the original row.
func clip_row(row:Dictionary,pieces:Array) -> Array:
	var shapes := []
	for part in pieces:
		var todo := [part]
		for hole in row.holes:
			var remaining := []
			for shape in todo:
				if Geometry2D.clip_polygons(hole,shape).is_empty():
					remaining.append(shape)
				else:
					remaining.append_array(Geometry2D.clip_polygons(shape,hole))
			todo = remaining
		shapes.append_array(todo)
	shapes.sort_custom(func(a,b):return a[0].x<b[0].x if a[0].x!=b[0].x else a[0].y<b[0].y)
	var result := []
	for shape in shapes:
		var candidate:Dictionary = row.duplicate(true)
		candidate.poly = shape
		candidate.holes = row.holes.filter(func(hole):return Geometry2D.clip_polygons(hole,shape).is_empty())
		candidate.props = candidate.props.duplicate(true)
		candidate.props.pcg_clipped_from = row.key
		candidate.props.pcg_original_rings = row.rings
		if not result.is_empty():
			candidate.key += "/part"+str(result.size()+1)
			candidate.label += " · "+str(result.size()+1)
		var f = panel.src.footprint(candidate,panel.sample.selected)
		if not f or not f.validation_errors().is_empty(): return []
		for wing in f.fused_sections if f.is_fused() else [f]:
			if not panel.src.shell_fits(wing): return []
		candidate.poly = f.normalized_polygon()
		result.append(candidate)
	return result

func input(event) -> bool:
	if tool.selected==0 or (panel.src.rows.is_empty() and panel.src.zones.is_empty()):
		return false
	if not event is InputEventMouseButton and not event is InputEventMouseMotion:
		return false
	var point:Vector2 = (event.position-panel.offset)/panel.factor
	if event is InputEventMouseMotion:
		if marking:
			trace = rect(point)
			panel.preview.queue_redraw()
		return marking
	if event.button_index!=MOUSE_BUTTON_LEFT:
		return false
	if tool.selected in [1,4,5,6]:
		if event.pressed:
			start = point
			marking = true
		elif marking:
			if tool.selected>=5:
				var shape := rect(point)
				if tool.selected==5:
					panel.src.zones.append(shape)
					panel.src.manual_zones.append(shape)
				else:
					panel.src.excluded.append(shape)
				areas.append([shape,tool.selected==6])
				panel.grow(true)
			else:
				apply_region(rect(point),event.shift_pressed,tool.selected==4)
			clear_trace()
	elif event.pressed and tool.selected==2:
		if trace.is_empty() or point.distance_to(trace[-1])>.01:
			trace.append(point)
		if event.double_click and trace.size()>=3:
			apply_region(trace,event.shift_pressed,false)
			clear_trace()
	elif event.pressed:
		for block in blocks:
			if Geometry2D.is_point_in_polygon(point,block):
				apply_region(block,event.shift_pressed,false)
				return true
		panel.notice.text = "未找到闭合地面道路，请改用多边形"
	panel.preview.queue_redraw()
	return true

func rect(end:Vector2) -> PackedVector2Array:
	return PackedVector2Array([start,Vector2(end.x,start.y),end,Vector2(start.x,end.y)])

func draw(canvas,transform:Transform2D):
	for road in roads:
		canvas.draw_polyline(transform*road,Color("788daaa0"),1.5,true)
	if tool.selected==3:
		for poly in blocks:
			canvas.draw_polyline(transform*poly,Color("7297b5"),2,true)
	for item in areas:
		var line:PackedVector2Array = item[0].duplicate()
		line.append(line[0])
		canvas.draw_polyline(transform*line,Color("ef9867" if item[1] else "ecce78"),2,true)
	if trace.size()>1:
		canvas.draw_polyline(transform*trace,Color.WHITE,2,true)
