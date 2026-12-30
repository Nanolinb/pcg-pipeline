extends RefCounted

const MIN_WIDTH := 0.4
const MAX_WIDTH := 24.0
const MIN_HEIGHT := 0.5
const MAX_HEIGHT := 24.0
const EDGE_MARGIN := 0.12

static func make(component_id: String,edge: int,u: float,center_y: float,width: float,height: float,id := "") -> Dictionary:
	return {"id":id,"component_id":component_id,"edge":edge,"u":u,"center_y":center_y,"width":width,"height":height}

static func find(f,id: String) -> Dictionary:
	for item in f.custom_attachments:
		if item is Dictionary and str(item.get("id",""))==id:
			return item
	return {}

static func next_id(f,component_id: String) -> String:
	var base := component_id.validate_filename().replace(" ","_")
	var index: int = f.custom_attachments.size()+1
	while not find(f,"%s_%d" % [base,index]).is_empty():
		index += 1
	return "%s_%d" % [base,index]

static func validation_errors(f,catalog = null) -> PackedStringArray:
	var errors := PackedStringArray()
	if not f.custom_attachments is Array or f.custom_attachments.size()>32:
		errors.append("每栋建筑最多 32 个自定义墙面附着。")
		return errors
	var ids := {}
	var polygon: PackedVector2Array = f.normalized_polygon()
	for item in f.custom_attachments:
		if not item is Dictionary or not item.has_all(["id","component_id","edge","u","center_y","width","height"]) or item.size()!=7:
			errors.append("墙面附着字段不完整。")
			continue
		if not item.id is String or item.id.is_empty() or item.id.length()>96 or ids.has(item.id):
			errors.append("墙面附着 ID 为空、重复或过长。")
			continue
		ids[item.id] = true
		if not item.component_id is String or item.component_id.is_empty():
			errors.append("%s：附着组件 ID 无效。" % item.id)
		elif catalog!=null:
			var definition = catalog.get_definition(StringName(item.component_id))
			if definition==null or definition.role not in [definition.Role.GATE,definition.Role.DOOR,definition.Role.DOUBLE_DOOR]:
				errors.append("%s：附着组件不存在或角色不允许。" % item.id)
		if not item.edge is int and not item.edge is float or item.edge!=floor(item.edge) or item.edge<0 or item.edge>=polygon.size():
			errors.append("%s：立面边索引无效。" % item.id)
			continue
		item.edge = int(item.edge)
		for key in ["u","center_y","width","height"]:
			if not item[key] is int and not item[key] is float or not is_finite(item[key]):
				errors.append("%s：附着数值无效。" % item.id)
				return errors
		var length := polygon[item.edge].distance_to(polygon[(item.edge+1)%polygon.size()])
		var half := float(item.width)*.5
		if item.width<MIN_WIDTH or item.width>MAX_WIDTH or item.height<MIN_HEIGHT or item.height>MAX_HEIGHT:
			errors.append("%s：宽须为 0.4–24 m，高须为 0.5–24 m。" % item.id)
		elif half+EDGE_MARGIN>float(item.u)*length or half+EDGE_MARGIN>(1.0-float(item.u))*length:
			errors.append("%s：附着宽度超出墙面或过于靠近转角。" % item.id)
		if item.center_y-item.height*.5<0.02-0.000001 or item.center_y+item.height*.5>f.height()+0.000001:
			errors.append("%s：附着高度须位于建筑主体范围内。" % item.id)
	return errors

static func exclusions(f) -> Array:
	var result := []
	var polygon: PackedVector2Array = f.normalized_polygon()
	for item in f.custom_attachments:
		if item.edge<0 or item.edge>=polygon.size():
			continue
		var length := polygon[item.edge].distance_to(polygon[(item.edge+1)%polygon.size()])
		var low := float(item.center_y)-float(item.height)*.5
		var high := float(item.center_y)+float(item.height)*.5
		for floor_index in f.floors:
			var floor_low: float = floor_index*f.floor_height
			if high<=floor_low or low>=floor_low+f.floor_height:
				continue
			result.append({"edge_index":item.edge,"floor":floor_index,
				"t0":clampf(float(item.u)-float(item.width)*.5/length,0.,1.),
				"t1":clampf(float(item.u)+float(item.width)*.5/length,0.,1.)})
	return result

static func facade_transform(f,item: Dictionary) -> Transform3D:
	var polygon: PackedVector2Array = f.normalized_polygon()
	var a := polygon[item.edge]
	var b := polygon[(item.edge+1)%polygon.size()]
	var edge := b-a
	var outward := Vector3(edge.y,0.,-edge.x).normalized()
	var right := Vector3.UP.cross(outward).normalized()
	var point := a.lerp(b,float(item.u))
	return Transform3D(Basis(right,Vector3.UP,outward),Vector3(point.x,item.center_y,point.y)+outward*.025)

static func raycast_facade(f,origin: Vector3,direction: Vector3) -> Dictionary:
	var polygon: PackedVector2Array = f.normalized_polygon()
	var best := {}
	var best_distance := INF
	for edge in polygon.size():
		var a := polygon[edge]
		var b := polygon[(edge+1)%polygon.size()]
		var delta := b-a
		var length := delta.length()
		if length<.01:
			continue
		var normal := Vector3(delta.y,0.,-delta.x).normalized()
		var plane := Plane(normal,normal.dot(Vector3(a.x,0.,a.y)))
		var hit: Variant = plane.intersects_ray(origin,direction)
		if hit==null:
			continue
		var distance := origin.distance_to(hit)
		if distance>=best_distance or hit.y<f.ground_elevation+.02 or hit.y>f.ground_elevation+f.height():
			continue
		var along := (Vector2(hit.x,hit.z)-a).dot(delta/length)
		if along<0. or along>length:
			continue
		best_distance = distance
		best = {"edge":edge,"u":along/length,"center_y":hit.y-f.ground_elevation,"point":hit}
	return best

static func wall_plane_drag(f,item: Dictionary,origin: Vector3,direction: Vector3) -> Dictionary:
	var polygon: PackedVector2Array = f.normalized_polygon()
	var a := polygon[item.edge]
	var b := polygon[(item.edge+1)%polygon.size()]
	var delta := b-a
	var length := delta.length()
	var normal := Vector3(delta.y,0.,-delta.x).normalized()
	var hit: Variant = Plane(normal,normal.dot(Vector3(a.x,0.,a.y))).intersects_ray(origin,direction)
	if hit==null:
		return {}
	var center := facade_transform(f,item).origin
	center.y += f.ground_elevation
	var along := (Vector2(hit.x,hit.z)-a).dot(delta/length)
	var half_u := float(item.width)*.5/length
	var result := {"u":clampf(along/length,half_u+EDGE_MARGIN/length,1.-half_u-EDGE_MARGIN/length),
		"center_y":clampf(hit.y-f.ground_elevation,float(item.height)*.5+.02,f.height()-float(item.height)*.5)}
	return result

static func resize_drag(f,item: Dictionary,kind: String,origin: Vector3,direction: Vector3) -> Dictionary:
	var polygon: PackedVector2Array = f.normalized_polygon()
	var a := polygon[item.edge]
	var b := polygon[(item.edge+1)%polygon.size()]
	var delta := b-a
	var length := delta.length()
	var normal := Vector3(delta.y,0.,-delta.x).normalized()
	var hit: Variant = Plane(normal,normal.dot(Vector3(a.x,0.,a.y))).intersects_ray(origin,direction)
	if hit==null:
		return {}
	if kind=="width":
		var along := (Vector2(hit.x,hit.z)-a).dot(delta/length)
		var width := clampf(absf(along-float(item.u)*length)*2.,MIN_WIDTH,MAX_WIDTH)
		width = minf(width,minf(float(item.u)*length-EDGE_MARGIN,(1.-float(item.u))*length-EDGE_MARGIN)*2.)
		return {"width":snappedf(maxf(MIN_WIDTH,width),.05)}
	var bottom := bottom_y(item)
	var height := snappedf(hit.y-f.ground_elevation-bottom,.05)
	return resized_height(item,clampf(height,MIN_HEIGHT,minf(MAX_HEIGHT,f.height()-bottom)))

static func bottom_y(item: Dictionary) -> float:
	return float(item.center_y)-float(item.height)*.5

static func resized_height(item: Dictionary,height: float) -> Dictionary:
	return {"height":height,"center_y":bottom_y(item)+height*.5}
