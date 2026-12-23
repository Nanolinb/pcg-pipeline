extends VBoxContainer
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
	if OS.is_process_running(pid) and Time.get_ticks_msec()-started<120000:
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
	host.load_data(data,"Overture Maps · "+str(data.get("release","")))
