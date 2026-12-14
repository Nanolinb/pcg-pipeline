extends RefCounted

# Street v3. All public inputs are plain JSON, never serialized Resources or Nodes.
const Routes = preload("res://scripts/building/interior_routes.gd")
const Site = preload("res://scripts/district/site.gd")
const LOTS = ["A1","A2","A3","A4","B1","B2","B3","B4"]
const MODULE = 1.75
const STOREY = 3.2
const PATH = "user://district.json"
const OFFER = "user://district_proposal.json"
const BATCH = "user://district_demand.json"
const SHAPES = {
	"interior":["id","spec"], "grow":["seed"], "style":["style"], "reroll":["id"], "sample":["id","sample"],
	"edit":["id","field","value"], "lock":["id","locked"],
	"road":["kind","width","length","bend"], "layer":["field","value"], "trace":["islands"],
	"range":["sample","field","low","high"]
}
const EDITABLE = ["floors","bays","setback","offset","active"]
const MANUAL = ["lock","range","trace"]
var styles: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/district/styles.json"))
var samples: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/district/samples.json"))
var state: Dictionary
var prepare: Callable
var history := PCGEditCommandHistory.new(UndoRedo.new(), _restore)

func _init() -> void:
	state = {"schema":3, "road":Site.INITIAL.duplicate(true), "layers":Site.LAYERS.duplicate(true), "seed":317, "style":"waste", "limits":{}, "lots":{}}
	for key in samples:
		state.limits[key] = {}
		for field in ["floors","bays"]:
			state.limits[key][field] = samples[key][field].map(func(x): return int(x))
	_grow(state, state.seed)

func _restore(command: PCGEditCommand, after: bool) -> void:
	state = (command.after if after else command.before).duplicate(true)

func _commit(label: String, next: Dictionary) -> String:
	if state == next:
		return ""
	if prepare.is_valid():
		var previous := state
		state = next
		var problem: String = prepare.call()
		state = previous
		if problem!="":
			return problem
	var cmd := PCGEditCommand.new()
	cmd.target_id = &"district"
	cmd.command_id = label
	cmd.timestamp_ms = Time.get_ticks_msec()
	cmd.before = state
	cmd.after = next
	history.submit(cmd)
	return ""

static func digest(data: Dictionary) -> String:
	return PCGCanonicalSerializer.hash_document(data)

static func _int_in(v: Variant, low: int, high: int) -> bool:
	return (v is int or v is float) and v >= low and v <= high and v == floor(v)

static func _keys(obj: Variant, fields: Array) -> bool:
	return obj is Dictionary and obj.size() == fields.size() and obj.has_all(fields)

static func _in_range(v: Variant, bounds: Array) -> bool:
	return _int_in(v, int(bounds[0]), int(bounds[1]))

func _range_valid(key: String, field: String, low: Variant, high: Variant) -> bool:
	var hard: Array = samples[key][field]
	return _in_range(low, hard) and _in_range(high, hard) and low <= high

# Validation is total on JSON values. Normalize integral JSON numbers before hashing.
func validate(doc: Variant) -> String:
	if _keys(doc, ["schema","seed","style","limits","lots"]) and _int_in(doc.schema,1,1):
		doc.schema = 2
		doc.road = Site.INITIAL.duplicate(true)
		doc.layers = Site.LAYERS.duplicate(true)
	if not _keys(doc, ["schema","seed","style","limits","lots","road","layers"]) or not _int_in(doc.schema,2,3):
		return "街区格式或版本不兼容"
	if not _int_in(doc.seed,0,999999) or not styles.has(doc.style):
		return "种子或风格无效"
	doc.seed = int(doc.seed)
	var migrate: bool = doc.schema==2
	doc.schema = 3
	var site_error := _validate_site(doc)
	if site_error!="":
		return site_error
	if not _keys(doc.limits, samples.keys()) or not _keys(doc.lots, LOTS):
		return "样本或地块集合不完整"
	for key in samples:
		var limits: Variant = doc.limits[key]
		if not _keys(limits, ["floors","bays"]):
			return "缺少样本范围"
		for field in limits:
			var pair: Variant = limits[field]
			if not pair is Array or pair.size()!=2 or not _range_valid(key,field,pair[0],pair[1]):
				return "样本范围越界"
			limits[field] = [int(pair[0]), int(pair[1])]
	var count := 0
	for id in LOTS:
		var b: Variant = doc.lots[id]
		if migrate and b is Dictionary and samples.has(b.get("sample")):
			b.interior = _default_interior(b.sample)
		if not _keys(b, EDITABLE + ["locked","sample","seed","style","interior"]) or not samples.has(b.sample) or not styles.has(b.style):
			return "%s 样本格式错误" % id
		if not b.active is bool or not b.locked is bool or not _int_in(b.seed,0,999999):
			return "%s 标记或种子错误" % id
		if not _int_in(b.setback,0,3) or not _int_in(b.offset,-1,1):
			return "%s 退距限 0–3 m，平移限 ±1 m" % id
		for field in ["floors","bays"]:
			if not _in_range(b[field], doc.limits[b.sample][field]):
				return "%s 超出样本可调范围" % id
		for field in ["seed","floors","bays","setback","offset"]:
			b[field] = int(b[field])
		if not b.interior is Dictionary:
			return "室内定义错误"
		if b.interior!=_default_interior(b.sample):
			var test := PCGBuildingFootprint.new()
			test.polygon = polygon(doc,id)
			test.floor_height = STOREY
			test.floors = b.floors
			test.interior_design = b.interior
			var routes := Routes.solve(test)
			if routes.error!="":
				return id+" "+routes.error
		if b.active:
			count += 1
	if count==0:
		return "至少保留一栋建筑"
	var polys := {}
	for id in LOTS:
		if doc.lots[id].active:
			if doc.road.kind=="plan" and LOTS.find(id)>=doc.road.islands.size():
				return "此处没有图纸岛台"
			polys[id] = polygon(doc,id)
	return Site.validate_geometry(polys,doc.road)

func _validate_site(doc: Dictionary) -> String:
	if not _keys(doc.road,Site.INITIAL.keys()) or not _keys(doc.layers,Site.LAYERS.keys()):
		return "缺少场地参数"
	var road: Dictionary = doc.road
	if not Site.NAMES.has(road.kind) or not road.islands is Array:
		return "未知场地"
	if not _int_in(road.width,6,14) or not _int_in(road.bend,10,70):
		return "路宽限 6–14 m，转角限 10–70 度"
	var limits := [100,180] if road.kind=="ring" else [68,116]
	if not _in_range(road.length,limits):
		return "道路长度应为 %d–%d m" % limits
	for key in ["width","bend","length"]:
		road[key] = int(road[key])
	for key in doc.layers:
		if key=="height" and _int_in(doc.layers.height,4,7):
			doc.layers.height = int(doc.layers.height)
		elif key=="height" or not doc.layers[key] is bool:
			return "图层参数越界"
	if road.kind=="plan":
		if road.islands.is_empty() or road.islands.size()>8 or doc.layers.bridge:
			return "图纸需 1–8 个建筑岛且不支持高架"
		for rect in road.islands:
			if not rect is Array or rect.size()!=4:
				return "无效图纸范围"
			for k in 4:
				if not _int_in(rect[k],-65000 if k<2 else 4500,65000 if k<2 else 34000):
					return "建筑每边须为 4.5–34 m，请检查比例"
				rect[k] = int(rect[k])
	elif not road.islands.is_empty():
		return "道路模式不能写入图纸"
	return ""

func _default_interior(key: String) -> Dictionary:
	return {"use":{"depot":"warehouse","shop":"workshop","block":"housing"}[key],"stairs":[],"halls":[]}

func _roll(doc: Dictionary, id: String, seed_value: int, key: String = "") -> Dictionary:
	var rng := PCGDeterministicRng.create_stream(str(seed_value), {"parcel":id,"purpose":"layout"})
	if key.is_empty():
		key = ["shop","depot","block"][rng.pick_index(3)]
	var b := {"interior":_default_interior(key),"sample":key, "style":doc.style, "seed":seed_value, "locked":false,
		"active":true, "setback":rng.randi_range(0,2), "offset":rng.randi_range(-1,1)}
	for field in ["floors","bays"]:
		var r: Array = doc.limits[key][field]
		b[field] = rng.randi_range(r[0],r[1])
	return b

func _grow(doc: Dictionary, seed_value: int) -> void:
	doc.seed = seed_value
	for id in LOTS:
		if not doc.lots.get(id,{}).get("locked",false):
			var old: Dictionary = doc.lots.get(id,{})
			doc.lots[id] = _roll(doc, id, seed_value)
			if not old.is_empty() and old.interior!=_default_interior(old.sample):
				doc.lots[id].interior = old.interior
			if doc.road.kind=="plan":
				doc.lots[id].active = LOTS.find(id)<doc.road.islands.size()

func _step(doc: Dictionary, c: Variant, agent: bool) -> String:
	if not c is Dictionary or not SHAPES.has(c.get("op")) or not _keys(c, ["op"]+SHAPES[c.op]):
		return "命令或参数不在白名单"
	if agent and c.op=="road" and doc.road.kind=="plan":
		return "图纸不能由 AI 切换为道路布局"
	if agent and c.op in MANUAL:
		return "锁、图纸和样本范围只能由策划修改"
	if c.has("id") and not c.id in LOTS:
		return "未知地块"
	if c.has("sample") and not samples.has(c.sample):
		return "未知样本"
	var b: Dictionary = doc.lots.get(c.get("id",""),{})
	if b.get("locked",false) and c.op!="lock":
		return "%s 已锁定，请先解锁" % c.id
	match c.op:
		"road","trace":
			if c.op=="trace":
				if not c.islands is Array:
					return "未提供建筑范围"
				doc.road = Site.INITIAL.duplicate(true)
				doc.road.kind = "plan"
				doc.road.islands = c.islands.duplicate(true)
				doc.layers.bridge = false
				for i in LOTS.size():
					doc.lots[LOTS[i]].active = i<c.islands.size()
			else:
				if c.kind=="plan":
					return "请从平面图导入"
				if doc.road.kind=="plan":
					for item in doc.lots.values():
						item.active = true
				doc.road = {"kind":c.kind,"width":c.width,"length":c.length,"bend":c.bend,"islands":[]}
		"layer":
			if not Site.LAYERS.has(c.field):
				return "未知图层"
			doc.layers[c.field] = c.value
		"grow":
			if not _int_in(c.seed,0,999999):
				return "种子应为 0–999999 的整数"
			_grow(doc, int(c.seed))
		"style":
			if not styles.has(c.style):
				return "未知风格"
			doc.style = c.style
			for item in doc.lots.values():
				if not item.locked:
					item.style = c.style
		"interior":
			b.interior = c.spec.duplicate(true) if c.spec is Dictionary else null
		"lock":
			b.locked = c.locked
		"edit":
			if doc.road.kind=="plan" and not c.field in ["floors","active"]:
				return "图纸固定建筑轮廓"
			if not c.field in EDITABLE:
				return "该字段不可编辑"
			b[c.field] = c.value
		"sample","reroll":
			doc.lots[c.id] = _roll(doc,c.id,(b.seed+1)%1000000,c.get("sample",b.sample))
			doc.lots[c.id].active = b.active
			if b.interior!=_default_interior(b.sample):
				doc.lots[c.id].interior = b.interior
		"range":
			if not c.field in ["floors","bays"] or not _range_valid(c.sample,c.field,c.low,c.high):
				return "下限不得高于上限，且必须在样本硬边界内"
			doc.limits[c.sample][c.field] = [int(c.low), int(c.high)]
			for id in LOTS:
				var item: Dictionary = doc.lots[id]
				if item.sample == c.sample and not _in_range(item[c.field],doc.limits[c.sample][c.field]):
					if item.locked:
						return "新范围与锁定的 %s 冲突" % id
					item[c.field] = clampi(item[c.field],c.low,c.high)
	return validate(doc)

func preview(commands: Variant, agent := true) -> Dictionary:
	if not commands is Array or commands.is_empty() or commands.size()>32:
		return {"error":"一次需要 1–32 条操作"}
	var next := state.duplicate(true)
	for i in commands.size():
		var previous := next.duplicate(true)
		var problem := _step(next, commands[i], agent)
		if problem=="" and next.road!=previous.road:
			for id in LOTS:
				if previous.lots[id].locked and (next.lots[id]!=previous.lots[id] or polygon(previous,id)!=polygon(next,id)):
					problem = "道路或图纸会移动锁定地块 "+id
					break
		if problem != "":
			return {"error":"#%d  %s" % [i+1,problem]}
	var changed := []
	for id in LOTS:
		if state.lots[id] != next.lots[id] or polygon(state,id)!=polygon(next,id):
			changed.append(id)
	return {"error":"", "base":digest(state), "next":next, "changed":changed}

func execute(commands: Array, agent := false) -> String:
	var result := preview(commands, agent)
	if result.error == "":
		return _commit("district/" + commands[0].op, result.next)
	return result.error

func proposal(p: Variant, apply := false) -> Dictionary:
	if not _keys(p,["base","commands"]) or p.base != digest(state):
		return {"error":"方案基线已变化，请保存并重新提案"}
	var result := preview(p.commands)
	if apply and result.error == "":
		result.error = _commit("district/proposal",result.next)
	return result

func save(path := PATH) -> String:
	return PCGAtomicStore.new().save(path,JSON.stringify(state,"\t")).error

func reopen(path := PATH) -> String:
	if not FileAccess.file_exists(path):
		return "尚未保存街区"
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var problem := validate(doc)
	if problem.is_empty():
		return _commit("district/open",doc)
	return problem

func polygon(doc: Dictionary, id: String) -> PackedVector2Array:
	var b: Dictionary = doc.lots[id]
	return Site.lot(doc.road,LOTS.find(id),b,b.bays*MODULE,samples[b.sample].depth*MODULE)

func footprint(id: String, b: Dictionary) -> PCGBuildingFootprint:
	var f := PCGBuildingFootprint.new()
	f.id = id
	f.polygon = polygon(state,id)
	f.interior_design = b.interior.duplicate(true)
	f.floors = b.floors
	f.floor_height = STOREY
	f.wall_panel_width = MODULE
	f.seed = b.seed
	f.use_double_entrance = samples[b.sample].double
	return f

func plan() -> PCGBuildingPlan:
	var out := PCGBuildingPlan.new()
	out.master_seed = "district-v1"
	for id in LOTS:
		if state.lots[id].active:
			out.footprints.append(footprint(id,state.lots[id]))
	return out

func network(doors: Dictionary) -> Dictionary:
	var road: Dictionary = state.road
	if road.kind=="plan":
		return {"paths":[],"source":"plan"}
	var center := []
	var deck := []
	for i in Site.STEPS+1:
		var t := float(i)/Site.STEPS
		var pt := Site.station(road,t)
		center.append([pt.x,pt.y])
		if state.layers.bridge:
			deck.append([pt.x,Site.deck(state.layers,t),pt.y])
	var paths := [{"id":"main","center":center,"width":road.width}]
	if not deck.is_empty():
		paths.append({"id":"bridge","center_xyz":deck,"width":road.width-2,"joins":"main"})
	for id in doors:
		var door: Vector3 = doors[id].door
		var start := Site.closest(road,Vector2(door.x,door.z))
		paths.append({"id":id,"from":[start.x,start.y],"to":[door.x,door.z],"width":2})
	return {"spawn":center[0],"objective":center[48 if road.kind=="ring" else -1],"paths":paths}
