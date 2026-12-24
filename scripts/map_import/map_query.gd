extends VBoxContainer
const CACHE := "user://map-overture.geojson"
var cache_path := CACHE
var fields := []
var host
var pid := -1
var path := ""
var started := 0
var action := Button.new()

func setup(panel):
	host = panel
	var row := GridContainer.new()
	row.columns = 2
	add_child(row)
	for name in ["经度","纬度","宽度 m","深度 m"]:
		var label := Label.new()
		label.text = name
		row.add_child(label)
		var field := LineEdit.new()
		field.text = "320" if fields.size()>=2 else ""
		field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(field)
		fields.append(field)
	action.text = "查询 Overture · WGS84"
	action.tooltip_text = "联网获取建筑与道路，仅使用输入范围。初次运行需 uv 和网络。"
	add_child(action)
	action.pressed.connect(query)
	var offline := Button.new()
	offline.text = "打开上次在线查询 · 离线副本"
	offline.pressed.connect(restore)
	add_child(offline)
	set_process(false)

func query():
	if pid>0:
		stop()
		host.notice.text = "已取消查询"
		return
	var exe := OS.get_environment("HOME").path_join(".local/bin/uv")
	if not FileAccess.file_exists(exe):
		exe = "/opt/homebrew/bin/uv"
	if not FileAccess.file_exists(exe):
		exe = "uv"
	path = ProjectSettings.globalize_path("user://map-%s-%s.json" % [OS.get_process_id(),Time.get_ticks_usec()])
	var args := PackedStringArray(["run",ProjectSettings.globalize_path("res://tools/map_query.py"),path])
	for field in fields:
		if not field.text.strip_edges().is_valid_float():
			host.notice.text = "请输入经度、纬度和范围"
			return
		args.append(str(field.text.to_float()))
	pid = OS.create_process(exe,args)
	if pid<=0:
		host.notice.text = "无法启动 uv，仍可选择离线文件"
		return
	started = Time.get_ticks_msec()
	action.text = "取消在线查询"
	host.notice.text = "查询建筑和地面道路中…"
	set_process(true)

func stop():
	if pid>0 and OS.is_process_running(pid):
		OS.kill(pid)
	pid = -1
	set_process(false)
	action.text = "查询 Overture · WGS84"

func _exit_tree():
	stop()

func _process(_dt):
	if pid<=0: return
	if Time.get_ticks_msec()-started>=120000:
		stop()
		host.notice.text = "查询超时，请打开离线副本"
		return
	if OS.is_process_running(pid):
		return
	stop()
	if not FileAccess.file_exists(path):
		host.notice.text = "查询超时或依赖不可用，原方案未修改"
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	DirAccess.remove_absolute(path)
	if not data is Dictionary or data.has("error"):
		host.notice.text = str(data.get("error","查询失败")) if data is Dictionary else "查询失败"
		return
	accept(data)

func accept(data):
	if not data is Dictionary or not data.get("features") is Array or data.features.is_empty():
		host.notice.text = "范围内没有建筑，保留当前预览和离线副本"
		return
	host.load_data(data,"Overture Maps · "+str(data.get("release","")))
	if not host.src.rows.is_empty():
		var result = PCGAtomicStore.new().save(cache_path,JSON.stringify(data,"",true,true))
		if result.error!="": host.notice.text = result.error

func restore():
	if not FileAccess.file_exists(cache_path):
		host.notice.text = "尚无离线副本"
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(cache_path))
	if not data is Dictionary or not data.get("features") is Array:
		host.notice.text = "离线副本损坏"
		return
	host.load_data(data,"Overture Maps · "+str(data.get("release","")))
	host.filename.text = "离线 · "+host.filename.text
