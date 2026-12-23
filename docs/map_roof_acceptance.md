# 顶视图地图导入与屋顶结构

2026-12-24 · Godot 4.6.2 · Apple M3 Pro · 独立分支 `codex/district-workbench`

## 从六栋样例开始

1. 在 macOS 双击根目录的 `街区工坊.command`。终端可运行 `bash tools/launch_workbench.sh building`。
2. 在左侧顶视小窗下打开「导入地图」，选择「试用六类屋顶示例」。示例预选替换。想保留当前建筑时切换到追加，先检查坐标是否重叠。
3. 在右栏点击「预估资产变化」，查看构件数、规格和屋面面积，再点「应用到顶视图」。整批修改可用 ⌘/Ctrl+Z 撤销。
4. 选择前排右侧的机库，在左栏「屋顶结构」中改拱高和方向。用横线或竖线拆分屋面。切换「整片屋顶」可合并。选后排双坡建筑，查看橙色梯位，进入室内工具可编辑顶层上行梯。
5. 在「资产需求」查看库存、任务和缺项。屋面面积、楼板和跨翼台阶另列。没有确认进入方案的候选不会形成任务。

![六类屋顶](screenshots/roof-gallery.png)

[导入窗口](screenshots/map-import.png) · [屋顶编辑器](screenshots/roof-editor.png) · [地图用法](component_docs/map_import.md) · [屋顶用法](component_docs/roof.md) · [资产预测](component_docs/plan_assets.md)

## 阶段覆盖及限制

| 阶段 | 当前可验证的内容 | 仍需核对或扩展 |
|---|---|---|
| 01 本地导入 | GeoJSON、平面选取、追加、替换、原始来源、撤销重做、保存重开 | 建议使用有稳定 ID 的建筑专用图层。无 ID 时几何摘要会随坐标变化 |
| 02 内院错层 | 单内院分带、四翼保留院心、9 m 单层、18 层办公、2.2 m 错层楼梯与门洞 | 多内院、任意环互转、复杂跨院桥和跨翼折返梯仍需人工核对 |
| 03 坐标查询 | WGS84 + Overture Maps，矩形、多边形、道路闭合块连续选择，单栋排除或简单矩形裁切 | 高德坐标需先转换。未提供 Google 或高德底图直连。波士顿 320 × 320 m 查询快照解析 73 个候选、1 个待核对、1 个道路闭合块，未整区试建 |
| 04 图片 | 明暗阈值、图宽与两点定标、已有布局尝试自动对齐、两对点校准、macOS 本机识别显式标注 | 自动测试使用高反差合成图。没有真实卫星图的识别率，原图改名或重新提取会影响身份匹配，恢复草稿需核对选择 |
| 05 增量 | 来源 ID、重叠校验、逐项保护、删除保留、三种补全模式、禁建范围、重复导入无新增 | 四种用途采用固定的尺寸与层高建议。禁建框在本次预览内生效。融合或关联对象保守跳过，拆合与歧义留待人工核对 |
| 06 屋顶 | 六种屋型、坡向、脊高、出檐、总高与层高锁、碰撞、同高合并、正交凹角和手动横竖切分 | 单栋一条分界，分区共用参数。坡顶暂停平顶挂件。出檐仅限单片，未做复杂交接处水密性验证 |
| 07 阁楼 | 封闭、挑空、带洞楼板、逐级全宽净空、出口前 1.2 m、手绘梯保护、自动换位与冲突阻断 | 净高按 2 m 检查。阁楼按翼独立求解。未覆盖全楼角色寻路、复杂障碍联动和实机通关 |
| 08 资产 | 导入前后对比、实际屋面面积、阁楼板、跨翼楼梯、缓存复用、绑定及缺失 LOD 回退 | 道路设施、独立管线和完整贴图预算未计入。真实回填沿用原有受限挂点 |

## 如何复测

在隔离的索引副本中冷导入主工程与 PipeWeaver，执行 `bash tools/run_gate.sh`。另用图形 Godot 运行 `scripts/tests/run_*.gd` 中的 8 组回归，并运行 `uv run --python 3.12 tools/test_district_mcp.py`。测试工具会在测试目录生成临时文件。

地图和屋顶测试在真实工作台窗口使用合成鼠标事件、控件信号和方法调用。没有进行人工鼠标连贯操作验收。轮廓、融合与室内的既有测试保留原有输入路径。启动器测试在各窗口启动 22 帧后自动退出。对比前一阶段，无界面日志中的历史退出资源释放提示保持一致。

性能复测命令如下，去掉 `--headless` 可测图形窗口。

```sh
PCG_BENCH_N=500 /usr/bin/time -l /Applications/Godot.app/Contents/MacOS/Godot --headless -s scripts/tests/run_map_benchmark.gd
```

## 性能

样本由 12 × 10 m 单层拱顶仓库组成，间距一致。改一栋为两层并检查最后一栋节点复用。图形窗口为 1440 × 900。计时包含原生方案提交，不包括网络下载、图片 OCR 和外部美术制作。旋转相机预热 6 帧后测 20 帧，单轮数据仅用于回归参考。100 栋起，180 m 外隐藏室内和标准附着显示，仅影响远景显示。首次应用为同步操作，大街区会短暂阻塞窗口。

| 栋数 | 解析 ms | 草稿 ms | 首次提交 ms | 增量比对 ms | 更新提交 ms | 中位帧时 ms | P95 ms | 峰值 RSS MiB |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 10 | 0.23 | 0.43 | 76.62 | 1.21 | 22.20 | 8.21 | 14.67 | 403 |
| 100 | 1.75 | 3.78 | 736.05 | 9.99 | 60.95 | 7.67 | 14.91 | 579 |
| 500 | 8.71 | 25.12 | 4243.68 | 55.52 | 262.69 | 21.50 | 23.61 | 1377 |

## 回归记录

无界面 21 组通过。图形 8 组通过。街区 MCP 通过。已测试临时移除 LOD1 后原绑定记录仍保留，重新应用显示时恢复白盒。下面摘录通过标记，保留可复核的计数。

```text
GATE_PASS: project versions
GATE_PASS: architecture guard
GATE_PASS: Surface Component headless smoke
GATE_PASS: building plan workbench
GATE_PASS: footprint curve editing
GATE_PASS: interior levels and wall visibility
GATE_PASS: interior templates
GATE_PASS: wall panel unit data
GATE_PASS: native plan and L1 integration
GATE_PASS: local GeoJSON import
GATE_PASS: district workbench
GATE_PASS: skybridge network
GATE_PASS: PipeWeaver headless smoke
GATE_PASS: PipeWeaver preset catalog
GATE_PASS: edit command contract
GATE_PASS: surface host contract
GATE_PASS: asset task window UI
GATE_PASS: mesh inspector contract
GATE_PASS: standard asset publishing
GATE_PASS: asset standardization window UI
GATE_PASS: shared addon cold-import spike
GATE_PASS: all headless checks passed
DISTRICT_GUI_CHECKS: 30 failed: 0
FUSED_BUILDING_GRAPHICAL_RESULT: PASS sections=2 floors=3/6 min=4
OUTLINE_TEST: PASS checks=2113 failed=0
INTERIOR_LEVELS: PASS checks=3797 failed=0
INTERIOR_TEMPLATES: PASS checks=15333 failed=0
PLAN_INTEGRATION_CHECKS 97 failed 0
PLAN_INTEGRATION: PASS
MAP_IMPORT: PASS checks=100
INTERIOR_LEVELS: PASS checks=3805 failed=0
INTERIOR_TEMPLATES: PASS checks=15337 failed=0
MAP_IMPORT: PASS checks=100
DISTRICT_MCP: PASS
OUTLINE_TEST: PASS checks=2115 failed=0
PLAN_INTEGRATION_CHECKS 119 failed 0
PLAN_INTEGRATION: PASS
WALL_PANEL_GRAPHICAL_RESULT: PASS checks=15
```
