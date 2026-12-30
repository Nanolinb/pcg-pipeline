extends SceneTree

const SolverCases = preload("res://scripts/tests/road/solver_cases.gd")
const EditorCases = preload("res://scripts/tests/road/editor_cases.gd")
const PanelCases = preload("res://scripts/tests/road/panel_cases.gd")
const DemoScene = preload("res://scripts/modules/road/demo_road_module.tscn")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var demo := DemoScene.instantiate()
	root.add_child(demo)
	var demo_ready: bool = demo.editor.current()!=null
	demo.free()
	var suites := {
		"solver":SolverCases.run(),
		"editor":EditorCases.run(),
		"panel":PanelCases.run(),
		"demo":{"checks":1,"failures":[] if demo_ready else ["independent demo ready"]}
	}
	var checks := 0
	var failures := []
	for suite in suites:
		var report: Dictionary = suites[suite]
		checks += int(report.checks)
		for failure in report.failures:
			failures.append("%s: %s" % [suite,failure])
	var solver: Dictionary = suites.solver
	print("ROAD_MODULE_PERF: %d solves in %.6f s (%.3f ms/solve), two-building retreat snapshot" % [solver.samples,solver.seconds,solver.seconds*1000./maxi(1,solver.samples)])
	if failures.is_empty():
		print("ROAD_MODULE: PASS · %d checks" % checks)
		quit(0)
	else:
		for failure in failures:
			printerr("ROAD_MODULE_FAILURE: %s" % failure)
		printerr("ROAD_MODULE: FAIL · %d checks · %d failures" % [checks,failures.size()])
		quit(1)
