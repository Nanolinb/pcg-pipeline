# PCG Pipeline · 关卡设计骨架与标准资产适配

**地图导入与屋顶试用**　双击 `街区工坊.command`，从左侧「导入地图」选择「试用六类屋顶示例」，核对替换或追加后应用。选中建筑点「屋顶结构」即可编辑。详见[操作说明及验收范围](docs/map_roof_acceptance.md)。


基于 Godot 的关卡设计骨架编辑与 PCG 工具集。让人和 AI 从关卡设计文档、平面草图或人工绘制出发，生成可编辑、可验证的建筑与空间白盒，再依据玩法约束、兼容规格和风格包检索标准资产，完成自动绑定、人工精修和局部重建。

## 建筑平面工作台 · 开发分支

macOS 双击 **街区工坊.command** 或运行 `./tools/launch_workbench.sh building`。使用 Godot 4.6.2。左上顶视图直接编辑，Shift 多选相接建筑后融合。上方可打开表面组件、独立 PipeWeaver 和资产需求。图纸与道路草案位于「实验」。

在「主体平面」双击建筑外轮廓加点，选中节点点「贝塞尔手柄」即可拖动两侧青色圆点。参见[操作指南与截图](docs/component_docs/footprint_curve.md)。

选中建筑后，在左上角点「室内」→「＋ 添加三层办公楼示例」，可直接查看 2F 的下层梯洞、上行梯、通道和贴边隔墙。切换到「隔墙」，在墙上或已有洞口点击，可设实墙、空门洞或带门扇。切换楼层或拖线时，主视图同步剖切。示例可撤销。

「室内」→「布局模板」可试铺宿舍、办公室、车间和标准单间，编辑原型、提取楼层或导入线稿。参见[模板操作说明](docs/component_docs/interior_templates.md)和[10 m 示例线稿](reports/plan-workbench/interior-10m.png)。

[室内实测与截图](docs/interior_acceptance.md) · [操作指南](docs/component_docs/district_workbench.md) · [递进计划](docs/district_plan.md) · [实机验收](docs/district_acceptance.md) · [资产适配](docs/component_docs/plan_assets.md)

![左侧顶视图与三维联动](reports/plan-workbench/pcg-workbench.jpg)

## 项目目标

核心定位不是单纯生成建筑外观，而是建立一条可供人工与 AI 共同使用的关卡生产链：

`设计文档 / 平面图 / 人工绘制 → LevelDesign 数据 → 功能白盒骨架 → 人工或 AI 微调 → 标准资产适配 → 人工精修 → 保存与局部重建`

- **关卡骨架优先**：以 LevelDesign 数据表达功能区域、路径拓扑、建筑占位、入口出口、高低差、通行与视线等设计意图；建筑 PCG 是骨架的几何表达能力。
- **人和 AI 共用工具**：编辑器与 MCP 使用同一数据契约、命令、校验、撤销、保存和版本机制；AI 不绕过工具直接制造不可管理的场景节点。
- **资产适配受约束**：风格描述用于筛选候选，组件族、接口、尺寸、占用、碰撞、玩法和性能预算负责最终校验；资产绑定固定到已发布版本。
- **非破坏式精修**：替换白盒只改变显示与绑定，功能白盒、槽位、接口、碰撞、占用和人工锁定信息持续保留。
- **现有能力作为基础**：建筑平面工作台、表面组件、PipeWeaver、L0/L1 资产生产与共享内核继续服务于上述目标，而不是另建一条 AI 专用管线。

## 现有功能

### 建筑平面工作台（`scenes/building_workbench.tscn`）
- 顶视图平面编辑：顶点拖动、面岛新增/切分/删除、整栋平移、相交/相接轮廓融合（保留主选中 ID 和最高楼层）。
- 视图操作：空白/右键/中键平移，25%～800% 光标中心滚轮缩放与一键适配；独立原生细节窗口共享选择、模式、数据和编辑历史。
- 参数编辑：楼层、层高、细节种子（修改后立即自动应用）、墙面颜色；斜坡地形基准面与低侧封闭基础。
- 多选与融合：Shift+单击多选，融合严格使用显式选中集合，不满足条件时给出原因提示。
- 新建建筑：确定性随机流生成尺寸、矩形/L 形轮廓、楼层、种子和颜色，按密度评分在建筑群外围及空隙选址。
- 修复选中建筑：只重建当前建筑，重排门窗并报告阻止的立面组件数量。

### 建筑生成器与标准组件（`scripts/building/`、`assets/building_components/`）
- 生成链 `PCGBuildingPlan → Footprint → 主体挤出 Mesh → 锚点 → 标准组件实例`；同一份轮廓驱动墙体、屋顶、立面和收边。
- 12 份标准组件：木框窗、入口门、双门带遮阳顶、女儿墙、墙角立柱、布艺遮阳棚、小阳台、屋顶检修屋、屋顶晾衣架、窗外晾衣杆（空杆/有衣物）、标准廊桥。
- 确定性：每栋建筑独立随机流；单栋编辑只重建该栋；非法轮廓保留上一份有效显示。
- 立面求解：入口优先预留，门窗与装饰统一占用/角点求解，凹角净空，屋顶完整占地验证。
- 墙板单元数据：按每边/每楼层与可配置 `wall_panel_width`（工程默认 1.75 m，非冻结模数）划分派生墙板 slot（solid/window/door/passage/corner）；默认 `wall_panels_fused=true` 保持 DerivedSolid 单一融合网格，可切换为按 slot 分组的 WallPanels 预览（带 slot_id/panel_kind metadata）。
- 派生墙板是预览/中间数据，不是可直接发布的封闭标准资产；门窗本体仍由标准组件生成，默认显示与廊桥行为保持兼容。
- 组件扩展规则见 `docs/building_component_authoring.md`。

### 廊桥连接系统
- 结合点（建筑 + 立面边 + 边内位置 + 楼层）与路径定义（节点 + 转弯强度 + 自动抬升）持久化为 plan 生成数据。
- 三次 Hermite 样条扫掠标准组件横截面成桥；起止楼层不同自动生成坡道；立面自动避让并重排开窗；结合点立面裁切内凹门洞、桥端门套交接。
- 交叉求解：高度重叠超过 60% 合并为 cross 结构，否则自动垂直错开保留 0.6 m 净空。
- 主视图编辑：屏幕投影拾取 + 射线-平面拖拽的横截面握把（左右拖宽、顶部拖高）与各节点贝塞尔手柄（tension 推导、拖动转显式）；门洞与门套宽高跟随廊桥截面调整。

### PipeWeaver 管道工具（`PipeWeaver/`）
- 表面起止点寻路与 Paint 绘制，支持跨面一笔绘制、跨双主体最短路径、45° 法线突变自动棱边。
- 控制点编辑：拖动/插入/删除、每节点角度、硬直角/圆角、`wall_offset` 离墙偏移、撤销。
- 程序 PBR 平铺纹理、每管 UV2 AO 烘焙、8 m Chunk × 材质合批固定 Mesh，冻结后保留 PCG 数据可重选编辑。
- 管道预设资源库：5 种工业预设，替换保持路径与控制点不变。

### Surface Component 编辑器插件（`addons/surface_components/`）
- 平面/圆柱/半球圆柱主体，拱/圆/方窗拖放吸附，角度与等比缩放手柄。
- 主体包裹过渡（厚度自适应、弧度 -1～1）、实时 CSG 融合或后合并轻量预览、8 m Chunk 合批、水密线框。
- L0 资产任务工作台与 v0.16 L1 资产标准化窗口（几何验收、校准、试装、白盒/碰撞/LOD、JSON 清单原子发布）。

### 共享内核（`addons/pcg_shared/`）
- 稳定 ID、格式迁移、编辑命令、确定性随机、重建签名、原子保存、表面宿主接口；两个工程通过链接共享同一物理来源。

## 最近更新

详见 `docs/changelog.md`（按日期倒序），近两条摘要：

- **2026-11-20 · 墙板单元数据与融合/预览双显示（P0 切片）**：`PCGBuildingFootprint` 新增 `wall_panel_width`（工程默认 1.75 m）与 `wall_panels_fused`；派生墙板稳定 slot 数据与 WallPanels 预览，默认融合保持 DerivedSolid 兼容；详见 `docs/component_docs/building_generator.md`。
- **2026-11-14 · 主视图截面与贝塞尔手柄、门洞随截面联动**：廊桥主视图横截面握把与贝塞尔手柄编辑；门洞/门套宽高跟随桥截面；版本统一为 0.16.3。
- **2026-11-14 · 组件文档体系与流程固化**：新增 `docs/component_docs/` 组件文档（目标 + 修改记录结构）；`AGENTS.md` 固化修改记录与腾讯文档同步流程。
- **2026-11-14 · 代码审查、共享原语与编辑器解耦**：生成与资产契约修复、共享网格原语/表面数学去重、工作台拆出 BuildingPlanSession 与 FootprintGeometryOps、架构检查纳入门禁。

## 验证

```bash
./tools/run_gate.sh   # 双工程版本检查 + 全部 headless 回归门禁
```

当前门禁规模：建筑 125 项、墙板 55 项、廊桥 112 项、宿主 224 项，并覆盖 PipeWeaver、资产任务与标准化等完整门禁。历史发布与验收证据见 `docs/releases/` 与 `reports/`。

墙板真实输入与视口截图可单独复验：

```bash
godot --path . -s scripts/tests/run_wall_panel_graphical_test.gd
```

## 文档导航

- `docs/requirements.md` — 需求与版本目标
- `docs/roadmap.md` — 生产闭环路线图（v0.17 槽位契约 → v0.30 规模化）
- `docs/changelog.md` — 项目级修改记录
- `docs/component_docs/` — 每个组件的「目标 + 修改记录」文档（18 份）
- `docs/building_component_authoring.md` / `docs/component_authoring.md` — 组件制作与验收规则
- `docs/core_contracts.md` — 共享内核公共契约
- `docs/releases/` — 版本发布说明；`版本汇总.md` 为合并后的单一维护源（含未发布更新），同步腾讯文档用
- 腾讯文档空间：[PCG 建筑群编辑系统](https://docs.qq.com/space/DZWNhamhvUGtoQmRJ)

## 工程结构

```text
├── scenes/               # 主场景与建筑工作台场景
├── scripts/              # 根工程脚本（主程序、建筑系统、测试）
├── addons/               # pcg_shared 共享内核、surface_components 插件
├── assets/               # 标准组件、材质、任务与原始资产
├── PipeWeaver/           # 管道工具独立工程
├── docs/                 # 需求、路线图、修改记录、组件文档、发布说明
├── reports/              # 基线、黄金网格与发布验证证据
├── tools/                # run_gate.sh 统一门禁
└── spike/                # 共享内核 spike 实验
```
