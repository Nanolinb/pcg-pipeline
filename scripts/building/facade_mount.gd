@tool
extends RefCounted

# Distance along the facade and dimensions are integer millimetres.
const TYPES := {"hangar_door_basic":"机库门","door_basic":"入口门","window_basic":"窗"}
const FIELDS := ["edge","at","width","height","sill"]
const MARGIN := .32

static func hole(m:Dictionary) -> Dictionary:
	return {"edge_index":int(m.edge),"s0":(m.at-.5*m.width)*.001,"s1":(m.at+.5*m.width)*.001,
		"y0":m.sill*.001,"y1":(m.sill+m.height)*.001,"open":true,"overlap":true,
		"kind":&"window" if m.kind=="window_basic" else &"door"}

static func conflict(a:Dictionary,b:Dictionary) -> bool:
	return a.edge_index==b.edge_index and a.s1+.15>b.s0 and b.s1+.15>a.s0 and a.y1+.1>b.y0 and b.y1+.1>a.y0

static func validate(f,poly:PackedVector2Array) -> String:
	if f.mounts.is_empty(): return ""
	if f.is_fused(): return "请将门窗安装到来源分区"
	var skin := FootprintGeometryOps.wall_rooms(poly,.18)
	if skin.is_empty(): return "无法生成内墙"
	var used := []
	for m in f.mounts:
		if not m is Dictionary or not TYPES.has(m.get("kind")) or m.size()!=7 or not m.get("opened") is bool:
			return "门窗组件参数错误"
		for key in FIELDS:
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
		var slot := hole(m)
		var lo := maxf(MARGIN,(skin[0][m.edge]-a).dot(axis)+.08)
		var hi := minf(a.distance_to(poly[next])-MARGIN,(skin[0][next]-a).dot(axis)-.08)
		if slot.s0<lo-.0001 or slot.s1>hi+.0001:
			return "门窗过宽或靠近墙角，两侧至少保留 0.32 m"
		if slot.y1>f.floor_height-.15+.0001: return "门窗超出首层净高，请减小高度或增加层高"
		for other in used:
			if conflict(slot,other): return "门窗相互重叠或间距不足"
		used.append(slot)
	return ""

static func transform_for(poly:PackedVector2Array,m:Dictionary,base:=0.) -> Transform3D:
	var a := poly[m.edge]
	var axis := (poly[(m.edge+1)%poly.size()]-a).normalized()
	var outward := Vector3(axis.y,0,-axis.x)
	var point:Vector2 = a+axis*(m.at*.001)
	return Transform3D(Basis(Vector3.UP.cross(outward),Vector3.UP,outward),
		Vector3(point.x,base+(m.sill+m.height*.5)*.001,point.y)+outward*.025)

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
