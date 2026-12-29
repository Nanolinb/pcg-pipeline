#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
exec ./tools/launch_workbench.sh district
