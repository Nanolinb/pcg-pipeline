extends ConfirmationDialog

# Free authored footprint, repeated by rigid transformation. All lengths in m.
const Site = preload("res://scripts/district/site.gd")
const Ops = preload("res://scripts/building/footprint_geometry_ops.gd")
const View = preload("res://scripts/building/building_plan_editor.gd")
const KINDS := ["line","arc","ring"]
const Doc = preload("res://scripts/building/plan_document.gd")
const OFFER := "user://building-layout-proposal.json"
const LIMITS := {"length":[12,350],"width":[4,32],"bend":[5,125],"spacing":[1,45],"setback":[2,50]}
var proposal := {}
var editor
var kind := OptionButton.new()
var inputs := {}
var preview := View.new()
var hint := Label.new()
var next: PCGBuildingPlan

static func arrange(source: PCGBuildingPlan, sample: PCGBuildingFootprint, road: Dictionary, gap: float, setback: float) -> PCGBuildingPlan:
	var out := PCGBuildingPlan.new()
	out.master_seed = source.master_seed
	out.site = {"road":road.duplicate(true),"style":"waste","layers":source.site.get("layers",Site.LAYERS).duplicate(true),
		"source":String(sample.id),"spacing":gap,"setback":setback}
	out.site.layers.yard = false
	var points := sample.normalized_polygon()
	# Match the generator's longest-facade entrance preference. Keep vertex
	# order to preserve every hand-drawn route's local coordinate frame.
	var front := points[1]-points[0]
	for i in points.size():
		var edge := points[(i+1)%points.size()]-points[i]
		if edge.length()>front.length()+.0001:
			front = edge
	var local := Transform2D(-front.angle(),Vector2.ZERO)*points
	var bounds := Ops.polygon_bounds(local)
	var anchor := Vector2(bounds.get_center().x,bounds.position.y)
	var pitch := bounds.size.x+gap
	var count := floori(road.length/pitch)
	var taken := []
	var keep_clear := []
	var margin: float = road.width*.5+setback
	for i in Site.STEPS:
		var t := float(i)/Site.STEPS
		var u := float(i+1)/Site.STEPS
		keep_clear.append(PackedVector2Array([Site.point(road,t,margin),Site.point(road,t,-margin),Site.point(road,u,-margin),Site.point(road,u,margin)]))
	for side in [-1] if road.kind=="ring" else [-1,1]:
		for i in count:
			var t := (i+.5)/count
			var tangent: Vector2 = Site.axis(road,t)*side
			var normal := tangent.orthogonal()*-1
			var start := Site.station(road,t)+normal*(margin+.02)
			var rot := Transform2D(tangent.angle(),Vector2.ZERO)
			var pose := Transform2D(rot.x,rot.y,start-rot*anchor)
			var poly := pose*local
			if _overlaps(poly,taken):
				continue
			# Outer edges of a concave road can cut through flat facades.
			# Move outward until the whole polygon clears the road ribbon.
			if _overlaps(poly,keep_clear):
				var offset := .25
				while offset<=bounds.size.x and _overlaps(poly,keep_clear):
					pose.origin += normal*.25
					poly = pose*local
					offset += .25
			if _overlaps(poly,keep_clear) or _overlaps(poly,taken):
				continue
			var f := sample.duplicate(true) as PCGBuildingFootprint
			f.id = "row_%s_%03d" % ["a" if side<0 else "b",i+1]
			var placement := pose*Transform2D(-front.angle(),Vector2.ZERO)
			PCGBuildingFootprint.Contour.transformed(f,placement)
			for section in f.fused_sections:
				PCGBuildingFootprint.Contour.transformed(section,placement)
				section.id = String(f.id)+"_"+String(section.id)
			taken.append_array(Geometry2D.offset_polygon(poly,maxf(.01,gap-.01),Geometry2D.JOIN_ROUND))
			out.footprints.append(f)
			for key in source.briefs:
				if key.begins_with("*/"):
					out.briefs[key] = source.briefs[key]
				elif key.begins_with(String(sample.id)+"/"):
					out.briefs[String(f.id)+"/"+key.get_slice("/",1)] = source.briefs[key]
	return out

static func _overlaps(poly: PackedVector2Array, obstacles: Array) -> bool:
	var bbox := Ops.polygon_bounds(poly)
	for other in obstacles:
		if bbox.intersects(Ops.polygon_bounds(other)) and not Geometry2D.intersect_polygons(poly,other).is_empty():
			return true
	return false

static func validate_offer(plan: PCGBuildingPlan, offer: Variant) -> String:
	if not offer is Dictionary or offer.size()!=8 or not offer.has_all(["base","sample","kind"]+LIMITS.keys()):
		return "布置提案字段错误"
	if offer.base!=Doc.revision(plan):
		return "提案基线已变化，请重新保存并提案"
	if not offer.sample is String or not plan.get_footprint(offer.sample) or not offer.kind in KINDS:
		return "未知样本或道路类型"
	for k in LIMITS:
		if not Doc.Design._int_in(offer[k],LIMITS[k][0],LIMITS[k][1]):
			return "参数越界 · "+k
	if offer.kind=="ring" and offer.length/TAU<offer.width*.5+2:
		return "环路半径不足"
	return ""

static func from_offer(plan: PCGBuildingPlan, offer: Dictionary) -> PCGBuildingPlan:
	var road := Site.INITIAL.duplicate(true)
	road.kind = offer.kind
	for k in ["length","width","bend"]:
		road[k] = int(offer[k])
	return arrange(plan,plan.get_footprint(offer.sample),road,offer.spacing,offer.setback)

func _ready():
	title = "按选中建筑沿路布置    /    "+String(editor.selected_id)
	ok_button_text = "用预览替换方案（可撤销）"
	cancel_button_text = "取消"
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation",10)
	add_child(box)
	var row := HBoxContainer.new()
	box.add_child(row)
	row.add_child(kind)
	for name_key in KINDS:
		kind.add_item(Site.NAMES[name_key])
	var site: Dictionary = editor.plan.site
	var road: Dictionary = site.get("road",Site.INITIAL)
	if not proposal.is_empty():
		road = proposal
		site = proposal
		title = "审阅 AI 布置提案  /  "+String(editor.selected_id)
	kind.select(maxi(0,KINDS.find(road.kind)))
	for config in [["length","路长",road.length],["width","路宽",road.width],["bend","弯角",road.bend],["spacing","净间距",site.get("spacing",3)],["setback","退距",site.get("setback",3)]]:
		var label := Label.new()
		label.text = config[1]
		row.add_child(label)
		var field := SpinBox.new()
		field.min_value = LIMITS[config[0]][0]
		field.max_value = LIMITS[config[0]][1]
		field.value = config[2]
		field.suffix = "°" if config[0]=="bend" else "m"
		row.add_child(field)
		inputs[config[0]] = field
		field.value_changed.connect(_update)
	kind.item_selected.connect(_update)
	preview.custom_minimum_size = Vector2(700,350)
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(preview)
	box.add_child(hint)
	hint.custom_minimum_size.x = 720
	hint.custom_minimum_size.y = 53
	var layers := HBoxContainer.new()
	box.add_child(layers)
	for pair in [["bridge","高架"],["lights","路灯"],["trees","植被"],["bins","垃圾桶与路牌"],["stops","车站"]]:
		var opt := CheckBox.new()
		opt.text = pair[1]
		opt.button_pressed = editor.plan.site.get("layers",Site.LAYERS)[pair[0]]
		layers.add_child(opt)
		inputs[pair[0]] = opt
		opt.toggled.connect(_update)
	confirmed.connect(func():
		if not proposal.is_empty() and proposal.base!=Doc.revision(editor.plan):
			editor.status_label.text = "提案已过期"
			return
		editor._replace_plan(next,"沿路布置样本"))
	visibility_changed.connect(func():
		if not visible: queue_free())
	preview.resized.connect(func(): preview.fit_to_content())
	_update()

func _update(_value=0):
	var road := Site.INITIAL.duplicate(true)
	road.kind = KINDS[kind.selected]
	for key in ["length","width","bend"]:
		road[key] = int(inputs[key].value)
	inputs.bend.editable = road.kind=="arc"
	var sample: PCGBuildingFootprint = editor.plan.get_footprint(editor.selected_id)
	get_ok_button().disabled = true
	if road.kind=="ring" and road.length/TAU<road.width*.5+2:
		hint.text = "环路半径不足，请增大周长或缩小路宽。"
		return
	next = arrange(editor.plan,sample,road,inputs.spacing.value,inputs.setback.value)
	for key in ["bridge","lights","trees","bins","stops"]:
		next.site.layers[key] = inputs[key].button_pressed
	preview.set_plan(next)
	preview.fit_to_content()
	get_ok_button().disabled = next.footprints.is_empty()
	hint.text = "%d 栋  ·  按原轮廓、分区、用途和室内划线排布，弯道自动避让。\n将替换当前方案及其廊桥和版本绑定。新楼栋沿用样本美术要求，需另行确认绑定。" % next.footprints.size()
