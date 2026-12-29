@tool
class_name PCGBuildingInteriorGenerator
extends RefCounted

const Routes = preload("res://scripts/building/interior_routes.gd")
const MeshFactory = preload("res://scripts/building/building_mesh_factory.gd")
const MeshBuildUtil = preload("res://addons/pcg_shared/mesh_build_util.gd")

const SLAB_THICKNESS := 0.12
const WALL_THICKNESS := Routes.INSET
const COLUMN_SIZE := 0.16
const COLUMN_SPACING := 3.0
const MAX_STEP_RISE := Routes.MAX_RISE
const MAX_LEVEL_DELTA := 4.0

func build(section_resources: Array) -> Dictionary:
	var sections: Array[PCGBuildingFootprint] = []
	sections.assign(section_resources)
	var root := Node3D.new()
	root.name = "InteriorStructure"
	var triangle_count := 0
	var slab_count := 0
	var column_count := 0
	var connections := 0
	var materials := preload("res://addons/pcg_shared/pcg_material_access.gd").library()
	var material: Material = materials.solid(&"building/interior/slab", Color("9b927f"), 0.9)
	var column_material: Material = materials.solid(&"building/interior/column", Color("776f61"), 0.88)
	var step_material: Material = materials.solid(&"building/interior/steps", Color("a79a82"), 0.86)
	var wall_material: Material = materials.solid(&"building/interior/partitions",Color("b7cac6"),.92)
	var leaf_material: Material = materials.solid(&"building/interior/leaf",Color("ad6436"),.8)
	var flights := 0
	var warnings := PackedStringArray()
	var cuts := {}
	var reserved := []
	var hall_material: Material = materials.solid(&"building/interior/route",Color("449eae"),.86)
	for first_index in sections.size():
		for second_index in range(first_index + 1, sections.size()):
			var first := sections[first_index]
			var second := sections[second_index]
			var overlap := _largest_intersection(first.normalized_polygon(), second.normalized_polygon())
			var touching := overlap.is_empty()
			if touching:
				overlap = _safe_landing(first,second)
				if overlap.is_empty() and not _shared_landing(first.normalized_polygon(),second.normalized_polygon()).is_empty():
					warnings.append("%s / %s 无空闲通道" % [first.id,second.id])
			if overlap.is_empty():
				continue
			var seen: Dictionary = {}
			for level in first.floors:
				var elevation := first.ground_elevation + float(level) * first.floor_height
				var nearest := level if level<second.floors and absf(second.ground_elevation+level*second.floor_height-elevation)<=MAX_LEVEL_DELTA else _nearest_floor_level(second, elevation)
				if nearest < 0:
					continue
				var other_elevation := second.ground_elevation + float(nearest) * second.floor_height
				var delta := other_elevation - elevation
				if absf(delta) < 0.05 or absf(delta) > MAX_LEVEL_DELTA:
					continue
				var low := minf(elevation, other_elevation)
				var high := maxf(elevation, other_elevation)
				var key := "%d:%d" % [roundi(low * 1000.0), roundi(high * 1000.0)]
				if seen.has(key):
					continue
				seen[key] = true
				var flight := _through_wall(overlap,first,second,low,high,delta) if touching else _make_steps(overlap,low,high,false,delta)
				var steps: Array = flight.get("parts",[])
				if steps.is_empty():
					warnings.append("%s / %s 缺少错层楼梯空间" % [first.id,second.id])
					continue
				var cut: PackedVector2Array = flight.zone
				var upper := second if delta>0 else first
				var cut_key := "%s:%d" % [upper.id,roundi(high*1000)]
				if not cuts.has(cut_key):
					cuts[cut_key] = []
				cuts[cut_key].append(cut)
				if flight.has("entry"):
					cuts[cut_key].append(flight.entry)
					reserved.append(flight.entry)
				reserved.append(cut)
				var visual := MeshInstance3D.new()
				visual.name = "FloorSteps_%s_%s_%d" % [first.id, second.id, connections]
				visual.mesh = MeshBuildUtil.boxes(steps)
				visual.material_override = step_material
				visual.set_meta("structure_kind", &"floor_steps")
				visual.set_meta("from_elevation", low)
				visual.set_meta("zone",cut)
				visual.set_meta("folded",flight.get("folded",false))
				visual.set_meta("to_elevation", high)
				visual.set_meta("sections", [String(first.id), String(second.id)])
				root.add_child(visual)
				connections += 1
				triangle_count += MeshBuildUtil.triangle_count(visual.mesh)
	for section in sections:
		var routes := Routes.solve(section)
		if routes.error!="" or routes.warning!="":
			warnings.append("%s %s" % [section.id,routes.error+routes.warning])
		if routes.error!="":
			continue
		var polygon := section.normalized_polygon()
		var slab_parts := FootprintGeometryOps.wall_rooms(polygon,WALL_THICKNESS)
		for part_index in slab_parts.size():
			var slab_polygon: PackedVector2Array = slab_parts[part_index]
			if absf(PCGBuildingFootprint.signed_area(slab_polygon)) < 0.02:
				continue
			if PCGBuildingFootprint.signed_area(slab_polygon) < 0.0:
				slab_polygon.reverse()
			var slab_mesh: ArrayMesh
			for level in range(1, section.floors+int(Routes.Roof.attic(section))):
				var base := section.ground_elevation+level*section.floor_height
				var holes: Array = cuts.get("%s:%d" % [section.id,roundi(base*1000)],[]).duplicate()
				holes.append_array(Routes.Hangar.voids(routes.hangar,level*section.floor_height))
				var below: Dictionary = routes.levels[level-1].stair
				if not below.is_empty():
					holes.append(below.zone)
				slab_mesh = Routes.slab(slab_polygon,holes,SLAB_THICKNESS)
				if slab_mesh==null:
					warnings.append("%s 梯洞占满楼板" % section.id)
					continue
				var slab := MeshInstance3D.new()
				slab.set_meta("openings",holes)
				slab.set_meta("attic",level==section.floors)
				slab.name = "Floor_%s_%d_%d" % [section.id, part_index, level]
				slab.mesh = slab_mesh
				slab.material_override = material
				slab.position.y = section.ground_elevation + float(level) * section.floor_height - SLAB_THICKNESS
				slab.set_meta("structure_kind", &"floor_slab")
				slab.set_meta("section_id", section.id)
				slab.set_meta("floor", level)
				slab.set_meta("wall_inset", WALL_THICKNESS)
				slab.set_meta("elevation", section.ground_elevation + float(level) * section.floor_height)
				root.add_child(slab)
				slab_count += 1
				triangle_count += MeshBuildUtil.triangle_count(slab_mesh)
		for level in section.floors:
			var low := section.ground_elevation+level*section.floor_height
			var layout: Dictionary = routes.levels[level]
			if not layout.stair.is_empty():
				var flight: Dictionary = layout.stair
				var steps := Routes.flight_parts(flight,low,low+section.floor_height)
				triangle_count += _place(root,section,steps,"stair_flight",level,step_material)
				var stair := root.get_child(-1)
				stair.set_meta("folded",flight.get("folded",false))
				stair.set_meta("unit_size",Vector3(flight.width,section.floor_height,flight.a.distance_to(flight.b)))
				stair.set_meta("zone",flight.zone)
				flights += 1
			for index in layout.walls.size():
				triangle_count += _partition(root,section,layout.walls[index],level,index,low,wall_material,leaf_material)
			var strips := []
			for hall in layout.halls:
				strips.append_array(Routes.parts(hall,low,low+.027,false))
			if not strips.is_empty():
				triangle_count += _place(root,section,strips,"corridor",level,hall_material)
		var columns := _column_parts(section,reserved,false,routes.levels)
		if not columns.is_empty():
			var visual := MeshInstance3D.new()
			visual.name = "Columns_%s" % section.id
			visual.mesh = MeshBuildUtil.boxes(columns)
			visual.material_override = column_material
			visual.set_meta("structure_kind", &"column_grid")
			visual.set_meta("section_id", section.id)
			root.add_child(visual)
			column_count += columns.size()
			triangle_count += MeshBuildUtil.triangle_count(visual.mesh)
	# Use the exact cut meshes. A solid box over a stairwell blocks passage.
	for part in root.get_children():
		if part.get_meta("structure_kind") != &"corridor":
			part.create_trimesh_collision()
	root.set_meta("stair_flights",flights)
	root.set_meta("route_warnings",warnings)
	root.set_meta("slab_count", slab_count)
	root.set_meta("column_count", column_count)
	root.set_meta("floor_connection_count", connections)
	return {"root": root, "triangle_count": triangle_count, "connections": connections}

func _partition(root: Node3D, section: PCGBuildingFootprint, wall: Dictionary, level: int,
		index: int, low: float, material: Material, leaf_material: Material) -> int:
	var h := section.floor_height-(SLAB_THICKNESS if level+1<section.floors or Routes.Roof.attic(section) else 0.)
	var clear := minf(2.1,h-.10)
	var name := "Partition_%s_%d_%d" % [section.id,level,index]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for pier in wall.solid:
		surface.append_from(MeshFactory.extrude(pier,h),0,Transform3D.IDENTITY)
	var count := 0
	var axis: Vector2 = wall.axis
	var basis := Basis(Vector3.UP,-axis.angle())
	for i in wall.doors.size():
		var door: Dictionary = wall.doors[i]
		var center: Vector2 = (door.a+door.b)*.5
		var pos := Vector3(center.x,0.,center.y)
		var lintel := BoxMesh.new()
		lintel.size = Vector3(Routes.DOOR_WIDTH,h-clear,wall.width)
		surface.append_from(lintel,0,Transform3D(basis,pos+Vector3.UP*(clear+h)*.5))
		if door.kind=="leaf":
			var size := Vector3(Routes.DOOR_WIDTH,clear,.045)
			var panel := {"size":size,"center":pos+Vector3.UP*(low+clear*.5),"basis":basis}
			count += _place(root,section,[panel],"door_leaf",level,leaf_material)
			var leaf := root.get_child(-1)
			leaf.name = name+"_Door_%d" % i
			leaf.set_meta("unit_size",size)
			count += _door_trim(leaf,pos+Vector3.UP*low,basis,clear)
	var partition := MeshInstance3D.new()
	partition.mesh = surface.commit()
	partition.name = name
	partition.position.y = low
	partition.material_override = material
	partition.set_meta("structure_kind",&"partition")
	partition.set_meta("section_id",section.id)
	partition.set_meta("floor",level)
	partition.set_meta("use",section.interior_design.use)
	partition.set_meta("unit_size",Vector3(wall.a.distance_to(wall.b),h,wall.width))
	partition.set_meta("zone",wall.zone)
	var cuts := PackedStringArray()
	for door in wall.doors:
		cuts.append(str(roundi((door.a-wall.a).dot(axis)*1000)))
	partition.set_meta("opening_offsets",cuts)
	root.add_child(partition)
	return count+MeshBuildUtil.triangle_count(partition.mesh)

# Trim sits on the two wall faces. Only the closed panel blocks movement.
func _door_trim(leaf: Node,origin: Vector3,basis: Basis,h: float) -> int:
	var parts := []
	var w := Routes.DOOR_WIDTH
	for side in [-1.,1.]:
		var z: float = side*(Routes.PARTITION*.5+.012)
		for edge in [-1.,1.]:
			parts.append({"size":Vector3(.055,h,.024),"center":Vector3((w+.055)*.5*edge,h*.5,z)})
		parts.append({"size":Vector3(w+.11,.055,.024),"center":Vector3(0,h+.0275,z)})
		parts.append({"size":Vector3(.065,.16,.024),"center":Vector3(.38,.94,.034*side)})
		parts.append({"size":Vector3(.028,.028,.055),"center":Vector3(.38,.97,.066*side)})
		parts.append({"size":Vector3(.145,.026,.025),"center":Vector3(.32,.97,.09*side)})
	var trim := MeshInstance3D.new()
	trim.name = "DoorTrim"
	trim.transform = Transform3D(basis,origin)
	trim.mesh = MeshBuildUtil.boxes(parts)
	trim.material_override = preload("res://addons/pcg_shared/pcg_material_access.gd").library().solid(
		&"building/interior/door_trim",Color("414d53"),.55,.3)
	trim.set_meta("structure_kind",&"door_trim")
	leaf.add_child(trim)
	return MeshBuildUtil.triangle_count(trim.mesh)

func _place(root: Node3D,section: PCGBuildingFootprint,parts: Array,kind: String,level: int,material: Material) -> int:
	var node := MeshInstance3D.new()
	node.name = "%s_%s_%d" % [kind,section.id,level]
	node.set_meta("structure_kind",kind)
	node.set_meta("section_id",section.id)
	node.set_meta("floor",level)
	node.set_meta("use",section.interior_design.use)
	node.material_override = material
	node.mesh = MeshBuildUtil.boxes(parts)
	root.add_child(node)
	return MeshBuildUtil.triangle_count(node.mesh)

func _column_parts(section: PCGBuildingFootprint,zones: Array, anchored := false,plans := []) -> Array:
	# Galleries are cantilevered. No posts can stand in the clear span
	# or terminate over an entrance where the lower slab was cut.
	if Routes.Hangar.active(section): return []
	# Automatic infill posts belong to open plans only.
	var levels := {}
	for level in section.floors:
		if Routes.effective(section.interior_design,level).walls.is_empty():
			var blocked := zones.duplicate()
			if not plans.is_empty():
				blocked.append_array(plans[level].zones)
				if not plans[level].incoming.is_empty():
					blocked.append(Routes._padded(plans[level].incoming,Routes.LANDING).zone)
			if level==0:
				for m in section.mounts:
					if m.kind!="hangar_door_basic": continue
					var opening := preload("res://scripts/building/facade_mount.gd").transform_for(section.normalized_polygon(),m)
					var start := Vector2(opening.origin.x,opening.origin.z)
					var inward := -Vector2(opening.basis.z.x,opening.basis.z.z)
					var depth := FootprintGeometryOps.polygon_bounds(section.normalized_polygon()).size.length()
					blocked.append(Routes._strip(start,start+inward*depth,m.width*.001))
			levels[level] = blocked
	if levels.is_empty(): return []
	var polygon := section.normalized_polygon()
	if polygon.is_empty():
		return []
	var bounds := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		bounds = bounds.expand(point)
	var parts: Array = []
	var start := bounds.position + Vector2.ONE * 0.45
	var x: float = start.x if anchored else ceil(start.x / COLUMN_SPACING) * COLUMN_SPACING
	while x <= bounds.end.x - 0.45:
		var y: float = start.y if anchored else ceil(start.y / COLUMN_SPACING) * COLUMN_SPACING
		while y <= bounds.end.y - 0.45:
			var clear := true
			var center := Vector2(x,y)
			for i in polygon.size():
				var closest := Geometry2D.get_closest_point_to_segment(center,polygon[i],polygon[(i+1)%polygon.size()])
				if closest.distance_to(center)<WALL_THICKNESS+COLUMN_SIZE*sqrt(.5):
					clear = false
					break
			if clear and Geometry2D.is_point_in_polygon(Vector2(x, y), polygon):
				for level in levels:
					if _column_blocked(center,levels[level]): continue
					var height := section.floor_height - (SLAB_THICKNESS if level < section.floors - 1 else 0.0)
					parts.append({
						"size": Vector3(COLUMN_SIZE, height, COLUMN_SIZE),
						"center": Vector3(x, section.ground_elevation + float(level) * section.floor_height + height * 0.5, y),
					})
			y += COLUMN_SPACING
		x += COLUMN_SPACING
	# In a small fused section the only world-grid column may lie inside
	# the new stairwell. Try the same pitch anchored to the inset instead.
	if parts.is_empty() and not anchored and (not zones.is_empty() or not plans.is_empty()):
		return _column_parts(section,zones,true,plans)
	return parts

func _column_blocked(center:Vector2,zones:Array) -> bool:
	for zone in zones:
		if Geometry2D.is_point_in_polygon(center,zone):
			return true
		for i in zone.size():
			var q := Geometry2D.get_closest_point_to_segment(center,zone[i],zone[(i+1)%zone.size()])
			if q.distance_to(center)<.13:
				return true
	return false

func _nearest_floor_level(section: PCGBuildingFootprint, elevation: float) -> int:
	var nearest := -1
	var distance := INF
	for level in section.floors:
		var candidate := absf(section.ground_elevation + float(level) * section.floor_height - elevation)
		if candidate < distance:
			distance = candidate
			nearest = level
	return nearest

func _largest_intersection(first: PackedVector2Array, second: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	var best_area := 0.05
	for part in Geometry2D.intersect_polygons(first, second):
		var area := absf(PCGBuildingFootprint.signed_area(part))
		if area > best_area:
			best_area = area
			result = part
	return result

func _make_steps(overlap: PackedVector2Array,low: float,high: float,touching: bool,delta: float) -> Dictionary:
	var bounds := FootprintGeometryOps.polygon_bounds(overlap)
	var count := ceili((high-low)/MAX_STEP_RISE)
	var mid := bounds.get_center()
	var axes := [Vector2.RIGHT,Vector2.DOWN] if bounds.size.x>=bounds.size.y else [Vector2.DOWN,Vector2.RIGHT]
	if touching:
		# Shared landing runs from the lower section into the upper one.
		axes = [(overlap[0]-overlap[3]).normalized()*signf(delta)]
	else:
		for i in overlap.size():
			axes.append((overlap[(i+1)%overlap.size()]-overlap[i]).normalized())
	for axis in axes:
		for width in [.9,.58,.38]:
			for tread in [.28,.235,.20]:
				var half: Vector2 = axis*tread*count*.5
				var side: Vector2 = Vector2(-axis.y,axis.x)*width*.5
				var zone := PackedVector2Array([mid-half-side,mid+half-side,mid+half+side,mid-half+side])
				if not Geometry2D.clip_polygons(zone,overlap).is_empty():
					continue
				var route := {"a":mid-half,"b":mid+half,"width":width}
				return {"zone":zone,"parts":Routes.parts(route,low,high,true)}
	return {}

# Always choose the same opening when solving the two sides independently.
# Run into the taller storey, so its shared wall stays clear at the lower deck.
func _through_wall(pad:PackedVector2Array,first,second,low:float,high:float,delta:float) -> Dictionary:
	var upper = second if delta>0 else first
	var toward:Vector2 = (pad[0]-pad[3]).normalized()*signf(delta)
	var side := Vector2(-toward.y,toward.x)
	var mid := (pad[0]+pad[2])*.5
	var count := ceili((high-low)/MAX_STEP_RISE)
	var occupied := _blocked_zones(upper)
	for folded in [false,true]:
		var span := 1.88 if folded else .9
		for tread in [.26,.235,.21]:
			var length:float = (.48+ceili(count*.5)*tread) if folded else count*tread
			var offset := side*.49 if folded else Vector2.ZERO
			# The lower threshold bridges the wall thickness to the first step.
			var start := mid+toward*.22+offset
			var finish := start+toward*length
			var half := side*span*.5
			var zone := PackedVector2Array([start-half,finish-half,finish+half,start+half])
			var end := finish+toward*(.2 if folded else .8)
			var safe := PackedVector2Array([start-half,end-half,end+half,start+half])
			if not Geometry2D.clip_polygons(safe,upper.normalized_polygon()).is_empty(): continue
			if occupied.any(func(obstacle): return not Geometry2D.intersect_polygons(obstacle,safe).is_empty()): continue
			if folded:
				var exit_center := mid+side*.98
				var walk := PackedVector2Array([exit_center-side*.45+toward*.2,exit_center+side*.45+toward*.2,
					exit_center+side*1.3+toward*.2,exit_center+side*1.3+toward*1.2,exit_center-side*.45+toward*1.2])
				# Reserve a landing in front of the return flight, on the high side.
				var shift := toward*.98
				for k in zone.size(): zone[k] += shift
				start += shift
				finish += shift
				if not Geometry2D.clip_polygons(zone,upper.normalized_polygon()).is_empty() or not Geometry2D.clip_polygons(walk,upper.normalized_polygon()).is_empty(): continue
				if occupied.any(func(obstacle):return not Geometry2D.intersect_polygons(obstacle,zone).is_empty() or not Geometry2D.intersect_polygons(obstacle,walk).is_empty()): continue
			var route := {"a":start,"b":finish,"width":span,"folded":folded}
			var steps := Routes.flight_parts(route,low,high)
			var entry := mid+toward*(1.2 if folded else .22)
			steps.append_array(Routes.parts({"a":mid-toward*.20,"b":entry,"width":.90},low-.018,low,false))
			if folded:
				var inner := start-side*.04
				var outer := start-half
				return {"zone":zone,"parts":steps,"folded":true,"entry":PackedVector2Array([outer-toward*1.1,outer,inner,inner-toward*1.1])}
			zone[0] -= toward*.10
			zone[3] -= toward*.10
			return {"zone":zone,"parts":steps,"folded":false}
	return {}

func _blocked_zones(section) -> Array:
	var blocked := []
	var routes := Routes.solve(section)
	for level in routes.get("levels",[]):
		blocked.append_array(level.voids)
		for wall in level.walls: blocked.append(wall.zone)
		for hall in level.halls: blocked.append(hall.zone)
		if not level.stair.is_empty(): blocked.append(level.stair.zone)
	return blocked

func _safe_landing(first,second) -> PackedVector2Array:
	if String(first.id)>String(second.id):
		var reverse := _safe_landing(second,first)
		reverse.reverse()
		return reverse
	var blocked := _blocked_zones(first)+_blocked_zones(second)
	var a:PackedVector2Array = first.normalized_polygon()
	var b:PackedVector2Array = second.normalized_polygon()
	var pad := _shared_landing(a,b,blocked)
	if pad.is_empty(): return pad
	var base:float = first.ground_elevation+first.floor_height
	var target:float = second.ground_elevation+second.floor_height
	if mini(first.floors,second.floors)>1 and absf(target-base)>.05 and absf(target-base)<=MAX_LEVEL_DELTA:
		for attempt in 24:
			var result := _through_wall(pad,first,second,minf(base,target),maxf(base,target),target-base)
			if not result.is_empty(): return pad
			blocked.append(pad)
			pad = _shared_landing(a,b,blocked)
			if pad.is_empty(): break
	return pad

func _shared_landing(a: PackedVector2Array,b: PackedVector2Array,blocked := []) -> PackedVector2Array:
	for i in a.size():
		var p := a[i]
		var edge := a[(i+1)%a.size()]-p
		var axis := edge.normalized()
		for j in b.size():
			var c := b[j]-p
			var d := b[(j+1)%b.size()]-p
			if c.dot(axis)<=d.dot(axis) or absf(c.cross(axis))>.001 or absf(d.cross(axis))>.001:
				continue
			var low := maxf(0,minf(c.dot(axis),d.dot(axis)))
			var high := minf(edge.length(),maxf(c.dot(axis),d.dot(axis)))
			if high-low<1.25:
				continue
			var mid := p+axis*(low+high)*.5
			var normal := Vector2(-axis.y,axis.x)*1.36
			var w := axis*.6
			for step in range(1+floori((high-low-1.2)/.4)):
				for sign_dir in [-1,1]:
					var center:Vector2 = mid+axis*(step*.2*sign_dir)
					var pad := PackedVector2Array([center-w-normal,center+w-normal,center+w+normal,center-w+normal])
					var clear := true
					for zone in blocked:
						if not Geometry2D.intersect_polygons(zone,pad).is_empty():
							clear = false
							break
					if clear:
						return pad
	return PackedVector2Array()

func shared_passages(section: PCGBuildingFootprint,sections: Array) -> Array:
	var out := []
	var poly := section.normalized_polygon()
	for other in sections:
		if section==other:
			continue
		var offset: float = other.ground_elevation-section.ground_elevation
		var bottom := maxf(0.,offset)
		var top := minf(section.height(),offset+other.height())
		if top-bottom<1.8:
			continue
		var other_poly: PackedVector2Array = other.normalized_polygon()
		if not _largest_intersection(poly,other_poly).is_empty():
			# Clip each wall to the other room's clear interior. Parallel
			# perimeter walls must stay closed even on an aligned overlap.
			for room in FootprintGeometryOps.wall_rooms(other_poly,WALL_THICKNESS):
				for i in poly.size():
					var a := poly[i]
					var b := poly[(i+1)%poly.size()]
					for segment in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([a,b]),room):
						var u := a.distance_to(segment[0])
						var v := a.distance_to(segment[-1])
						var low := maxf(.23,minf(u,v))
						var high := minf(a.distance_to(b)-.23,maxf(u,v))
						if high-low<1.0:
							continue
						var center := (low+high)*.5
						var width := minf(.58,(high-low)*.5)
						out.append({"edge_index":i,"s0":center-width,"s1":center+width,"y0":bottom,
							"y1":top,"depth":WALL_THICKNESS,"overlap":true})
			continue
		var pad := _safe_landing(section,other)
		if pad.is_empty():
			continue
		var mid := (pad[0]+pad[2])*.5
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i+1)%poly.size()]
			if Geometry2D.get_closest_point_to_segment(mid,a,b).distance_to(mid)>.002:
				continue
			var s := a.distance_to(mid)
			var width := minf(.58,minf(s,a.distance_to(b)-s)-.2)
			if width<.35:
				continue
			out.append({"edge_index":i,"s0":s-width,"s1":s+width,"y0":bottom,
				"y1":top,"depth":WALL_THICKNESS})
	return out
