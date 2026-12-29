extends RefCounted

static func keys(data: Variant,required: Array) -> String:
	if not data is Dictionary or data.size()!=required.size():
		return "契约字段数量不匹配"
	for key in required:
		if not data.has(key):
			return "缺少契约字段 "+key
	return ""

static func vec3(value: Variant) -> Vector3:
	if value is Vector3:
		return value
	if value is Array and value.size()==3:
		return Vector3(float(value[0]),float(value[1]),float(value[2]))
	return Vector3.INF

static func vec_array(value: Vector3) -> Array:
	return [value.x,value.y,value.z]

static func text_array(value: Variant) -> PackedStringArray:
	if value is PackedStringArray:
		return value
	if value is Array:
		return PackedStringArray(value)
	return PackedStringArray()

static func valid_id(value: String) -> bool:
	return not value.is_empty() and value.length()<=128 and value==value.validate_filename().replace(" ","_")

static func save(path: String,kind: String,payload: Dictionary) -> String:
	var document := {"format_version":1,"kind":kind,"payload":payload}
	return PCGAtomicStore.new().save(path,JSON.stringify(document,"\t",true,true)).error

static func read(path: String,kind: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if not parsed is Dictionary or parsed.get("format_version")!=1 or parsed.get("kind")!=kind or not parsed.get("payload") is Dictionary:
		return {"error":"Recipe 文档格式或版本不兼容"}
	return {"error":"","payload":parsed.payload}
