# ROAD-PILOT-01 · 道路模块独立开发任务书

2026-12-30 · 交付对象为「PCG管道 / 道路模块」的独立开发 Agent。主线 Agent 负责公共接口和最终集成。当前批次只允许一位道路负责人写代码。转交同事时先核对分支状态和认领人，已合入的工作只需复验。

## 目标与范围

在不加载建筑工作台的测试环境中独立编辑道路，验证道路拓宽后的建筑退让，并让拖楼、移墙和加层复用同一套道路占用判断。沿用 v0.18.1 的操作方式和旧档。第一批只做阶段 0、1、2。道路 Port、机库接路、路口拓扑、寻路和车辆模拟留到后续。

| 阶段 | 唯一执笔人 | 基线与工作区 | 允许改动 |
|---|---|---|---|
| 0 公共契约 | 主线 Agent | e131aba → codex/road-host-contract，pcg-road-host-contract | scripts/building/road_host.gd、契约测试、门禁与项目文档 |
| 1 独立道路，2 影响求解 | Kimi Code 道路 Agent | 阶段 0 合入后的最新 origin/main → codex/road-module-pilot，pcg-road-module-pilot | scripts/modules/road/、scripts/tests/road/、docs/component_docs/road_module.md、docs/changelog.md 的独立任务条目 |
| 2 工作台接线与发布 | 主线 Agent | 与道路分支同基线，独立集成工作区 | 工作台、road_controller.gd 兼容层、建筑侧校验、联合测试、文档与门禁登记 |

任务分支由集成人建好。运行 git status -sb 和 git rev-parse HEAD 核对实际 SHA。只在分配的工作区写入，禁止改原工程、主线、其他 Agent 工作区、公共枚举、资产、地图导入、存档、版本或编辑历史。依赖变动先联系集成人。独立测试使用内存方案和唯一临时目录。

## 交付给道路 Agent 的接口

阅读 AGENTS.md、scripts/building/road_host.gd、ground_road.gd 和现有 road_controller.gd。新文件放在 scripts/modules/road/，无需重写路面网格。禁止依赖完整工作台、建筑内部数据或场景节点路径。

1. road_solver.gd 提供静态 solve(state: Dictionary, road: PCGGroundRoad, policy: String) -> Dictionary 和 intersects_polygon(polygon: PackedVector2Array, road: PCGGroundRoad, top: float = INF) -> bool。后者供建筑反查与宿主复验共用，包含端点贴近长墙的情形。世界坐标 XZ 平面，Y 向上，单位米。沿用净距 0.6 m。高架逐段按两端最低标高与建筑顶高保守比较。
2. road_editor.gd 独立完成草稿建路、复制已有道路续编、节点增删和标高修改、取消。保留稳定 ID，删除节点后最少两个点，逐点标高与平面点同步。不得写入正式资源。把接线所需方法和调用示例交给集成人。
3. road_panel.gd 独立构建道路二级操作和属性面板，复用当前按钮文案与样式。通过信号或回调通知宿主。可参考 building_workbench.gd 中 _build_road_inspector 及菜单的 road 页面。控件不能争用全局输入。独立场景可直接启动，演示无建筑绘路、选路、编辑和预览。
4. 至少包含一个独立无界面测试入口 scripts/tests/road/run_road_module.gd，打印 ROAD_MODULE: PASS 或失败并返回非零退出码。附独立窗口使用说明、性能数据、日志和截图路径。

### 只读候选输入

state.version 为 1，revision 是宿主修订号。buildings 是数组，每项含 id（StringName）、polygon（PackedVector2Array）、base、top、protected_reason（空字符串表示可自动移动）、inferred（推测建筑）。roads 是 PCGGroundRoad 副本数组。site.barriers 是禁建区及道路退距多边形数组，site.growth 是生长范围数组。与候选同 ID 的旧道路由候选替代。不要依赖快照中对象的数组下标作为 ID。

### 输出示例

```gdscript
# 可退让
{"moves": {&"house_a": Vector2(0, 3.5)}, "conflicts": []}
# 有冲突，禁止应用
{"moves": {}, "conflicts": [{"building": &"house_b", "reason": "已连接廊桥"}]}
```

protect 只报告。retreat 沿远离道路方向尝试，replan 扩展方向。两种自动移动均保护手动门窗、附着、人工室内、来源锁和廊桥，含融合来源分区。只移动相交建筑，按稳定顺序核对其余道路、邻楼、禁建区和推测楼生长范围。无解时说明具体原因。宿主重新校验候选、锁与版本，过期时要求重新预览，失败不提交。删除道路不自动还原历史楼位。

## 验收与交付

- 独立测试空场景、仅主体、旧道路缺省标高、相同 ID 续编、无效节点、取消、宽 6 米改 12 米、双楼退让、锁定一楼、另一条路阻挡、禁建区、净空和重复求解。对比相同规模样例的计算耗时，报告机器、样本数和测试口径。
- 主线 Agent 联验拖楼、编辑外墙、加层碰高架、过期预览、失败零修改、撤销重做、删路、保存重开及导入保护。检查非目标对象未变和预览残留。运行架构检查、双工程门禁及真实窗口用例。
- 仅暂存允许范围。用 git diff --cached --check 核对，推送任务分支，提交 SHA、改动清单、启动命令、测试、截图、限制和回退步骤。禁止直接合入 main。集成人逐项预检后接线，验收失败留在任务分支修复。合入后通过独立 revert 回退，不强推。

```sh
export GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot
"$GODOT_BIN" --headless --path . --import
"$GODOT_BIN" --headless --path PipeWeaver --import
"$GODOT_BIN" --headless -s scripts/tests/road/run_road_module.gd
git diff --cached --check
git push -u origin HEAD:refs/heads/codex/road-module-pilot
```
