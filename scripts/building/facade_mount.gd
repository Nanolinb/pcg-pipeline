@tool
extends RefCounted

# Distance along the facade and dimensions are integer millimetres.
const TYPES := {"hangar_door_basic":"机库门","door_basic":"入口门","window_basic":"窗"}
const FIELDS := ["edge","at","width","height","sill"]
const Hangar = preload("res://scripts/building/hangar_space.gd")
const MARGIN := .32

static func bottom(m:Dictionary,floor_height:float) -> float:
	return m.sill*.001+m.get("level",0)*floor_height

static func hole(m:Dictionary,floor_height:=0.) -> Dictionary:
	var base := bottom(m,floor_height)
	return {"edge_index":int(m.edge),"s0":(m.at-.5*m.width)*.001,"s1":(m.at+.5*m.width)*.001,
		"y0":base,"y1":base+m.height*.001,"mounted":true,"open":true,"overlap":true,
		"kind":&"window" if m.kind=="window_basic" else &"door"}

static func conflict(a:Dictionary,b:Dictionary) -> bool:
	return a.edge_index==b.edge_index and a.s1+.15>b.s0 and b.s1+.15>a.s0 and a.y1+.1>b.y0 and b.y1+.1>a.y0

static func validate(f,poly:PackedVector2Array) -> String:
	if f.mounts.is_empty(): return ""
	if f.is_fused(): return "请将门窗安装到来源分区"
	var skin := FootprintGeometryOps.wall_rooms(poly,.18)
	if skin.is_empty(): return "无法生成内墙"
	var used := []
	if not f.custom_attachments.is_empty():
		var issues := preload("res://scripts/building/wall_attach.gd").validation_errors(f)
		if not issues.is_empty(): return issues[0]
		for item in f.custom_attachments:
			var center:float = item.u*poly[item.edge].distance_to(poly[(item.edge+1)%poly.size()])
			used.append({"edge_index":item.edge,"s0":center-item.width*.5,"s1":center+item.width*.5,
				"y0":item.center_y-item.height*.5,"y1":item.center_y+item.height*.5,"attachment":true})
	var gallery := -1
	for m in f.mounts:
		if not m is Dictionary or not TYPES.has(m.get("kind")) or not m.get("opened") is bool:
			return "门窗组件参数错误"
		var keys := FIELDS.duplicate()
		if m.has("level") and m.kind=="window_basic": keys.append("level")
		if m.has("gallery_mm") and m.kind=="hangar_door_basic": keys.append("gallery_mm")
		if m.size()!=keys.size()+2: return "门窗组件字段错误"
		for key in keys:
			var value = m.get(key)
			if not (value is int or value is float) or not is_finite(value) or value!=floor(value) or value<0 or value>1000000:
				return "门窗参数必须使用非负整数毫米"
			m[key] = int(value)
		if m.edge>=poly.size(): return "门窗缺少所属墙面"
		if m.width<600 or m.height<600 or m.sill<20 or (m.kind!="window_basic" and m.sill!=20) or (m.opened and m.kind!="hangar_door_basic"):
			return "门窗最小宽高 0.60 m，门槛为 0.02 m"
		var a := poly[m.edge]
		var next:int = (m.edge+1)%poly.size()
		var axis := (poly[next]-a).normalized()
		if m.get("level",0)>=f.floors: return "窗户所属楼层不存在，请先下移或移除窗户"
		if m.has("gallery_mm"):
			if m.gallery_mm<1200 or m.gallery_mm>20000: return "回廊宽度需在 1.2–20 m 之间"
			if gallery>=0 and gallery!=m.gallery_mm: return "同一分区请使用统一回廊宽度"
			gallery = m.gallery_mm
		var slot := hole(m,f.floor_height)
		var lo := maxf(MARGIN,(skin[0][m.edge]-a).dot(axis)+.08)
		var hi := minf(a.distance_to(poly[next])-MARGIN,(skin[0][next]-a).dot(axis)-.08)
		if slot.s0<lo-.0001 or slot.s1>hi+.0001:
			return "门窗过宽或靠近墙角，两侧至少保留 0.32 m"
		var ceiling:float = f.floor_height*(f.floors if m.kind=="hangar_door_basic" else m.get("level",0)+1)
		if slot.y1>ceiling-.15+.0001:
			return "机库门超过檐高，请为门楣留出 0.15 m" if m.kind=="hangar_door_basic" else "门窗超出所在楼层净高"
		for other in used:
			if conflict(slot,other):
				return "手动门窗与墙面附着重叠或间距不足" if other.has("attachment") else "门窗相互重叠或间距不足"
		used.append(slot)
	return ""

static func transform_for(poly:PackedVector2Array,m:Dictionary,base:=0.,floor_height:=0.) -> Transform3D:
	var a := poly[m.edge]
	var axis := (poly[(m.edge+1)%poly.size()]-a).normalized()
	var outward := Vector3(axis.y,0,-axis.x)
	var point:Vector2 = a+axis*(m.at*.001)
	return Transform3D(Basis(Vector3.UP.cross(outward),Vector3.UP,outward),
		Vector3(point.x,base+bottom(m,floor_height)+m.height*.0005,point.y)+outward*.025)

static func reanchor(f,previous:PackedVector2Array,items:Array) -> bool:
	var poly:PackedVector2Array = f.normalized_polygon()
	var moved := items.duplicate(true)
	for m in moved:
		var origin := previous[m.edge]
		var direction := (previous[(m.edge+1)%previous.size()]-origin).normalized()
		var pt:Vector2 = origin+direction*m.at*.001
		var best := INF
		for i in poly.size():
			var start := poly[i]
			var finish := poly[(i+1)%poly.size()]
			var q := Geometry2D.get_closest_point_to_segment(pt,start,finish)
			if q.distance_to(pt)<best and (finish-start).normalized().dot(direction)>.5:
				best = q.distance_to(pt)
				m.edge = i
				m.at = roundi(start.distance_to(q)*1000.)
		if best>.35: return false
	f.mounts = moved
	return true

static func split(f,first:PackedVector2Array,second:PackedVector2Array) -> Dictionary:
	var result := {"first":[],"second":[],"error":""}
	if f.mounts.is_empty(): return result
	var previous:PackedVector2Array = f.normalized_polygon()
	var temp = f.duplicate(true)
	temp.handles = PackedVector2Array()
	for m in f.mounts:
		var placed := false
		for side in ["first","second"]:
			temp.polygon = first if side=="first" else second
			if reanchor(temp,previous,[m]) and validate(temp,temp.normalized_polygon())=="":
				result[side].append(temp.mounts[0])
				placed = true
				break
		if not placed:
			result.error = "切分线穿过手动门窗或距门窗太近，请先移开组件"
			break
	return result
