# 顶视图地图导入与屋顶结构

2026-12-29 · Godot 4.6.2 · Apple M3 Pro · 独立分支 `codex/district-workbench`

## 本轮试用 · 双院工坊与无梯位小楼

1. 打开「导入地图 → 本地地图 / 图片」并选择 [courtyards.geojson](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/assets/map_samples/courtyards.geojson)。示例包含双院工坊、拱顶沿街仓库、门卫室和办公楼。建议在空方案试用，确认替换会改变当前方案。
2. 选择住宅街区作为缺失数据的参考。右侧出现「无梯位时按单层估算」，只影响缺少层数和高度依据且自动梯无解的新增楼栋。橙点表示门卫室。关闭勾选可查看采用样本层数的结果。若有确切数据，在源文件填写 levels、eave_height 或 height。
3. 双院工坊的两处内院边界错开 5 mm。拆分楼翼、修改一翼层高、保存重开并重组。外轮廓未改动时保留原边编号和整栋参数，已改的楼翼继续使用当前值。实际房间断开的窄颈和极尖转角仍会标注待核对。

![双院样例导入预览](screenshots/map-courtyards.png)

## 从六栋样例开始

1. 在 macOS 双击根目录的 `街区工坊.command`。终端可运行 `bash tools/launch_workbench.sh building`。
2. 在左侧顶视小窗下打开「导入地图」，选择「试用六类屋顶示例」。示例预选替换。想保留当前建筑时切换到追加，先检查坐标是否重叠。
3. 在右栏点击「预估资产变化」，查看构件数、规格和屋面面积，再点「应用到顶视图」。整批修改可用 ⌘/Ctrl+Z 撤销。
4. 选择前排右侧的机库，在左栏「屋顶结构」中改拱高和方向。在图中拖直线拆分屋面，点选区域设置屋型，按 Shift 重画选中分界。切换「整片屋顶」可合并。选后排双坡建筑，查看橙色梯位，进入室内工具可编辑顶层上行梯。
5. 在「资产需求」查看库存、任务和缺项。屋面面积、楼板和跨翼台阶另列。没有确认进入方案的候选不会形成任务。

![六类屋顶](screenshots/roof-gallery.png)

[导入窗口](screenshots/map-panel.png) · [混合屋顶](screenshots/roof-zones.png) · [资产需求](screenshots/asset-forecast.jpg) · [地图用法](component_docs/map_import.md) · [屋顶用法](component_docs/roof.md) · [资产预测](component_docs/plan_assets.md)

## 八阶段复验

本轮从同一 Git 索引导出独立副本，冷导入主工程及 PipeWeaver。22 组无界面、9 组原生窗口、街区 MCP 和三种启动入口通过。下表列出实测边界。人工输入、外部地图和关卡通关仍需按项目复核。

| 阶段 | 复验结果 | 适用范围和限制 |
|---|---|---|
| 01 本地导入 | 合法楼栋与自交轮廓分开处理。预览取消、追加、替换、撤销重做、旧轮廓和带手柄方案保存重开通过。错误按来源编号记录 | 建议保留源文件稳定 ID。缺失 ID 时按原始坐标计算，重描可能变更编号 |
| 02 内院与错层 | 52 × 36 m 双内院保留净面积 1632 m²，拆为 5 翼，连续拆组两次后桥端坐标、历史和存档一致。另测单层 9 m、18 层楼、2.6 → 4.8 m 直梯、2.6 → 6.6 m 折返及手绘墙封路 | 重叠内院和无法生成内墙的切片待核对。外周廊桥端点可迁移，未验证跨内院任意内侧墙面重挂 |
| 03 坐标查询 | WGS84 在线和离线副本一致。三街区连选扣除停车场，跨界机库不重复。矩形裁切验证多片、内院保留和凹口。另测超时、取消、空集、路网断口、立交、环路和斜路 | Overture 数据覆盖因地而异。高德坐标需先转换，未接入 Google 或高德底图 API |
| 04 图纸与截图 | 图宽、两点定标、旋转、重复网格拒绝误配、空白、边缘截断、标注和未提交草稿恢复通过。500 px 对应 100 m 时，100 px 换算 20 m | 见下方分项统计。原图需保留。未验证卫星或航拍照片精度 |
| 05 增量与补全 | 三种策略避开禁建区和地面路带。测试跨路、越界、删楼保留、锁定高度、更新用途、拆分歧义、手绘楼梯及屋顶保护、逆序重导和缩小范围 | 地面道路默认向两侧各预留 3.5 m，并非实测路宽。歧义与关联修改保守跳过。四种用途采用固定建议值 |
| 06 屋面 | 六类几何、旋转凹角、L 形配房增宽不改主拱跨度、异高分翼、内院、碰撞、斜切四区三屋型、接缝及高度锁。5 层 × 3 m，脊高 3 → 4 m 时总高 18 → 19 m | 最多 12 条手动分界，分区可不同屋型，沿用共同脊高与坡向。多区收檐，坡顶暂停平顶挂件并保留绑定。未做任意组合水密性证明 |
| 07 阁楼 | 封闭、挑空和带洞楼板。20 cm 净高不足提示、自动换位、手绘梯保护、廊桥入口避让。物理探针 195 个，脚下均有支撑，头顶 2 m 范围内未命中阻挡 | 上行梯沿完整宽度和出口前方 2.4 m 检查，入口向内预留 1.4 m。探针按左中右抽样，未做全楼角色寻路 |
| 08 资产与交付 | 同一街区导入、手绘阁楼、追加、两次更新、回退、重做和重开，逐规格及程序面复核，未修改楼栋实例复用。离线移除测试 LOD，白盒恢复且绑定保留。缺资源和缺挂点分别标记 | 回填限已支持的挂件。道路设施、独立管线和未确认候选不计入需求，未覆盖完整贴图预算 |

### 真实地图与图片

- 2026-12-29 复查同一波士顿范围，Overture 版本仍为 2026-12-16.0。新建住宅参考方案中 74 栋全部实际生成，76 组内墙和碰撞体，两栋缺高度小楼按单层推算，生成器楼梯提示为零。尚未进行逐栋人工通关。
- 用 4336b24 的读取器和本次相同数据生成旧版方案。增量新增 11 栋，改动 0 栋，遗留待核对记录 11 → 0，再导一次方案摘要不变。旧方案仍有一栋 map_d8b051982ed5dc62 保留三层且放不下楼梯。需要在室内模式复核，按实际资料修改层数或占地。
- 同样的 74 栋、关闭新单层建议时，屋顶晾衣架搜索优化前后对比 35913 个组件的类型、挂点、变换和显隐，逐栋摘要一致。该组含 OCR 的无界面专项耗时 73.06 → 16.34 秒。最终开启单层建议且加上旧案升级校验后，整套专项 16.35 秒，覆盖 368 项。此处计时包含图纸和其他测试，未包含网络请求。

- 2026-12-24 基线，波士顿 WGS84 经度 −71.063、纬度 42.358，320 × 320 m。[Overture Maps 署名](https://docs.overturemaps.org/attribution/)及数据版本 2026-12-16.0。两次查询的建筑与闭合街区相同。74 个要素、34 条地面路段、1 个闭合块。Godot 实际提交 63 栋，10 栋内缩 0.18 m 后轮廓分裂或顶点不匹配，1 栋需核对内院边界和标高。待核对项不进入需求。工程未附带原始在线数据。
- 合成图纸宽 500 m，目标 3 栋、漏检 0、误检 0。边缘截断 1 栋默认排除，另作 1 次手动改点。四类标注通过注入识别结果检查数值归属。
- [原生工作台截图](screenshots/map-import.png)目标 4 栋。取色一次，漏检 0、误检 0、改点 0。macOS Vision 返回 4 条低可信楼层读数，确认前不采用，确认后归属错误 0。上述样本量不足以推断任意地图识别率。

## 如何复测

在独立副本执行以下命令。运行图形专项时使用隔离的 HOME 和 TMPDIR。在线数据版本可能变化，比较时应使用相同版本的查询副本。

```sh
G=/Applications/Godot.app/Contents/MacOS/Godot
work=$(mktemp -d)
"$G" --headless --import
"$G" --headless --path PipeWeaver --import
bash tools/run_gate.sh
for t in outline_test interior_templates_test interior_levels_test plan_integration wall_panel_graphical_test fusion_graphical_test district_graphical_test map_import map_acceptance; do
  HOME="$work" TMPDIR="$work/" "$G" --path . --quit-after 3000 -s "scripts/tests/run_$t.gd"
done
uv run --python 3.12 tools/test_district_mcp.py
uv run tools/test_map_query.py
swift tools/map_labels.swift docs/screenshots/map-import.png "$work/ocr.json"
uv run tools/map_query.py "$work/area.json" -71.063 42.358 320 320
# 若另有同一数据在旧代码导出的 63 栋存档，设置 PCG_LEGACY 指向该 JSON 以追加升级校验。
PCG_MAP_FIXTURE="$work/area.json" PCG_OCR_LABELS="$work/ocr.json" "$G" --headless -s scripts/tests/run_map_acceptance.gd
```

两个真实窗口分别通过 Window.push_input 注入鼠标、滚轮、Shift、⌘/Ctrl+Z，核对加选、平移缩放、沿边加点、贝塞尔拖动、松开再移动及撤销。进入廊桥模式、返回轮廓模式和启用手柄由控件或工作台方法触发。没有进行人工鼠标连续操作。建筑、表面和管道启动器分别运行 22 帧后退出。无界面 gate 与上一轮的 WARNING 和 ERROR 逐行排序比较一致，历史退出资源释放提示仍存在。

性能复测命令如下，去掉 `--headless` 可测图形窗口。

```sh
PCG_BENCH_N=500 /usr/bin/time -l /Applications/Godot.app/Contents/MacOS/Godot --headless -s scripts/tests/run_map_benchmark.gd
```

## 性能 · 2026-12-29

样本由 12 × 10 m 单层拱顶仓库组成，间距一致。改一栋为两层并检查最后一栋节点复用。图形窗口为 1440 × 900。计时包含原生方案提交，不包括网络下载、图片 OCR 和外部美术制作。旋转相机预热 6 帧后测 20 帧，单轮数据仅用于回归参考。100 栋起，180 m 外隐藏室内和标准附着显示，仅影响远景显示。首次应用为同步操作，大街区会短暂阻塞窗口。

| 栋数 | 解析 ms | 草稿 ms | 首次提交 ms | 增量比对 ms | 更新提交 ms | 中位帧时 ms | P95 ms | 峰值 RSS MiB |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 10 | 0.20 | 0.50 | 36.46 | 1.36 | 11.38 | 7.62 | 11.55 | 407 |
| 100 | 1.65 | 4.49 | 369.56 | 11.40 | 37.54 | 9.41 | 11.32 | 585 |
| 500 | 8.03 | 27.84 | 2117.58 | 62.58 | 183.44 | 21.22 | 22.93 | 1383 |

12 月 24 日复用试建网格后，500 栋首次提交为 2285.77 ms，更新一栋 192.25 ms。本轮实测为 2117.58 ms 和 183.44 ms。该仓库样例使用拱顶，不会触发平顶晾衣架放置，单轮波动不作为该算法的性能结论。

## 回归日志摘录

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
GATE_PASS: map acceptance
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
OUTLINE_TEST: PASS checks=2115 failed=0
INTERIOR_TEMPLATES: PASS checks=15337 failed=0
INTERIOR_LEVELS: PASS checks=3805 failed=0
PLAN_INTEGRATION_CHECKS 121 failed 0
PLAN_INTEGRATION: PASS
WALL_PANEL_GRAPHICAL_RESULT: PASS checks=15
FUSED_BUILDING_GRAPHICAL_RESULT: PASS sections=2 floors=3/6 min=4
DISTRICT_GUI_CHECKS: 30 failed: 0
MAP_IMPORT: PASS checks=100
PHYSICS attic probes=75 blocked=0
PHYSICS straight probes=42 blocked=0
PHYSICS return probes=78 blocked=0
MAP_ACCEPTANCE: PASS checks=355 failed=0
DISTRICT_MCP: PASS
MAP_QUERY: PASS
With local map, legacy plan and OCR fixtures
SAMPLE accepted=74 pending=0
BUILD sections=76 inner_walls=76 collisions=76 buildings_with_route_warnings=0
MIGRATION old=63 added=11 updated=0 pending=0
MAP_ACCEPTANCE: PASS checks=368 failed=0
```
