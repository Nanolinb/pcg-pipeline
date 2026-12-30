# ROAD-PILOT-01 道路独立开发及联合验收

2026-12-30 · 阶段 0、1、2 · 保持 v0.18.1 和原方案格式

## 两分钟复现

从仓库根目录双击「道路试点.command」或用 Godot 4 打开 `scripts/modules/road/road_module_demo.tscn`。演示在内存中运行，切换样例将重置方案和历史。

| 操作 | 应看到的结果 | 图形证据 |
|---|---|---|
| 选「样例 · 双楼退让」，从「已有道路」选 main_road，策略设为「相交建筑退让」，宽度从 6 米调至 12 米 | 两栋退让，零冲突。点「更新道路」后，撤销一次可复原路宽和两栋楼 | [双楼预览](https://github.com/Nanolinb/pcg-pipeline/blob/main/reports/release_verification/road-pilot-integration/04_two_building_retreat_preview.png) |
| 选「样例 · 加一栋锁定楼」，重复刚才的拓宽操作 | 第三栋显示地图来源已锁定，不能更新，另两栋也不写入 | [锁定冲突](https://github.com/Nanolinb/pcg-pipeline/blob/main/reports/release_verification/road-pilot-integration/03_locked_building_conflict.png) |
| 在正式工作台「道路」页绘制一条穿过无保护建筑的道路 | 保护模式显示橙色冲突，退让模式显示青色目标，应用前楼位不变 | [保护](https://github.com/Nanolinb/pcg-pipeline/blob/main/reports/release_verification/road-pilot-integration/road_conflict.png) · [退让](https://github.com/Nanolinb/pcg-pipeline/blob/main/reports/release_verification/road-pilot-integration/road_retreat_preview.png) |

正式工作台支持保存和重开。反向试验可把楼拖入路面，或把高架下的楼加高到侵入道路净空。工作台应拒绝冲突改动并保留原方案。删路不自动复原曾退让的楼位。

## 分工与交付

- [任务书](https://github.com/Nanolinb/pcg-pipeline/blob/main/docs/plans/ROAD-PILOT-01.md)以 `e131aba` 为起点，主线集成人先交付 `0202c8b`。I1/M1 约定米制坐标、稳定 ID、只读快照、修订检查和整批提交。
- Kimi Code 使用独立工作区和 `codex/road-module-pilot` 分支，提交 `920ecbf`。负责草稿、求解、面板、轻量演示和专项测试。
- 交接补充由主线集成人唯一执笔，在 `integration/road-pilot` 的 pcg-road-integration 工作区复核接管六个本地文件。它们是 road_module.gd、road_module_demo.gd 及场景、integration_cases.gd 和两个集成测试入口。保留原工作区，不纳入临时测试草稿。
- 主线接线 `3c5e045` 负责工作台、道路控制器、宿主、路面网格、屋面校验、菜单状态、启动脚本和联合测试。修正端点截面朝向、Esc 后拖拽残留和提交前重复生成预览，加入锁定对照入口。
- 后续派单建议同时约定面板信号、取消行为、统一演示入口。交付附 git 跟踪文件清单，集成人只依赖可在独立检出中运行的提交。任务卡与本次结果分别保留。

## 测试与限制

先按 AGENTS.md 导入两个工程，再从仓库根目录运行下列命令。图形用例需本机窗口，截图按进程和运行时间隔离。

```sh
export GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot
python3 tools/check_architecture.py
tools/run_gate.sh
"$GODOT_BIN" --rendering-method gl_compatibility -s scripts/tests/road/run_road_module_graphical_test.gd
for test in road_usability_graphical_test road_workbench_graphical_test v017_graphical_test road_link workbench_menu; do
  "$GODOT_BIN" --rendering-method gl_compatibility -s "scripts/tests/run_$test.gd" || exit 1
done
```

- 架构检查通过，双工程门禁 36 组通过。其中道路宿主 12 项、独立模块 56 项、集成 78 项、工作台联动 21 项、策略 19 项、三维道路 17 项、导入 11 项、易用性 15 项。含旧档标高、手改来源、禁建区、过期预览、移动与移墙回滚、加层、屋脊、撤销重做和保存重开。
- 独立图形窗口 26 项和菜单 94 项通过。工作台道路、易用性、门洞与道路组合用例复验通过。门洞高度拖拽和随后两次菜单切换曾在同一轮失败，原代码单独连续复跑三次均通过，原因未确认。部分无界面测试退出时仍有 Godot RID、ObjectDB 资源释放告警。
- [同机对照日志](https://github.com/Nanolinb/pcg-pipeline/blob/main/reports/release_verification/road-pilot-integration/comparison.log)使用 Apple M3 Pro、Godot 4.6.2。48 栋楼、4 条路、16 栋相交，道宽 14 米、退让策略。预热 3 次后取 30 次均值。原 `e131aba` 的 RoadController 为 11.276 ms，集成后含宿主校验的预览为 9.868 ms，单独求解为 3.133 ms。仅为该样例的 CPU 用时，不含渲染，不能外推到大街区。
- 本次没有接入道路 Port、路口拓扑、车辆或寻路。回退时先备份方案，在独立分支按逆序 revert 本批文档、接线和道路模块提交，保留兼容接口，验证新旧方案可重开后再合入。禁止强推。
