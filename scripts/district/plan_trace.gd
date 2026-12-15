extends Control

signal changed
var polygon_mode := false
var contours: Array[PackedVector2Array] = []
var source: Image
var texture: ImageTexture
var boxes: Array[Rect2] = []
var start := Vector2.ZERO
var end := Vector2.ZERO
var dragging := false

func _ready():
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	custom_minimum_size = Vector2(600,335)
	size_flags_vertical = SIZE_EXPAND_FILL

func load_image(path: String) -> String:
	var img := Image.load_from_file(path)
	if img==null or img.is_empty():
		return "无法读取图像"
	if maxi(img.get_width(),img.get_height())>1300:
		var scale_factor := 1300.0/maxi(img.get_width(),img.get_height())
		img.resize(maxi(1,roundi(img.get_width()*scale_factor)),maxi(1,roundi(img.get_height()*scale_factor)))
	source = img
	texture = ImageTexture.create_from_image(img)
	recognize()
	return ""

func recognize():
	if not source:
		return
	# Orthographic dark building masks on light paper. Reject thin or hollow
	# linework rather than guessing wall boundaries from labels and dimensions.
	var bits := BitMap.new()
	var sz := source.get_size()
	bits.create(sz)
	for y in sz.y:
		for x in sz.x:
			var pixel := source.get_pixel(x,y)
			if pixel.a>.5 and pixel.get_luminance()<.45:
				bits.set_bit(x,y,true)
	boxes.clear()
	contours.clear()
	for contour in bits.opaque_to_polygons(Rect2i(Vector2i.ZERO,sz),1.0):
		var rect := Rect2(contour[0],Vector2.ZERO)
		for pt in contour:
			rect = rect.expand(pt)
		if rect.size.x<sz.x*.035 or rect.size.y<sz.x*.035 or rect.get_area()>sz.x*sz.y*.55:
			continue
		if polygon_mode:
			var area := absf(PCGBuildingFootprint.signed_area(contour))
			if area<rect.get_area()*.23:
				continue
			var inside := 0
			var ink := 0
			for x in 15:
				for y in 15:
					var q := rect.position+rect.size*Vector2((x+.5)/15,(y+.5)/15)
					if Geometry2D.is_point_in_polygon(q,contour):
						inside += 1
						ink += int(bits.get_bitv(Vector2i(q)))
			if inside>0 and ink>=inside*.85:
				boxes.append(rect)
				contours.append(contour)
			continue
		var filled := 0
		for x in 10:
			for y in 10:
				var p := rect.position+rect.size*Vector2((x+.5)/10,(y+.5)/10)
				filled += int(bits.get_bitv(Vector2i(p)))
		if filled>=86:
			boxes.append(rect)
	if not polygon_mode:
		boxes.sort_custom(func(a,b): return a.position.y<b.position.y if a.position.y!=b.position.y else a.position.x<b.position.x)
	changed.emit()
	queue_redraw()

func islands(width_m: float) -> Array:
	var result := []
	var factor := width_m*1000.0/source.get_width()
	for r in boxes:
		var pos: Vector2 = (r.position-Vector2(source.get_size())*.5)*factor
		result.append([roundi(pos.x),roundi(pos.y),roundi(r.size.x*factor),roundi(r.size.y*factor)])
	return result

func sheet() -> Rect2:
	var dim := Vector2(source.get_size())
	var display := dim*minf(size.x/dim.x,size.y/dim.y)
	return Rect2((size-display)*.5,display)

func _draw():
	if not texture:
		return
	var frame := sheet()
	draw_texture_rect(texture,frame,false)
	var scale_factor := frame.size.x/source.get_width()
	for i in boxes.size():
		var rect := Rect2(frame.position+boxes[i].position*scale_factor,boxes[i].size*scale_factor)
		if polygon_mode:
			var path := PackedVector2Array()
			for p in contours[i]:
				path.append(frame.position+p*scale_factor)
			draw_colored_polygon(path,Color("3cd7bc60"))
			path.append(path[0])
			draw_polyline(path,Color("18c6ab"),2)
		else:
			draw_rect(rect,Color("3cd7bc60"))
			draw_rect(rect,Color("18c6ab"),false,2)
		draw_string(ThemeDB.fallback_font,rect.position+Vector2(4,17),str(i+1),HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("ffd09c"))
	if dragging:
		draw_rect(Rect2(start,end-start).abs(),Color("f69557"),false,2)

func _gui_input(event):
	if not source:
		return
	var frame := sheet()
	var scale_factor := frame.size.x/source.get_width()
	if event is InputEventMouseMotion and dragging:
		end = event.position.clamp(frame.position,frame.end)
		queue_redraw()
	if event is InputEventMouseButton:
		if event.pressed and frame.has_point(event.position):
			if event.button_index==MOUSE_BUTTON_LEFT:
				start = event.position
				end = start
				dragging = true
			elif event.button_index==MOUSE_BUTTON_RIGHT:
				for i in range(boxes.size()-1,-1,-1):
					if boxes[i].has_point((event.position-frame.position)/scale_factor):
						if polygon_mode:
							if not Geometry2D.is_point_in_polygon((event.position-frame.position)/scale_factor,contours[i]):
								continue
							contours.remove_at(i)
						boxes.remove_at(i)
						break
		elif dragging and event.button_index==MOUSE_BUTTON_LEFT:
			dragging = false
			var rect := Rect2(start-frame.position,end-start).abs()
			if rect.size.x>7 and rect.size.y>7:
				var r := Rect2(rect.position/scale_factor,rect.size/scale_factor)
				boxes.append(r)
				if polygon_mode:
					contours.append(PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)]))
		changed.emit()
		queue_redraw()

func to_plan(width_m: float) -> PCGBuildingPlan:
	var plan := PCGBuildingPlan.new()
	for points in contours:
		var f := PCGBuildingFootprint.new()
		f.id = "island_%03d" % (plan.footprints.size()+1)
		for p in points:
			f.polygon.append((p-Vector2(source.get_size())*.5)*(width_m/source.get_width()))
		f.polygon = f.normalized_polygon()
		plan.footprints.append(f)
	return plan
