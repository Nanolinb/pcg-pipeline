#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="${1:-building}"
GODOT_BIN="${GODOT_BIN:-}"

if [[ -z "$GODOT_BIN" ]]; then
	if command -v godot >/dev/null 2>&1; then
		GODOT_BIN="$(command -v godot)"
	elif command -v godot4 >/dev/null 2>&1; then
		GODOT_BIN="$(command -v godot4)"
	elif [[ -x /Applications/Godot.app/Contents/MacOS/Godot ]]; then
		GODOT_BIN="/Applications/Godot.app/Contents/MacOS/Godot"
	else
		printf '未找到 Godot；请安装 Godot 或设置 GODOT_BIN。\n' >&2
		exit 1
	fi
fi

case "$MODE" in
	district|building)
		if [[ ! -s "$ROOT_DIR/.godot/global_script_class_cache.cfg" ]]; then
			"$GODOT_BIN" --headless --path "$ROOT_DIR" --import
		fi
		set -- --path "$ROOT_DIR" "$ROOT_DIR/scenes/building_workbench.tscn"
		;;
	pipe)
		if [[ ! -s "$ROOT_DIR/PipeWeaver/.godot/global_script_class_cache.cfg" ]]; then
			"$GODOT_BIN" --headless --path "$ROOT_DIR/PipeWeaver" --import
		fi
		set -- --path "$ROOT_DIR/PipeWeaver" res://scenes/main.tscn
		;;
	surface)
		set -- --path "$ROOT_DIR" "$ROOT_DIR/scenes/main.tscn"
		;;
	editor)
		set -- --editor --path "$ROOT_DIR"
		;;
	*)
		printf '用法：%s [district|building|surface|pipe|editor]\n' "$0" >&2
		exit 64
		;;
esac

exec "$GODOT_BIN" "$@"
