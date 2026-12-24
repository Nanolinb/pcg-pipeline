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
var draft_path := DRAFT
var selected_color := Color.TRANSPARENT
var keys := []
var disabled := {}
var drag := Vector2i(-1,-1)
var trail := []
var drawn := PackedVector2Array()
var hover_pixel := Vector2.ZERO
var uncertain := {}
var approved := false
var corrections := 0
var calibrated := false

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
	for item in [["点选建筑填色识别",func(): begin("color","点击建筑内部的代表颜色")],
			["修正拐点 · 拖动 / 再点结束",func(): begin("edit","拖动轮廓拐点，再点按钮退出")],
			["补画轮廓 · 双击闭合",func(): begin("draw","点选顶点，双击闭合")],
			["撤回轮廓修正",undo_shape],["按灰度重新识别",func(): selected_color = Color.TRANSPARENT; recognize()],["使用目标图宽",set_width],["点图上两点 · 输入参照长后使用",measure],["两点对齐已有地图",align],["本机识别楼层标注",ocr],["核对后采用低可信标注",approve_labels],["保存二维草稿",save_draft]]:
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
	selected_color = Color.TRANSPARENT
	approved = false
	uncertain.clear()
	disabled.clear()
	drag = Vector2i(-1,-1)
	drawn.clear()
	trail.clear()
	keys.clear()
	contours.clear()
	voids.clear()
	calibrated = false
	corrections = 0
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
	keys.clear()
	trail.clear()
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
			var ink := pixel.get_luminance()*255<cutoff.value
			if selected_color.a>0:
				ink = maxf(absf(pixel.r-selected_color.r),maxf(absf(pixel.g-selected_color.g),absf(pixel.b-selected_color.b)))<.075
			if pixel.a>.4 and ink:
				bits.set_bit(x,y,true)
	if selected_color.a>0:
		# Close small anti-alias and lettering gaps in the sampled color mask.
		var frame := Rect2i(Vector2i.ZERO,img.get_size())
		bits.grow_mask(2,frame)
		bits.grow_mask(-2,frame)
	for shape in bits.opaque_to_polygons(Rect2i(Vector2i.ZERO,img.get_size()),6. if selected_color.a>0 else 1.2):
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
		if minf(rect.size.x,rect.size.y)>12 and absf(PCGBuildingFootprint.signed_area(ring))>rect.get_area()*.55 and rect.position.x>0 and rect.position.y>0 and rect.end.x<img.get_width() and rect.end.y<img.get_height():
			voids.append(Transform2D.IDENTITY.scaled(Vector2.ONE/k)*ring)
	sizes.sort()
	if sizes.is_empty():
		if not calibrated: set_width(false)
		else: rebuild()
		note.text = "未提取到轮廓，请点选填色或补画"
		return
	if calibrated:
		rebuild()
		return
	width.value = clampf(12.*source.get_width()/sizes[sizes.size()/2],.1,5000.)
	set_width(false)
	note.text = "低可信估算 · 假设建筑短边中位数 12 米，请校准"
	auto_align()

func set_width(explicit:=true):
	var k := width.value/source.get_width()
	var center := Vector2(source.get_size())*.5
	var pivot := transform*center if calibrated else Vector2.ZERO
	transform = Transform2D(transform.get_rotation() if calibrated else 0.,Vector2.ZERO).scaled(Vector2.ONE*k)
	transform.origin = pivot-transform.basis_xform(center)
	calibrated = explicit
	note.text = "按全图目标宽度定标"
	rebuild()

static func between(a:Vector2,b:Vector2,c:Vector2,d:Vector2) -> Transform2D:
	var basis := Transform2D((b-a).angle_to(d-c),Vector2.ZERO).scaled(Vector2.ONE*c.distance_to(d)/a.distance_to(b))
	basis.origin = c-basis*a
	return basis

# A bounding box center drifts under rotation for L-shaped buildings.
static func centroid(poly:PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	var weight := 0.
	var origin := poly[0]
	for i in poly.size():
		var a := poly[i-1]-origin
		var b := poly[i]-origin
		sum += (a+b)*a.cross(b)
		weight += a.cross(b)
	return origin+sum/(3.*weight) if absf(weight)>.0001 else Ops.polygon_bounds(poly).get_center()

func auto_align():
	# Compare centroid constellations. Require a unique high-vote match.
	var old := PackedVector2Array()
	var fresh := PackedVector2Array()
	for f in host.ui.plan.footprints:
		old.append(centroid(f.normalized_polygon()))
	for shape in contours:
		fresh.append(centroid(shape))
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
		calibrated = true
		transform = chosen
		width.value = source.get_width()*transform.x.length()
		note.text = "已匹配 %d 处中心 · 请核对叠图" % best
		rebuild()

	elif ambiguous:
		note.text = "布局重复，无法唯一定位，请手动对齐"
	else:
		note.text = "未找到足够重合点，请核对比例并手动对齐"

func approve_labels():
	if uncertain.is_empty():
		note.text = "没有待确认标注"
		return
	approved = true
	rebuild()
	note.text = "已采用本次标注，应用前请核对"

func remember():
	for row in host.src.rows:
		if row.key in keys:
			disabled[row.key] = not row.selected

func rebuild():
	remember()
	var features := []
	var pattern := RegEx.new()
	pattern.compile("(?i)^(层高|檐高|总高|楼高)?([0-9]{1,3}(?:[.][0-9]+)?)(F|层|m|米)$")
	uncertain.clear()
	var labels_by_shape := {}
	for item in labels:
		var text := str(item.text).strip_edges()
		var match_label = pattern.search(text.replace(" ",""))
		if not match_label and " " in text:
			var words := text.split(" ",false)
			if words.size()>=2 and not words[-2].is_valid_float():
				match_label = pattern.search(words[-1])
		if not match_label: continue
		var point := Vector2(item.x,item.y)*Vector2(source.get_size())
		if voids.any(func(r):return Geometry2D.is_point_in_polygon(point,r)): continue
		var owners := []
		for i in contours.size():
			if Geometry2D.is_point_in_polygon(point,contours[i]): owners.append(i)
		if owners.size()!=1: continue
		var field := "levels" if match_label.get_string(3).to_lower() in ["f","层"] else "height"
		match match_label.get_string(1):
			"层高": field = "floor_height"
			"檐高": field = "eave_height"
		var value := match_label.get_string(2).to_float()
		var index:int = owners[0]
		if item.get("confidence",1.)<.65 and not approved:
			uncertain[index] = uncertain.get(index,"")+" "+match_label.get_string(0)
			continue
		if not labels_by_shape.has(index): labels_by_shape[index] = {}
		var marks:Dictionary = labels_by_shape[index]
		marks[field] = value if marks.get(field,value)==value else null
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
		if i>=keys.size(): keys.append(path.get_file()+"_"+JSON.stringify(props.pixel_outline).sha256_text().left(14))
		for field in labels_by_shape.get(i,{}):
			var value = labels_by_shape[i][field]
			if value!=null: props[field] = value
			else: props["ambiguous"] = true
		var box := Ops.polygon_bounds(shape)
		props.truncated = minf(box.position.x,box.position.y)<1 or box.end.x>=source.get_width()-1 or box.end.y>=source.get_height()-1
		props.calibrated = calibrated
		if uncertain.has(i): props.name += uncertain[i]+"?"
		features.append({"type":"Feature","geometry":{"type":"Polygon","coordinates":rings},"properties":props,"id":keys[i]})
	host.load_data({"type":"FeatureCollection","pcg_units":"m","features":features},path.get_file(),true)
	for row in host.src.rows:
		var review:bool = row.props.get("truncated",false) or row.props.get("ambiguous",false)
		if review: row.label += " 待核"
		row.selected = not disabled.get(row.key,review)
	host.refresh()

func begin(mode:String,hint:String):
	gesture = "" if gesture==mode else mode
	drawn.clear()
	points.clear()
	drag = Vector2i(-1,-1)
	note.text = hint if gesture!="" else "已结束修正"
	host.preview.queue_redraw()

func correct(index:int,shape:PackedVector2Array) -> bool:
	var f := PCGBuildingFootprint.new()
	f.id = "trace"
	f.polygon = transform*shape
	if not f.validation_errors().is_empty() or not host.src.shell_fits(f):
		note.text = "轮廓交叉或墙厚不足，保留原形"
		return false
	for hole in voids:
		var overlap := Geometry2D.intersect_polygons(shape,hole)
		if not overlap.is_empty() and not Geometry2D.clip_polygons(hole,shape).is_empty():
			note.text = "轮廓穿过院界，保留原形"
			return false
	trail.append([contours.duplicate(true),keys.duplicate()])
	if index<0: contours.append(shape)
	else: contours[index] = shape
	corrections += 1
	rebuild()
	note.text = "已修正 %d 次" % corrections
	return true

func undo_shape():
	if trail.is_empty(): return
	var state = trail.pop_back()
	contours = state[0]
	keys = state[1]
	corrections = maxi(0,corrections-1)
	rebuild()

func edit_event(event) -> bool:
	if not event is InputEventMouseButton and not event is InputEventMouseMotion: return false
	hover_pixel = transform.affine_inverse()*((event.position-host.offset)/host.factor)
	hover_pixel = hover_pixel.clamp(Vector2.ZERO,Vector2(source.get_size())-Vector2.ONE)
	if event is InputEventMouseMotion:
		host.preview.queue_redraw()
		return drag.x>=0
	if event.button_index!=MOUSE_BUTTON_LEFT: return false
	if gesture=="color" and event.pressed:
		selected_color = source.get_pixelv(Vector2i(hover_pixel))
		gesture = ""
		recognize()
	elif gesture=="edit":
		if event.pressed:
			var nearest:float = 12./(host.factor*transform.x.length())
			for i in contours.size():
				for j in contours[i].size():
					var d := hover_pixel.distance_to(contours[i][j])
					if d<nearest:
						nearest = d
						drag = Vector2i(i,j)
		elif drag.x>=0:
			var shape:PackedVector2Array = contours[drag.x].duplicate()
			shape[drag.y] = hover_pixel
			correct(drag.x,shape)
			drag = Vector2i(-1,-1)
	elif gesture=="draw" and event.pressed:
		if drawn.is_empty() or drawn[-1].distance_to(hover_pixel)>1: drawn.append(hover_pixel)
		if event.double_click and drawn.size()>=3:
			if drawn[0].distance_to(drawn[-1])<2: drawn.remove_at(drawn.size()-1)
			if correct(-1,drawn.duplicate()):
				drawn.clear()
				gesture = ""
	host.preview.queue_redraw()
	return true


func measure():
	gesture = "measure"
	points.clear()
	note.text = "在图上点选已知长度的两端"

func align():
	gesture = "align"
	points.clear()
	note.text = "依次点图上 A、B，再点原方案对应 A、B"

func input(event) -> bool:
	if gesture in ["edit","color","draw"]: return edit_event(event)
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
		calibrated = true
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

func draw_handles(canvas,t:Transform2D):
	if not texture: return
	if gesture=="edit":
		for i in contours.size():
			var line:PackedVector2Array = contours[i].duplicate()
			if drag.x==i: line[drag.y] = hover_pixel
			line.append(line[0])
			canvas.draw_polyline(t*transform*line,Color("ffce79"),2.,true)
			for p in line: canvas.draw_circle(t*transform*p,4.,Color("ffce79"))
	if gesture=="draw" and drawn.size():
		var trace := drawn.duplicate()
		trace.append(hover_pixel)
		canvas.draw_polyline(t*transform*trace,Color("ffce79"),2.,true)

func save_draft():
	remember()
	var draft := {"path":path,"cutoff":cutoff.value,"labels":labels,"transform":[transform.x.x,transform.x.y,transform.origin.x,transform.origin.y]}
	draft.shapes = []
	for contour in contours: draft.shapes.append(PCGEditCommand.normalize_value(Array(contour)))
	draft.voids = []
	for ring in voids: draft.voids.append(PCGEditCommand.normalize_value(Array(ring)))
	draft.keys = keys
	draft.disabled = disabled
	draft.approved = approved
	draft.calibrated = calibrated
	draft.corrections = corrections
	draft.image_hash = FileAccess.get_sha256(path)
	var response := PCGAtomicStore.new().save(draft_path,JSON.stringify(draft,"",true,true))
	note.text = "已保存最近一次图片草稿" if response.error=="" else response.error

func restore():
	var d = JSON.parse_string(FileAccess.get_file_as_string(draft_path))
	if not d is Dictionary or not FileAccess.file_exists(d.get("path","")):
		host.notice.text = "草稿缺图，请重新选择图片"
		return
	if not d.get("labels") is Array or not d.get("transform") is Array or d.transform.size()!=4 or d.get("image_hash",FileAccess.get_sha256(d.path))!=FileAccess.get_sha256(d.path):
		host.notice.text = "草稿格式或原图已变化，请重新选择"
		return
	cutoff.value = d.cutoff
	load_photo(d.path)
	if not texture:
		return
	if d.has("shapes"):
		contours = restore_shapes(d.shapes)
		voids = restore_shapes(d.voids)
		keys = d.keys
		host.src.rows.clear()
		disabled = d.disabled
		corrections = int(d.corrections)
		calibrated = d.calibrated
		approved = d.get("approved",false)
	labels = d.labels
	var x = d.transform
	transform = Transform2D(Vector2(x[0],x[1]),Vector2(-x[1],x[0]),Vector2(x[2],x[3]))
	width.value = transform.x.length()*source.get_width()
	rebuild()
	note.text = "已恢复草稿，请核对比例"

func restore_shapes(rows:Array) -> Array:
	var shapes := []
	for row in rows:
		var shape := PackedVector2Array()
		for p in row: shape.append(Vector2(p[0],p[1]))
		shapes.append(shape)
	return shapes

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
	approved = false
	labels = JSON.parse_string(FileAccess.get_file_as_string(output))
	DirAccess.remove_absolute(output)
	rebuild()
	note.text = "请核对识别楼层 · %d 栋带问号的标注尚未采用" % uncertain.size()
