extends SceneTree

const Check = preload("res://scripts/building/interior_room_check.gd")
const Routes = preload("res://scripts/building/interior_routes.gd")
const Templates = preload("res://scripts/building/interior_templates.gd")
var failures := 0
var checks := 0

func _initialize():
	call_deferred("run")

func expect(value: bool,label: String):
	checks += 1
	if not value:
		failures += 1
		printerr("ROOM_CHECK_FAIL: ",label)

func shell(size := Vector2(12,10)) -> PCGBuildingFootprint:
	var f := PCGBuildingFootprint.new()
	f.id = &"Rooms"
	f.polygon = PackedVector2Array([Vector2.ZERO,Vector2(size.x,0),size,Vector2(0,size.y)])
	f.floors = 1
	f.floor_height = 3.
	return f

func run():
	var empty := shell()
	expect(Check.inspect_solution(empty,Routes.solve(empty)).ok,"open floor is not a missing-door room")
	var back := shell(Vector2(10,8))
	back.interior_design = {"use":"housing","stairs":[],"halls":[],"walls":[{"line":[5000,180,5000,7820],"doors":[{"at":4000,"kind":"leaf"}]}]}
	var solved := Routes.solve(back)
	expect(solved.error=="","back-to-back room layout solves")
	var back_check := Check.inspect_solution(back,solved)
	expect(back_check.missing_doors.is_empty() and back_check.off_hall_doors.size()==1,"door not facing a hall is distinct from missing door")
	var enclosed := shell()
	enclosed.interior_design = {"use":"housing","stairs":[],"halls":[[1000,2500,11000,2500]],"walls":[
		[6000,4000,11000,4000],[11000,4000,11000,9000],
		[6000,9000,11000,9000],[6000,4000,6000,9000]]}
	solved = Routes.solve(enclosed)
	expect(solved.error=="","enclosed layout solves "+solved.error)
	var checked := Check.inspect_solution(enclosed,solved)
	expect(checked.missing_doors.size()==1,"closed room detected")
	expect(not checked.repair_points.is_empty(),"safe repair candidate detected")
	var original: Dictionary = enclosed.interior_design.duplicate(true)
	var repaired := Check.repair(enclosed)
	expect(repaired.error=="" and repaired.repaired==1,"one deterministic repair")
	expect(repaired.room_check.ok,"repaired room has a door facing the hall")
	expect(enclosed.interior_design==original,"repair does not mutate source")
	enclosed.interior_design = repaired.spec
	expect(Check.inspect_solution(enclosed,Routes.solve(enclosed)).ok,"repaired data solves and rechecks")
	var preset: Dictionary = Templates.presets()[0]
	var fitted := Templates.fit(preset,shell(Vector2(19,10)))
	expect(fitted.error=="" and fitted.has("room_check"),"template fit exposes room quality")
	print("ROOM_CHECK: %s checks=%d failed=%d" % ["PASS" if failures==0 else "FAIL",checks,failures])
	quit(0 if failures==0 else 1)
