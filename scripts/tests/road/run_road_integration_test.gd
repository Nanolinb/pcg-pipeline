extends SceneTree

# Standalone cross-module integration runner (does not conflict with subtask runners):
# godot --headless --path . -s scripts/tests/road/run_road_integration_test.gd

const IntegrationCases = preload("res://scripts/tests/road/integration_cases.gd")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var report: Dictionary = IntegrationCases.run()
	for line in report.get("perf", []):
		print("ROAD_INTEGRATION_PERF: " + String(line))
	for failure in report.failures:
		printerr("ROAD_INTEGRATION_FAIL: ", failure)
	print("ROAD_INTEGRATION: %s checks=%d failed=%d" % ["PASS" if report.failures.is_empty() else "FAIL", report.checks, report.failures.size()])
	quit(0 if report.failures.is_empty() else 1)
