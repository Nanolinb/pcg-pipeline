extends RefCounted

const Solver = preload("res://scripts/modules/road/road_solver.gd")

static func road(id := &"road") -> PCGGroundRoad:
	var road := PCGGroundRoad.new()
	road.id = id
	road.points = PackedVector2Array([Vector2(-12,0),Vector2(12,0)])
	road.heights = PackedFloat32Array([0.,0.])
	road.width = 6.
	return road

static func building(id: StringName,center: Vector2,size := Vector2(6,6),top := 2.6,protected_reason := "",inferred := false) -> Dictionary:
	var rect := Rect2(center-size*.5,size)
	return {"id":id,"polygon":PackedVector2Array([rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)]),
		"base":0.,"top":top,"protected_reason":protected_reason,"inferred":inferred}

static func state(buildings := [],roads := []) -> Dictionary:
	return {"version":1,"revision":"test","buildings":buildings,"roads":roads,"site":{"barriers":[],"growth":[]}}

static func expect(result: Dictionary,condition: bool,label: String) -> void:
	result.checks += 1
	if not condition:
		result.failures.append(label)

static func run() -> Dictionary:
	var report := {"checks":0,"failures":[],"seconds":0.,"samples":0}
	var empty := Solver.solve(state(),road(),"retreat")
	expect(report,empty.moves.is_empty() and empty.conflicts.is_empty(),"empty scene")
	var one := state([building(&"house",Vector2.ZERO)])
	var protected := Solver.solve(one,road(),"protect")
	expect(report,protected.moves.is_empty() and protected.conflicts.size()==1,"protect only reports")
	var long_wall := PackedVector2Array([Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)])
	expect(report,Solver.intersects_polygon(long_wall,road()),"endpoint near long wall")
	var old := road()
	old.kind = "elevated"
	old.elevation = 8.
	old.heights = PackedFloat32Array()
	expect(report,not Solver.intersects_polygon(long_wall,old,2.) and Solver.intersects_polygon(long_wall,old,10.),"legacy shared elevation")
	var narrow := state([building(&"house",Vector2(6,4.2),Vector2(1,1))])
	expect(report,not Solver.intersects_polygon(narrow.buildings[0].polygon,road()),"width 6 clear")
	var wide := road(); wide.width = 12.
	expect(report,Solver.intersects_polygon(narrow.buildings[0].polygon,wide),"width 12 intersects")
	var two := state([building(&"a",Vector2.ZERO),building(&"b",Vector2(12,0))])
	var retreated := Solver.solve(two,road(),"retreat")
	expect(report,retreated.moves.size()==2 and retreated.conflicts.is_empty(),"two buildings retreat")
	var locked := state([building(&"locked",Vector2.ZERO,Vector2(6,6),2.6,"地图来源已锁定"),building(&"free",Vector2(12,0))])
	var locked_result := Solver.solve(locked,road(),"replan")
	expect(report,locked_result.moves.has(&"free") and not locked_result.moves.has(&"locked"),"protected building preserved")
	var blocked_road := road(&"other")
	blocked_road.points = PackedVector2Array([Vector2(-12,5),Vector2(12,5)])
	var other := state([building(&"a",Vector2.ZERO)],[blocked_road])
	var blocked := Solver.solve(other,road(),"retreat")
	expect(report,not blocked.conflicts.is_empty() and blocked.moves.is_empty(),"another road blocks retreat")
	var barrier := state([building(&"a",Vector2.ZERO)])
	barrier.site.barriers = [PackedVector2Array([Vector2(-5,3),Vector2(5,3),Vector2(5,16),Vector2(-5,16)])]
	expect(report,not Solver.solve(barrier,road(),"retreat").conflicts.is_empty(),"barrier blocks candidate")
	var high := road(); high.kind = "elevated"; high.heights = PackedFloat32Array([9.,9.])
	expect(report,not Solver.intersects_polygon(long_wall,high,2.),"elevated above building")
	var ground := road()
	expect(report,Solver.intersects_polygon(long_wall,ground,3.),"ground intersects building")
	var repeat_a := Solver.solve(two,road(),"retreat")
	var repeat_b := Solver.solve(two,road(),"retreat")
	expect(report,JSON.stringify(repeat_a)==JSON.stringify(repeat_b),"deterministic repeat")
	var invalid := Solver.solve(state(),road(),"invalid")
	expect(report,not invalid.conflicts.is_empty(),"invalid policy rejected")
	var original_polygon: PackedVector2Array = two.buildings[0].polygon.duplicate()
	Solver.solve(two,road(),"retreat")
	expect(report,two.buildings[0].polygon==original_polygon,"source polygon not mutated")
	var started := Time.get_ticks_usec()
	for index in 100:
		Solver.solve(two,road(),"retreat")
	report.samples = 100
	report.seconds = maxf((Time.get_ticks_usec()-started)/1000000.,.000001)
	return report
