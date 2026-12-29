# v0.17.0 发布验证 · 2026-12-29

## 范围

合入地图与屋顶分支，交付室内门洞检查、墙面自定义附着、七组折叠菜单、正式地面道路和槽位最小纵向闭环。远期风格化外部组件与 Deco 目标见 `docs/plans/新目标与交互优化_2026-12-29.md`，不属于本版完成项。

## 自动验证

- 命令：`GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot ./tools/run_gate.sh`
- 结果：`GATE_PASS: all headless checks passed`，完整日志 `headless_gate.log`。
- 新增专项：建筑 174、墙面附着 23、门洞 11、道路 19、槽位闭环 24；室内模板 15333 项保持通过。
- 架构检查、共享内核冷导入、PipeWeaver、L0/L1 和既有地图/屋顶/廊桥回归均包含在全量门禁中。

## 真实图形输入

- 命令：`/Applications/Godot.app/Contents/MacOS/Godot --path . -s scripts/tests/run_v017_graphical_test.gd`
- 环境：Godot 4.6.2，Apple M3 Pro，OpenGL Compatibility。
- 结果：`V017_GRAPHICAL: PASS failures=[]`，日志 `graphical_input.log`。
- 覆盖：主视图点击放置工业大门、黄色手柄真实拖宽、一次撤销/重做；顶视图逐点道路、右键完成、退让应用和撤销/重做；折叠组展开/收起。
- 截图：`wall_attach.png`、`ground_road_and_groups.png`，已逐张读取核对。

## 使用入口

- 室内模板：选择建筑 →「室内与模板」→「室内布局模板」→ 查看门洞摘要，必要时「自动补齐朝向通道的门洞」。
- 机库大门：「立面附着组件」→「放置 · 工业机库大门」→ 点墙；拖动青色位置、黄色宽高手柄，或右侧输入数值。
- 道路：「地面道路与场地」→「绘制地面道路」→ 顶视逐点、右键完成 → 选策略预览 → 无冲突后应用。
- 槽位闭环：以 `scripts/contracts/slot_pipeline.gd` 和 `G3A_SlotLoop` 为当前程序契约入口，尚未另做完整生产 UI。

## 已知边界

- 自定义大门是墙面附着和自动组件避让，不是任意布尔开洞或室内外贯通证明。
- 门洞检查是二维局部质量检查，不等于全楼三维寻路；复杂残间可能需要手改。
- 地面道路不是完整 RoadGraph，不含高架/隧道拓扑、自动路口、车辆寻路或地块生成。
- 槽位闭环是最小纵向切片；完整 Socket/Port、文件收件 UI、组合件、路径网络、依赖升级和样本工作台仍待后续版本。
- 本轮未重新测量城市规模性能，也未对全部既有地图样本重新做人工通关；相关历史结果保留在原发布报告中。
