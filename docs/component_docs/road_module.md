# 道路模块 · ROAD-PILOT-01 阶段 1 / 2

## 目标

在不加载建筑工作台的前提下，提供可独立启动的道路编辑、已有道路续编和建筑影响求解。道路使用稳定 `StringName` ID，世界平面为 XZ、Y 轴向上，单位为米；预览和编辑只操作资源副本，正式方案仍由主线宿主校验并提交。

### 先试一次道路拓宽

1. 安装 Godot 4 后，在 Mac 上双击仓库根目录的「道路试点.command」。也可用 Godot 打开 `res://scripts/modules/road/road_module_demo.tscn`。样例只改内存，换样例会清空本次撤销记录。
2. 点「样例 · 双楼退让」，从「已有道路」选 `main_road`，把策略设为「相交建筑退让」，宽度从 6 改为 12 米。预览应为两栋退让、零冲突。点「更新道路」，再点「撤销」，道路与两栋楼一起恢复。
3. 点「样例 · 加一栋锁定楼」，重复上一步。第三栋楼被地图来源锁定，面板说明原因，禁止整次更新。选「样例 · 无建筑自由绘路」可自由绘制。
4. 需要保存方案时进入正式工作台「道路」页。可在[验收记录](https://github.com/Nanolinb/pcg-pipeline/blob/main/reports/release_verification/road-pilot-integration/README.md)对照预览截图和测试命令。

### 轻量演示与操作

在仓库根目录运行：

```sh
export GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot
"$GODOT_BIN" --path . res://scripts/modules/road/demo_road_module.tscn
```

1. 启动后直接进入绘路状态。在主视图左键放置至少两个节点；右键或「完成绘制并预览」结束放置。
2. 绘制前可设置道路类型、宽度和新节点标高。类型包括地面、服务、步行和高架道路。
3. 选择影响策略：「保护已有建筑」只报告冲突；「相交建筑退让」沿远离道路方向求解；「重排可移动建筑」增加候选方向。点「预览道路影响」查看青色退让目标或橙色冲突，再点「创建道路」或「更新道路」。任何草稿变化都会作废旧预览。
4. 已保存道路在主视图中持续显示。结束编辑后可直接点击路面，或从「已有道路」下拉列表选择，以原 ID 续编。青色手柄调平面位置，黄色手柄调高度；也可输入节点标高或删除选中节点，道路至少保留两个节点。
5. `Esc` 取消新建或结束已有道路编辑；「删除整条道路」删除当前已保存道路。删除道路不会反向恢复此前已经移动的建筑。
6. `B` 添加或移除两栋演示建筑，用于检查保护冲突和退让效果。演示使用内存数据，不保存正式方案。

### 宿主集成桥与集成演示（集成方补充）

`road_module.gd` 在不加载建筑工作台的情况下连接本模块与既有 `RoadHost`：

- `solve`、`intersects` 及对应 `*_callable` 暴露静态求解；`plan_state` 从 `PCGBuildingPlan` 取得只读快照。
- `preview_plan` 返回包含 `ok`、`moves`、`moved`、`conflicts` 和候选 `plan` 的正式方案预览；`preview_state` 对纯字典快照提供同样的预检。
- `commit_plan` 通过 `RoadHost` 复核候选、保护状态、修订号与提交回调；`next_road_id` 生成未使用的稳定道路 ID，`apply_v0181_focus` 统一面板按钮焦点行为。

集成方可启动 `res://scripts/modules/road/road_module_demo.tscn`。该演示包含空场景、双楼退让与锁定楼样例、撤销/重做，并通过正式方案和 `RoadHost` 提交；它与上述轻量 `demo_road_module.tscn` 并存，分别用于最小交互验证和宿主契约验证。

### 求解接口

`scripts/modules/road/road_solver.gd` 提供：

```gdscript
static func solve(state: Dictionary, road: PCGGroundRoad, policy: String) -> Dictionary
static func intersects_polygon(polygon: PackedVector2Array, road: PCGGroundRoad, top: float = INF) -> bool
```

- `state.version` 必须为 `1`。输入包含 `revision`、`buildings`、`roads`、`site.barriers` 和 `site.growth`，字段遵循 `docs/plans/ROAD-PILOT-01.md`。
- 返回 `{"moves": Dictionary, "conflicts": Array}`。`moves` 以建筑稳定 ID 保存建议位移；存在冲突时宿主必须拒绝应用。
- 道路净距为 `0.6 m`，覆盖道路端点贴近长墙、宽度变化、旧道路共享 `elevation` 和逐节点标高。高架按每段两端较低标高与建筑顶高保守比较。
- 只处理相交建筑，按稳定 ID 顺序检查邻楼、其他道路、禁建区和推测建筑生长范围。候选求解同时检查终点和整段位移路径，避免跳过路径中的障碍。
- `protected_reason` 非空的建筑始终保留；`protect` 策略不提出位移。求解不修改输入快照、道路或原建筑多边形。

### 草稿与面板接口

`road_editor.gd` 提供 `start_new`、`edit_existing`、`set_width`、`set_kind`、`set_node_height`、`move_node`、`add_node`、`delete_node`、`finish`、`cancel`、`current`、`original`、`is_new`。已有道路续编保留 ID；取消已有编辑返回原道路副本，取消新建返回 `null`；无效输入保留草稿。`preview_changed(road)` 和 `preview_canceled` 供演示或宿主刷新视图。

`road_panel.gd` 通过 `setup(editor, host_state)` 注入草稿编辑器和宿主快照，通过 `show_roads`、`show_preview`、`refresh`、`select_node` 更新界面。宿主连接以下信号：

- `road_preview_requested(road, policy)`：请求只读影响预览。
- `road_apply_requested(road, policy)`：请求宿主重新校验并提交。
- `road_delete_requested(road_id)`：请求按稳定 ID 删除。
- `edit_canceled`：取消或结束当前编辑。

面板发出应用信号不代表正式提交成功。修订号、保护状态、冲突、撤销、存档和局部重建均由主线集成 Agent 在宿主侧复核。

### 边界

主线工作台负责提交、撤销、存档、导入保护与拖楼、移墙、加层校验。RoadGraph、路口拓扑、建筑道路 Port、寻路和车辆模拟留待后续。

## 修改记录

### 2026-12-30 · 主线接入与双向联验

主线 `3c5e045` 接入道路面板与宿主，增加三种样例和启动脚本，修正取消编辑后的拖拽状态与路面朝向，补充撤销、过期预览、重载及高架净空检查。架构检查、36 组门禁、独立窗口 26 项和工作台图形检查通过。[查看验收记录](https://github.com/Nanolinb/pcg-pipeline/blob/main/reports/release_verification/road-pilot-integration/README.md)。

### 2026-12-30 · 独立道路模块与影响求解

- 新增道路求解器、草稿编辑器、属性面板和独立三维演示；复用既有 `road_generator.gd` 与 `road_gizmos.gd`，未重写路面网格。
- 支持同 ID 续编、节点增删、逐点标高、取消、整条删除、保护/退让/重排预览，以及已保存道路在主视图持续显示和直接点选。
- 草稿变化后必须重新预览；冲突拒绝应用。应用后清理临时影响节点，取消或删除后清理状态文本。
- 专项测试入口：`"$GODOT_BIN" --headless --path . --quit-after 60 -s scripts/tests/road/run_road_module.gd`。
- 最终结果为 `ROAD_MODULE: PASS · 56 checks`，覆盖空场景、保护、端点近墙、旧标高、宽度变化、双楼退让、锁定建筑、另一道路及位移路径阻挡、禁建区、高架净空、重复求解、编辑器、面板和演示启动。
- 性能口径：Apple M3 Pro，Godot 4.6.2，两栋建筑退让快照连续求解 100 次，总计 `0.006420 s`，平均 `0.064 ms/次`；仅为该小型样例的本地结果，不代表大型街区预算。
- 真实 OpenGL 窗口完成创建、保护冲突、退让预览、应用、结束后持续显示、主视图二次选路和整条删除。最终日志无脚本错误。
- 上述记录对应道路分支 `920ecbf`。交付时只运行模块专项，主线复验的[截图和结果](https://github.com/Nanolinb/pcg-pipeline/blob/main/reports/release_verification/road-pilot-integration/README.md)单独归档。

### 2026-12-30 · 宿主集成桥交接

Kimi 本地另有宿主桥、带撤销的样例及两套集成测试。集成人在独立工作区复核并接入其中六个文件，统一由主线负责公共接线和完整门禁。独立求解、宿主预览和旧控制器的耗时分开统计。
