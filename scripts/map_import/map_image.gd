extends VBoxContainer
const Ops = preload("res://scripts/building/footprint_geometry_ops.gd")
const DRAFT = "user://map-image.json"
var host
var texture:ImageTexture
var source:Image
var path := ""
var transform := Transform2D.IDENTITY
var contours := []
var voids := []
var width := SpinBox.new()
var distance := SpinBox.new()
var cutoff := SpinBox.new()
var note := Label.new()
var points := PackedVector2Array()
var gesture := ""
var labels := []
var pid := -1
var output := ""

func setup(panel):
	host = panel
	for entry in [["灰度阈值",cutoff,1,254,150],["全图宽 m",width,.1,5000,80],["参照长 m",distance,.1,5000,10]]:
		var row := HBoxContainer.new()
		add_child(row)
		var label := Label.new()
		label.text = entry[0]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var control:SpinBox = entry[1]
		control.min_value = entry[2]
		control.max_value = entry[3]
		control.value = entry[4]
		control.step = .1
		row.add_child(control)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(note)
	for item in [["重新识别并估算",recognize],["使用目标图宽",set_width],["点图上两点 · 输入参照长后使用",measure],["两点对齐已有地图",align],["本机识别楼层标注",ocr],["保存二维草稿",save_draft]]:
		var b := Button.new()
		b.text = item[0]
		b.pressed.connect(item[1])
		add_child(b)
	set_process(false)
	hide()

func load_photo(file:String):
	var img := Image.load_from_file(file)
	if img==null or img.is_empty():
		host.notice.text = "无法读取图片"
		return
	reset()
	path = file
	source = img
	texture = ImageTexture.create_from_image(img)
	show()
	recognize()

func reset():
	hide()
	texture = null
	points.clear()
	labels.clear()
	gesture = ""
	if pid>0 and OS.is_process_running(pid):
		OS.kill(pid)
	pid = -1
	set_process(false)

func _exit_tree():
	reset()

func recognize():
	contours.clear()
	voids.clear()
	var sizes := []
	var img := source.duplicate() as Image
	var k := minf(1,2000./maxi(img.get_width(),img.get_height()))
	if k<1:
		img.resize(maxi(1,roundi(k*img.get_width())),maxi(1,roundi(k*img.get_height())))
	var bits := BitMap.new()
	bits.create(img.get_size())
	for y in img.get_height():
		for x in img.get_width():
			var pixel := img.get_pixel(x,y)
			if pixel.a>.4 and pixel.get_luminance()*255<cutoff.value:
				bits.set_bit(x,y,true)
	for shape in bits.opaque_to_polygons(Rect2i(Vector2i.ZERO,img.get_size()),1.2):
		var rect := Ops.polygon_bounds(shape)
		if minf(rect.size.x,rect.size.y)<7 or rect.get_area()>.92*img.get_width()*img.get_height():
			continue
		if absf(PCGBuildingFootprint.signed_area(shape))<.24*rect.get_area():
			continue
		sizes.append(minf(rect.size.x,rect.size.y)/k)
		contours.append(Transform2D.IDENTITY.scaled(Vector2.ONE/k)*shape)
	var inverse := BitMap.new()
	inverse.create(img.get_size())
	for y in img.get_height():
		for x in img.get_width():
			inverse.set_bit(x,y,not bits.get_bit(x,y))
	for ring in inverse.opaque_to_polygons(Rect2i(Vector2i.ZERO,img.get_size()),1.2):
		var rect := Ops.polygon_bounds(ring)
		if minf(rect.size.x,rect.size.y)>12 and rect.position.x>0 and rect.position.y>0 and rect.end.x<img.get_width() and rect.end.y<img.get_height():
			voids.append(Transform2D.IDENTITY.scaled(Vector2.ONE/k)*ring)
	sizes.sort()
	if sizes.is_empty():
		note.text = "未提取到轮廓，请调整灰度阈值"
		host.load_data({"type":"FeatureCollection","features":[]},path.get_file(),true)
		return
	width.value = clampf(12.*source.get_width()/sizes[sizes.size()/2],.1,5000.)
	set_width()
	note.text = "低可信估算 · 假设建筑短边中位数 12 米，请校准"
	auto_align()

func set_width():
	var k := width.value/source.get_width()
	transform = Transform2D(Vector2(k,0),Vector2(0,k),-Vector2(source.get_size())*k*.5)
	note.text = "按全图目标宽度定标"
	rebuild()

static func between(a:Vector2,b:Vector2,c:Vector2,d:Vector2) -> Transform2D:
	var basis := Transform2D((b-a).angle_to(d-c),Vector2.ZERO).scaled(Vector2.ONE*c.distance_to(d)/a.distance_to(b))
	basis.origin = c-basis*a
	return basis

func auto_align():
	# Compare centroid constellations. Require a unique high-vote match.
	var old := PackedVector2Array()
	var fresh := PackedVector2Array()
	for f in host.ui.plan.footprints:
		old.append(Ops.polygon_bounds(f.normalized_polygon()).get_center())
	for shape in contours:
		fresh.append(Ops.polygon_bounds(shape).get_center())
	if mini(old.size(),fresh.size())<3 or maxi(old.size(),fresh.size())>80:
		return
	var best := 2
	var ambiguous := false
	var chosen := transform
	var last := 1
	for i in fresh.size():
		if fresh[0].distance_to(fresh[i])>fresh[0].distance_to(fresh[last]):
			last = i
	if fresh[0].distance_to(fresh[last])<1:
		return
	for a in old:
		for b in old:
			if a.distance_to(b)<1:
				continue
			var t := between(fresh[0],fresh[last],a,b)
			var votes := {}
			for p in fresh:
				for q in old:
					if (t*p).distance_to(q)<.8:
						votes[q] = true
						break
			if votes.size()>best:
				best = votes.size()
				ambiguous = false
				chosen = t
			elif votes.size()==best:
				ambiguous = true
	if best>=3 and best>=fresh.size()*.6 and not ambiguous:
		transform = chosen
		width.value = source.get_width()*transform.x.length()
		note.text = "已匹配 %d 处中心 · 请核对叠图" % best
		rebuild()

func rebuild():
	var features := []
	var pattern := RegEx.new()
	pattern.compile("(?i)^([0-9]{1,3}(?:[.][0-9]+)?)(F|层|m|米)$")
	for i in contours.size():
		var shape:PackedVector2Array = contours[i]
		var poly := transform*shape
		var ring := []
		for p in poly:
			ring.append([p.x,p.y])
		ring.append(ring[0])
		var rings := [ring]
		for void_ring in voids:
			if not Geometry2D.is_point_in_polygon(void_ring[0],shape) or not Geometry2D.clip_polygons(void_ring,shape).is_empty():
				continue
			var inner := []
			for v in transform*void_ring:
				inner.append([v.x,v.y])
			inner.append(inner[0])
			rings.append(inner)
		var props := {"name":"#%d" % (i+1),"image":path.get_file(),"pixel_outline":PCGEditCommand.normalize_value(Array(shape))}
		for item in labels:
			var mark = pattern.search(item.text.replace(" ",""))
			if mark and Geometry2D.is_point_in_polygon(Vector2(item.x,item.y)*Vector2(source.get_size()),shape):
				props["height" if mark.get_string(2).to_lower() in ["m","米"] else "levels"] = mark.get_string(1).to_float()
		features.append({"type":"Feature","geometry":{"type":"Polygon","coordinates":rings},"properties":props,"id":path.get_file()+"_"+JSON.stringify(props.pixel_outline).sha256_text().left(14)})
	host.load_data({"type":"FeatureCollection","pcg_units":"m","features":features},path.get_file(),true)

func measure():
	gesture = "measure"
	points.clear()
	note.text = "在图上点选已知长度的两端"

func align():
	gesture = "align"
	points.clear()
	note.text = "依次点图上 A、B，再点原方案对应 A、B"

func input(event) -> bool:
	if gesture=="" or not event is InputEventMouseButton or event.button_index!=MOUSE_BUTTON_LEFT or not event.pressed:
		return false
	var p:Vector2 = (event.position-host.offset)/host.factor
	if points.size()%2==1 and points[-1].distance_to(p)<.01:
		return true
	points.append(p)
	if gesture=="measure" and points.size()==2:
		var length := points[0].distance_to(points[1])/transform.x.length()
		width.value = distance.value*source.get_width()/length
		set_width()
		note.text = "两点定标 · %.3f 米/像素" % transform.x.length()
	elif gesture=="align" and points.size()==4:
		transform = between(points[0],points[1],points[2],points[3])*transform
		width.value = transform.x.length()*source.get_width()
		rebuild()
		note.text = "已对齐，请核对远端轮廓"
	else:
		host.preview.queue_redraw()
		return true
	points.clear()
	gesture = ""
	return true

func draw(canvas,t:Transform2D):
	if not texture:
		return
	canvas.draw_set_transform_matrix(t*transform)
	canvas.draw_texture(texture,Vector2.ZERO,Color(1,1,1,.46))
	canvas.draw_set_transform_matrix(Transform2D.IDENTITY)
	for f in host.ui.plan.footprints:
		var poly:PackedVector2Array = t*f.normalized_polygon()
		poly.append(poly[0])
		canvas.draw_polyline(poly,Color("ffbb69"),1.6)
	for point in points:
		canvas.draw_circle(t*point,5,Color.YELLOW)

func save_draft():
	var draft := {"path":path,"cutoff":cutoff.value,"labels":labels,"transform":[transform.x.x,transform.x.y,transform.origin.x,transform.origin.y]}
	var response := PCGAtomicStore.new().save(DRAFT,JSON.stringify(draft,"",true,true))
	note.text = "已保存最近一次图片草稿" if response.error=="" else response.error

func restore():
	var d = JSON.parse_string(FileAccess.get_file_as_string(DRAFT))
	if not d is Dictionary or not FileAccess.file_exists(d.get("path","")):
		host.notice.text = "草稿缺图，请重新选择图片"
		return
	cutoff.value = d.cutoff
	load_photo(d.path)
	if not texture:
		return
	labels = d.labels
	var x = d.transform
	transform = Transform2D(Vector2(x[0],x[1]),Vector2(-x[1],x[0]),Vector2(x[2],x[3]))
	width.value = transform.x.length()*source.get_width()
	rebuild()
	note.text = "已恢复草稿，请核对比例"

func ocr():
	if pid>0:
		return
	output = ProjectSettings.globalize_path("user://labels-%s.json"%Time.get_ticks_usec())
	pid = OS.create_process("/usr/bin/swift",[ProjectSettings.globalize_path("res://tools/map_labels.swift"),path,output])
	note.text = "正在本机识别…" if pid>0 else "需 macOS 和 Swift 工具链"
	set_process(pid>0)

func _process(_dt):
	if OS.is_process_running(pid):
		return
	set_process(false)
	pid = -1
	if not FileAccess.file_exists(output):
		note.text = "识别失败，可手工调整"
		return
	labels = JSON.parse_string(FileAccess.get_file_as_string(output))
	DirAccess.remove_absolute(output)
	rebuild()
	note.text = "请核对识别楼层 · 仅采用轮廓内的明确标注"
