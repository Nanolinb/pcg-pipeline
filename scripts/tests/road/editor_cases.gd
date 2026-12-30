extends RefCounted

const Editor = preload("res://scripts/modules/road/road_editor.gd")

static func road(id := &"road") -> PCGGroundRoad:
	var road := PCGGroundRoad.new()
	road.id = id
	road.points = PackedVector2Array([Vector2(-5,0),Vector2(5,0)])
	road.heights = PackedFloat32Array([1.,2.])
	road.width = 6.
	return road

static func expect(report: Dictionary,condition: bool,label: String) -> void:
	report.checks += 1
	if not condition: report.failures.append(label)

static func run() -> Dictionary:
	var report := {"checks":0,"failures":[]}
	var editor := Editor.new()
	var source := road()
	var started := editor.start_new(source)
	expect(report,started.is_empty() and editor.is_new() and editor.current().id==source.id,"new draft stable id")
	expect(report,editor.current()!=source,"current is isolated duplicate")
	expect(report,editor.finish().ok,"valid new finish")
	expect(report,editor.set_width(12.)=="" and editor.current().width==12.,"width edit")
	expect(report,editor.set_node_height(1,8.)=="" and editor.current().point_height(1)==8.,"node height edit")
	expect(report,editor.move_node(0,Vector2(-8,2))=="" and editor.current().points[0]==Vector2(-8,2),"move node")
	expect(report,editor.add_node(Vector2(12,0),3.)=="" and editor.current().points.size()==3,"add node")
	expect(report,editor.add_node(Vector2(12.1,0),3.)!="","reject close node")
	expect(report,editor.current().points.size()==3,"invalid add preserves draft")
	expect(report,editor.delete_node(2)=="" and editor.current().points.size()==2,"delete node")
	expect(report,editor.delete_node(-1)!="" and editor.current().points.size()==2,"reject invalid node index")
	expect(report,editor.delete_node(0)!="" and editor.current().points.size()==2,"refuse fewer than two")
	editor.edit_existing(source)
	expect(report,not editor.is_new() and editor.current().id==source.id and editor.current().width==6.,"edit existing preserves id")
	editor.set_width(10.)
	expect(report,source.width==6.,"original resource not modified")
	var restored := editor.cancel()
	expect(report,restored.width==6. and restored.points.size()==2,"cancel returns original copy")
	expect(report,editor.current()==null,"cancel clears active draft")
	var another := Editor.new()
	another.start_new(road(&"new"))
	expect(report,another.cancel()==null,"cancel new returns null")
	var missing := Editor.new()
	expect(report,missing.set_width(4.)!="","missing draft rejected")
	var invalid := Editor.new()
	invalid.start_new(road())
	invalid.set_width(-1.)
	expect(report,not invalid.finish().ok,"invalid finish rejected")
	expect(report,invalid.current()!=null,"failed finish keeps draft")
	var signaled := Editor.new()
	var previews := {"changed":0,"canceled":0}
	signaled.preview_changed.connect(func(_road): previews.changed += 1)
	signaled.preview_canceled.connect(func(): previews.canceled += 1)
	signaled.start_new(road())
	signaled.set_width(8.)
	signaled.cancel()
	expect(report,previews.changed==2 and previews.canceled==1,"preview signals")
	return report
