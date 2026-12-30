#!/usr/bin/env bash
set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT_BIN="${GODOT_BIN:-}"

if [[ -z "$GODOT_BIN" ]]; then
	if command -v godot >/dev/null 2>&1; then
		GODOT_BIN="$(command -v godot)"
	elif command -v godot4 >/dev/null 2>&1; then
		GODOT_BIN="$(command -v godot4)"
	elif [[ -x /Applications/Godot.app/Contents/MacOS/Godot ]]; then
		GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot
	else
		printf 'GATE_FAIL: Godot executable not found; set GODOT_BIN\n' >&2
		exit 1
	fi
fi
export GODOT_BIN

failures=0

run_test() {
	local name="$1"
	shift
	printf '\nGATE_BEGIN: %s\n' "$name"
	if "$@"; then
		printf 'GATE_PASS: %s\n' "$name"
	else
		local code=$?
		printf 'GATE_FAIL: %s (exit=%d)\n' "$name" "$code" >&2
		failures=$((failures + 1))
	fi
}

run_logged_test() {
	local name="$1"
	local marker="$2"
	shift 2
	printf '\nGATE_BEGIN: %s\n' "$name"
	local output
	local code=0
	output="$("$@" 2>&1)" || code=$?
	printf '%s\n' "$output"
	if [[ "$code" -eq 0 ]] && grep -q "$marker" <<<"$output" && ! grep -q "SCRIPT ERROR:" <<<"$output"; then
		printf 'GATE_PASS: %s\n' "$name"
	else
		printf 'GATE_FAIL: %s (exit=%d, missing marker=%s)\n' "$name" "$code" "$marker" >&2
		failures=$((failures + 1))
	fi
}

run_versions() {
	python3 - "$ROOT_DIR" <<'PY'
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])
versions = {}
for project in (root / "project.godot", root / "PipeWeaver" / "project.godot"):
    text = project.read_text()
    match = re.search(r'^config/version="([^"]+)"', text, re.M)
    if match is None:
        raise SystemExit(f"GATE_FAIL: missing config/version in {project}")
    versions[project] = match.group(1)
if len(set(versions.values())) != 1:
    raise SystemExit(f"GATE_FAIL: version mismatch: {versions}")
for project, version in versions.items():
    print(f"GATE_VERSION: {project} = {version}")
PY
}

run_test "project versions" run_versions
run_test "architecture guard" python3 "$ROOT_DIR/tools/check_architecture.py"
run_logged_test "Surface Component headless smoke" "PCG_SMOKE_TEST_PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_smoke_test.gd
run_logged_test "building plan workbench" "BUILDING_TEST_RESULT: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_building_test.gd
run_logged_test "workbench menu" "WORKBENCH_MENU: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_workbench_menu.gd
run_logged_test "custom wall attachments" "WALL_ATTACH: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_wall_attach_test.gd
run_logged_test "footprint curve editing" "OUTLINE_TEST: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_outline_test.gd
run_logged_test "interior levels and wall visibility" "INTERIOR_LEVELS: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_interior_levels_test.gd
run_logged_test "interior templates" "INTERIOR_TEMPLATES: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_interior_templates_test.gd
run_logged_test "room door and hall checks" "ROOM_CHECK: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_room_check_test.gd
run_logged_test "road host contract" "ROAD_HOST: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_road_host.gd
run_logged_test "standalone road module" "ROAD_MODULE: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/road/run_road_module.gd
run_logged_test "road module host integration" "ROAD_INTEGRATION: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/road/run_road_integration_test.gd
run_logged_test "road and building integration" "ROAD_LINK: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_road_link.gd
run_logged_test "ground road policies" "ROAD_TEST: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_road_test.gd
run_logged_test "3D road and elevated supports" "ROAD_3D: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_road_3d_test.gd
run_logged_test "external road import" "ROAD_IMPORT: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_road_import_test.gd
run_logged_test "road editing usability" "ROAD_USABILITY: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_road_usability_test.gd
run_logged_test "slot production loop" "SLOT_LOOP: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_slot_loop_test.gd
run_logged_test "room editing" "ROOM_EDITING: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_room_editing.gd
run_logged_test "facade mounts" "FACADE_MOUNT: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_facade_mount.gd
run_logged_test "wall panel unit data" "WALL_PANEL_TEST_RESULT: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_wall_panel_test.gd
run_logged_test "native plan and L1 integration" "PLAN_INTEGRATION: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_plan_integration.gd
run_logged_test "local GeoJSON import" "MAP_IMPORT: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_map_import.gd
run_logged_test "map acceptance" "MAP_ACCEPTANCE: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_map_acceptance.gd
run_logged_test "district workbench" "DISTRICT_RESULT: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_district_test.gd
run_logged_test "skybridge network" "SKYBRIDGE_TEST_RESULT: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_skybridge_test.gd
run_logged_test "PipeWeaver headless smoke" "PIPE_SMOKE_PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR/PipeWeaver" res://tests/pipeweaver_smoke.tscn
run_logged_test "PipeWeaver preset catalog" "PRESET_CATALOG_RESULT: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR/PipeWeaver" res://tests/pipe_preset_catalog_test.tscn
run_logged_test "edit command contract" "EDIT_CMD_RESULT: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_edit_command_test.gd
run_logged_test "surface host contract" "HOST_TEST_RESULT: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_surface_host_test.gd
run_logged_test "asset task window UI" "ASSET_TASK_RESULT: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_asset_task_window_test.gd
run_logged_test "mesh inspector contract" "MESH_RESULT: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s addons/pcg_shared/tests/mesh_inspector_check.gd
run_logged_test "standard asset publishing" "STD_ASSET_RESULT: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_standard_asset_test.gd
run_logged_test "asset standardization window UI" "L1_STD_RESULT: PASS" "$GODOT_BIN" --headless --path "$ROOT_DIR" -s scripts/tests/run_asset_standardization_window_test.gd
run_test "shared addon cold-import spike" "$ROOT_DIR/tools/run_shared_addon_spike.sh"

if [[ "$failures" -ne 0 ]]; then
	printf '\nGATE_FAIL: %d test group(s) failed\n' "$failures" >&2
	exit 1
fi

printf '\nGATE_PASS: all headless checks passed\n'
printf 'GATE_NOTE: graphical input, screenshots and performance require the documented local graphical run\n'
