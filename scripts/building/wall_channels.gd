@tool
extends RefCounted

# UV = metres along the facade and up, UV2 = local decal coordinates.
# Color RGBA reserves detail, weathering, deco and opacity respectively.
# Chart space is local to the face, not a lightmap atlas.
static func finish(source: ArrayMesh, charts: PackedVector2Array, mask: Color) -> ArrayMesh:
	if source.get_surface_count()==0:
		return source
	var arrays := source.surface_get_arrays(0)
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colors := PackedColorArray()
	colors.resize(v.size())
	colors.fill(mask)
	var tangents := PackedFloat32Array()
	tangents.resize(4*v.size())
	# Wall emitters emit unshared triangle corners, including opening reveals.
	for i in range(0,v.size(),3):
		var du := uv[i+1]-uv[i]
		var dv := uv[i+2]-uv[i]
		var determinant := du.cross(dv)
		var edge := v[i+1]-v[i]
		var other := v[i+2]-v[i]
		var u := (edge*dv.y-other*du.y)*signf(determinant)
		var w := (other*du.x-edge*dv.x)*signf(determinant)
		var n := normals[i]
		var tangent := u.slide(n).normalized()
		if tangent.length_squared()<.5:
			tangent = n.cross(Vector3.RIGHT if absf(n.x)<.95 else Vector3.UP).normalized()
		var sign_value := -1.0 if n.cross(tangent).dot(w)<0 else 1.0
		for k in range(i,i+3):
			tangents[k*4] = tangent.x
			tangents[k*4+1] = tangent.y
			tangents[k*4+2] = tangent.z
			tangents[k*4+3] = sign_value
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV2] = charts
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh

static func chart(uv: PackedVector2Array, out: PackedVector2Array, size: Vector2) -> void:
	for i in range(out.size(),uv.size()):
		out.append((uv[i]/size).clamp(Vector2.ZERO,Vector2.ONE))

static func trim_charts(uv: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for start in range(0,uv.size(),6):
		var bounds := Rect2(uv[start],Vector2.ZERO)
		for i in range(start,start+6):
			bounds = bounds.expand(uv[i])
		for i in range(start,start+6):
			out.append((uv[i]-bounds.position)/bounds.size.max(Vector2(.00001,.00001)))
	return out
