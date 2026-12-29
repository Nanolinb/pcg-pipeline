@tool
extends RefCounted

# The opening belongs to the facade, but the gallery is a section-wide
# constraint. All consumers derive it from the same saved dimensions.
const DEFAULT_WIDTH := 2400
const SIDE_GAP := .15
const INSET := .18

static func crosses(f,m:Dictionary) -> bool:
	return m.kind=="hangar_door_basic" and (m.height+m.sill)*.001>f.floor_height-.15+.0001

static func active(f) -> bool:
	for m in f.mounts:
		if crosses(f,m): return true
	return false

static func width_mm(f) -> int:
	for m in f.mounts:
		if m.has("gallery_mm"): return int(m.gallery_mm)
	return DEFAULT_WIDTH

static func solve(f) -> Dictionary:
	var out := {"error":"","core":[],"entrances":[]}
	if not active(f): return out
	var poly:PackedVector2Array = f.normalized_polygon()
	var width := width_mm(f)*.001
	# Start at the inside face so the editable width excludes wall thickness.
	var skin := FootprintGeometryOps.wall_rooms(poly,INSET)
	if skin.is_empty(): return {"error":"无法建立机库内墙"}
	var inset := Geometry2D.offset_polygon(skin[0],-width,Geometry2D.JOIN_MITER)
	if inset.size()!=1 or absf(PCGBuildingFootprint.signed_area(inset[0]))<1.:
		return {"error":"挑空区过小或分离，请减小回廊宽度或扩大建筑"}
	var core:PackedVector2Array = inset[0]
	out.core.append(core)
	for m in f.mounts:
		if m.kind!="hangar_door_basic": continue
		var start := poly[m.edge]
		var axis := (poly[(m.edge+1)%poly.size()]-start).normalized()
		var inward := -axis.orthogonal()
		var center:Vector2 = start+axis*(m.at*.001)
		var side:Vector2 = axis*(m.width*.0005+SIDE_GAP)
		var front := center-inward*.05
		var back := center+inward*(INSET+width+.25)
		var channel := PackedVector2Array([front-side,front+side,back+side,back-side])
		if Geometry2D.intersect_polygons(channel,core).is_empty():
			return {"error":"机库门无法接通挑空区，请移门或减小回廊宽度"}
		out.entrances.append({"zone":channel,"head":(m.sill+m.height)*.001})
	return out

# A slab sits immediately below its floor elevation. Leave room for the
# lintel; upper floors above the door retain the complete perimeter.
static func voids(space:Dictionary,elevation:float) -> Array:
	var zones:Array = space.core.duplicate()
	for item in space.entrances:
		if elevation<item.head+.15-.0001: zones.append(item.zone)
	return zones
