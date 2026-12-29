extends RefCounted

const Templates = preload("res://scripts/building/interior_templates.gd")
const Routes = preload("res://scripts/building/interior_routes.gd")

# A clean line drawing has no page margins or dimensions. Scale is specified
# for the whole image. Dark = partition, teal = aisle, orange = stair axis.
static func trace(image: Image,width_m: float,use: String) -> Dictionary:
	if not image or image.is_empty() or not Routes.USES.has(use) or not is_finite(width_m) or width_m<1.5 or width_m>100:
		return {"error":"需要平面图和有效的整图宽度"}
	var size := image.get_size()
	var depth := width_m*size.y/size.x
	if depth<1.5 or depth>100 or size.x/width_m<8:
		return {"error":"请提供每米至少 8 像素、进深 1.5–100 m 的线稿"}
	if maxi(size.x,size.y)>1600:
		image = image.duplicate()
		var scale := 1600./maxi(size.x,size.y)
		image.resize(roundi(size.x*scale),roundi(size.y*scale),Image.INTERPOLATE_NEAREST)
		size = image.get_size()
	var mask := PackedByteArray()
	mask.resize(size.x*size.y)
	for y in size.y:
		for x in size.x:
			var c := image.get_pixel(x,y)
			if c.a<.5:
				continue
			var idx := x+y*size.x
			if c.g>.45 and c.b>.35 and c.r<minf(c.b,c.g)*.7:
				mask[idx] = 2
			elif c.r>.72 and c.g>.28 and c.g<.85 and c.b<.35:
				mask[idx] = 3
			elif maxf(c.r,maxf(c.g,c.b))<.45:
				mask[idx] = 1
	var spec := {"use":use,"stairs":[],"walls":[],"halls":[]}
	var mm := width_m*1000/size.x
	for vertical in [false,true]:
		var lines := _scan(mask,size,vertical,mm)
		if lines.size()>128:
			return {"error":"线条过多，请隐藏标注、家具和剖面填充"}
		lines.sort_custom(func(a,b): return a.axis<b.axis or a.axis==b.axis and a.start<b.start)
		var merged := []
		for line in lines:
			# Skip the shell. Its geometry always comes from the target.
			var limit: float = width_m if vertical else depth
			if line.axis<190 or line.axis>limit*1000-190:
				continue
			if line.kind==1 and not merged.is_empty():
				var prev: Dictionary = merged.back()
				var gap: int = line.start-prev.end
				if prev.kind==1 and absi(line.axis-prev.axis)<=40 and gap>=800 and gap<=1250:
					prev.doors.append({"at":roundi((line.start+prev.end)*.5)-prev.start,"kind":"open"})
					prev.end = line.end
					continue
			merged.append(line)
		for line in merged:
			var coords := [line.axis,line.start,line.axis,line.end] if vertical else [line.start,line.axis,line.end,line.axis]
			match line.kind:
				1:
					spec.walls.append(coords if line.doors.is_empty() else {"line":coords,"doors":line.doors})
				2:
					spec.halls.append(coords)
				3:
					if not spec.stairs.is_empty():
						return {"error":"只可标一条橙色上行梯轴线"}
					spec.stairs = coords
	if spec.walls.is_empty() and spec.halls.is_empty() and spec.stairs.is_empty():
		return {"error":"未识别到室内线条，请使用白底正交线稿并核对整图宽度"}
	var data := Templates.make("平面图草稿",roundi(width_m*1000),roundi(depth*1000),spec)
	return {"error":Templates.validate(data),"data":data}

# Collapse consecutive scanlines of the same stroke into one centreline.
static func _scan(mask: PackedByteArray,size: Vector2i,vertical: bool,mm: float) -> Array:
	var lines := []
	var stride := size.x if vertical else 1
	var rows := size.x if vertical else size.y
	var cols := size.y if vertical else size.x
	for row in rows:
		var start := 0
		var kind := 0
		var offset := row if vertical else row*size.x
		for col in cols+1:
			var pixel := mask[offset+col*stride] if col<cols else 0
			if pixel==kind:
				continue
			if kind!=0 and (col-start)*mm>=500:
				var found := false
				for i in range(lines.size()-1,-1,-1):
					var old: Dictionary = lines[i]
					if old.last==row-1 and old.kind==kind and absf(start*mm-old.start)<300 and absf(col*mm-old.end)<300:
						old.last = row
						old.axis = roundi((old.first+row+1)*.5*mm)
						found = true
						break
				if not found:
					lines.append({"start":roundi(start*mm),"end":roundi(col*mm),"kind":kind,"doors":[],
						"first":row,"last":row,"axis":roundi((row+.5)*mm)})
					if lines.size()>128:
						return lines
			kind = pixel
			start = col
	return lines
