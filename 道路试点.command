#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ -z "${GODOT_BIN:-}" ]]; then
  GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot
  if [[ ! -x "$GODOT_BIN" ]]; then
    GODOT_BIN="$(command -v godot4 || command -v godot || true)"
  fi
fi
if [[ -z "$GODOT_BIN" ]]; then
  echo "请安装 Godot 4 或指定 GODOT_BIN。" >&2
  exit 1
fi
if [[ ! -f .godot/global_script_class_cache.cfg ]]; then
  "$GODOT_BIN" --headless --path . --import
fi
exec "$GODOT_BIN" --path . "$@" res://scripts/modules/road/road_module_demo.tscn
