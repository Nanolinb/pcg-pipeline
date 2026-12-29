# 第二步 · 内墙与逐层编辑验收

2026-12-15 · 独立开发分支 codex/district-workbench · Godot 4.6.2 · macOS Apple M3 Pro · GL Compatibility

[源代码](https://github.com/Nanolinb/pcg-pipeline/tree/codex/district-workbench) · [逐层剖切截图](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/reports/plan-workbench/pcg-floor.jpg) · [室内实拍](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/reports/plan-workbench/pcg-inside.jpg) · [侧视截图](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/reports/plan-workbench/pcg-section.jpg)

## 2026-12-29 · 跨层机库门、沿墙回廊与多层窗户

打开「街区工坊 → 实验 → 添加四层机库示例」，在现有方案旁追加一栋拱顶机库，自动选中已开启的大门。仓库跨层时跳过住宅式阳台、晾衣架和遮阳篷。点「室内」切换楼层看剖面。刚添加时按 ⌘/Ctrl+Z 可撤销整栋示例。

Godot 4.6.2，Apple M3 Pro，macOS。冷导入后通过 24 组无界面测试、11 组图形测试和街区 MCP。门窗专项通过 713 项无界面断言、718 项图形断言，含网格、射线和截图检查。 无界面退出时的资源释放提示与上一版基线一致。

| 场景 | 检查结果 |
| --- | --- |
| 窗户 | 主视图按钮拖到三层，拖中心升至四层，输入二层、窗台 0.85 m 再切回四层。改变层高后锚点跟随，删除占用层被拦截。旧挂点缺少楼层字段时落在一层。 |
| 18 × 12 m 四层机库 | 层高 3.2 m，拱顶高 3 m，大门 10 × 8.6 m。三段楼梯、三层回廊、无自动柱。中心向上射线穿过檐口标高后碰到拱顶。二、三层门前无楼板，四层及两侧回廊有碰撞。 |
| 开口和恢复 | 开门后在 1、3.15、4.8、6.35、8.25 m 五个高度检查通行，整体墙和分片墙均通过。门降至 3 m 和删除后楼板恢复，重新拉高恢复 2.8 m 宽回廊。撤销、保存重开一致。 |
| 双门和异形轮廓 | 增加对面 8 × 5 m 门。旋转 0、0.38、π/2、2.2 弧度并平移。对 12 层楼板逐三角形累加顶面面积，与扣除中央、各入口和梯洞后的理论面积相差小于 0.04 m²。另测 L 形轮廓可生成三层回廊。 |
| 保护编辑 | 梯段和平台避开净空，手绘楼梯或墙冲突时拒绝。过宽回廊、非整数楼层、非法宽度字段被拦截。菜单追加示例后可选门、切二层、一次撤销并恢复旧方案。 |

[四层窗](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/docs/screenshots/upper-window.png) · [跨层机库门](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/docs/screenshots/hangar-gallery.png) · [二层回廊剖面](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/docs/screenshots/hangar-section.png)

覆盖建筑几何和碰撞。没有模拟具体机型的转弯、翼展和动态通行。门窗仍需落在单段墙上。

## 2026-12-29 · 房间、移墙及门窗附着复验

[机库门手柄](screenshots/hangar-door.png) · [打开机库门](screenshots/hangar-open.png) · [外墙选中](screenshots/outer-slide.png) · [楼层小窗](screenshots/room-floor.png) · [原始裁切](screenshots/room-audit.png) · [去除封闭残间后](screenshots/room-fixed.png)

使用 Godot 4.6.2、macOS 与 Apple M3 Pro，从独立副本冷导入根工程和 PipeWeaver。tools/run_gate.sh 通过 24 组无界面检查。图形模式运行外轮廓、室内楼层、布局模板、房间、手动门窗、方案集成、墙板、融合、街区、地图导入和地图验收共 11 组。街区 MCP 通过。无界面退出时的资源释放提示与修改前基线一致。

| 专项脚本 | 无界面断言 | 图形断言 | 主要验证 |
| --- | ---: | ---: | --- |
| run_facade_mount.gd | 586 | 588 | 实际窗口拖放、宽高与平移手柄、输入、历史、开闭碰撞、墙板、资产尺寸、保存重开 |
| run_room_editing.gd | 1076 | 1081 | 联动内外墙、房间换向、重选、拖门、单层与全楼、上下梯位、相机、逐层柱网 |
| run_interior_templates_test.gd | 15522 | 15526 | 四种原型、四种朝向、三种建筑旋转，原始与清理后对照，包含逐碰撞顶点断言 |
| run_interior_levels_test.gd | 3797 | 3805 | 隔墙、门洞、楼梯、楼板和内墙可见性 |

- 18 × 12 m 拱顶机库，层高 8 m。默认 8 × 5 m 门，连续拖动宽高，数值修改到 11.2 × 6.5 m。验证关闭时门板挡住射线，打开后射线穿过两面墙，洞口上方仍有碰撞。需求统计以 11200 × 6500 mm 记录。
- 19 × 10 m 办公楼在四种旋转角下均检出 7 间合格、2 间无门。去除外围实墙后保留 7 间合格房间。另测共墙、无门、反向、短通道、门前遮挡、多门、未标通道、二层覆盖。16 × 12 m 的截图是另一个测试样例。
- 入口检查只校验门与标注通道的直接几何关系。未覆盖整楼导航、动态卷帘动画、跨多层门洞或跨折角的手动门窗。房间一键同步限可识别的四段矩形墙组，融合体按来源分区操作。

## 2026-12-20 · 室内布局模板

[原型编辑](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/reports/plan-workbench/pcg-template-editor.jpg) · [试铺预览](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/reports/plan-workbench/pcg-templates.jpg) · [应用后剖切](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/reports/plan-workbench/pcg-template-floor.jpg)

- 在同一建筑上同时设置凹口和斜边。4 种原型 × 4 个方向 × 3 个建筑旋转角，共 48 种组合。检查核心门洞数量、外围裁切和所有墙体轮廓。另取 4 套旋转建筑实际生成三层模型，检查隔墙、门扇碰撞的三角面顶点都在外轮廓内。
- 验证过小拒绝、手动定位越界、自动旋转、整图宽度换算、缺口开门、通道拼接、梯线、顶层、保留逐层覆盖、复制数量上限、文件往返与非法字段。窗口测试覆盖框选房间、擦除、撤销、重复命名保护、导入、应用、主方案撤销重做、删除临时模板后重开保存的地图。
- Godot 4.6.2 冷导入的 19 组门禁通过。运行 scripts/tests/run_interior_templates_test.gd，无界面 15333 项、图形 15337 项通过，包含逐碰撞顶点断言、窗口尺寸和截图保存。室内原有测试无界面 3797 项、图形 3805 项通过。图形另测方案集成、墙板、融合、街区，街区 MCP 通过。原有退出资源提示与上次相同。
- 线稿测试使用干净的正交线条。手绘图、复杂标注图和任意形状的全楼寻路未验收。裁切后可能舍弃门洞，外围残间需通过小窗人工检查。

## 2026-12-20 · 通道撤销和贴墙标注

[小窗预览](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/reports/plan-workbench/pcg-aisle.jpg) · [标准层弹窗](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/reports/plan-workbench/pcg-aisle-dialog.jpg)

- 旧版复现。向标准层弹窗发送 ⌘Z 后通道数量仍为 1。12 × 9 m 的建筑偏移到 (0.06, 0.14) m，按旧网格计算，四边最靠近内壁的可用位置分别留出 26、13、18、21 cm。
- 新版通过 Godot 窗口注入按键与鼠标事件。覆盖逐层快捷键、撤销清空、拖动中撤销、长按、Ctrl 与 ⌘、重做、无效输入、重开弹窗以及主方案隔离。
- 四种用途、三个旋转角、四面墙、正反两个方向、自由和网格输入共 192 种组合。验证通道两端及侧边，目标净距 2.5 cm，测试容差 2 mm。另测斜向最近角、凹形越界、短线和旧方案坐标。
- 室内回归无界面 3797 项、真实窗口 3805 项通过。计数包含逐三角面断言和截图写入。

## 追加验收 · 隔墙与门

[平面小窗](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/reports/plan-workbench/pcg-door-plan.jpg) · [室内实机](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/reports/plan-workbench/pcg-door-room.jpg) · [标准层编辑](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/reports/plan-workbench/pcg-wall-editor.jpg)

- 12 × 9 m 示例，原先画到 0.25 m 网格点会与内壁相隔 0.07 m。复测从 0、180、205、250 mm 起笔，结果均贴合 180 mm 处的内壁。斜交测试检查两个墙角，凹角不能跨空连接。
- 同一面隔墙实测两个门洞，射线穿过空洞，命中洞顶、关闭门扇和恢复后的实墙。覆盖逐层继承、标准层撤回、切分后坐标变换、无效输入、资产预估、重做与保存重开。
- 第一轮图形复测出现首层输入未生效，增加界面布局等待和首笔坐标断言。冷导入后 18 组门禁全部通过。室内无界面 3008 项，真实窗口连续 4 次各 3014 项通过。数量包括逐三角面断言与截图写入。既有退出资源提示未增加。

## 一分钟检查

1. 打开街区工坊，选择一栋建筑。点左上小窗的「室内」，再点「＋ 添加三层办公楼示例」。示例追加在原方案旁，可以撤销。会自动选中 2F。
2. 查看 12 × 9 m 的平面。紫框为从 1F 上来的梯洞，橙色箭头从 2F 通往 3F，青色带为通道。2F 的浅色隔墙两端紧贴外墙内表面。左侧青色虚线为空门洞，右侧橙色实线为带门扇入口。选「实墙」点洞口即可补回墙体。下拉切换 1F 和 3F，确认隔墙只在 2F。顶层没有上行梯。
3. 回到 2F，选「隔墙」，从通道一侧拖到另一侧。应收到通道冲突提示，白盒保持不变。换到空地画一段，再撤销。选择「恢复标准层」只移除本层覆盖，可以重做或撤销。
4. 点「主体平面」恢复总图及原相机。在下方点「内部结构生成 / 侧视查看」，检查远侧实墙、楼板和梯段。再切换墙板单元预览，对照洞口。室内相机截图来自测试脚本，工作台提供的是环绕、剖切与侧视。

## 缺陷和修复

- 在 10 × 8 m、高 6 m、单窗洞样例里，原内墙 34 个三角面的正面全朝向墙体内部，外墙 34 个和洞口及封边 32 个朝向正常。按 Godot 顺时针约定修正内墙索引后，三组反向面均为零。UV、UV2、切线和颜色通道保持原约定。
- 分片路径原先跳过厚墙。现在两种模式共享厚墙、洞口及碰撞，分片按实际开口裁切。侧视只淡化外层与附着。水平盖板从室内也能看到。
- 房间内可另画 0.12 m 隔墙。楼板按下层梯段开洞，梯段按本层线生成。独立楼栋和融合来源分区分别保存，切分时换算原线坐标。穿过手绘线的切分会被拒绝。
- 融合共边及有效重叠区按空间条件开通路。重叠分区保留原附着位置，只隐藏与洞口相交的组件。楼梯、错层台阶、墙体、柱网和楼板按几何建静态碰撞，青色通道不加阻挡。

## 实测

| 验证 | 结果 |
| --- | --- |
| 冷导入后 tools/run_gate.sh | 全部 18 组通过，含建筑 172 项、墙板 55 项、街区 7737 项和新增室内回归 |
| run_interior_levels_test.gd | 追加验收后无界面 3008 项、真实窗口 3014 项。数量含逐三角面朝向检查、几何与射线断言及截图写入 |
| 室内小窗 | 实际鼠标事件画上下层异位梯段、通道、分段隔墙。验证无效线、减层、切分回退、旋转后的坐标、撤销、重做、保存重开 |
| 物理探测 | 从房间内外分别射线命中 0.18 m 厚墙的对应面，洞口可通。对隔墙、门缝、下层、梯洞、踏步、地面、重叠分区再做定点检查 |
| 原生集成及图形 | 平面集成 118 项、墙板图形 15 项、融合窗口与街区草案图形 30 项通过。另通过 tools/test_district_mcp.py |
| 日志 | 与第一步全量门禁的 ERROR 行逐行对比一致。保留原有故意损坏输入的负例及部分旧测试退出时的资源清理提示 |

## 边界

- 这轮验证覆盖几何、局部碰撞和手绘编辑。还没有跑角色胶囊完整上楼下楼、全路线净空、跨多分区导航及疏散验证。复杂重叠的多栋融合仍需人工复核所有错层接口。
- 直梯放不下时尝试折返梯。两种都放不下会标明楼层。小塔楼等极小轮廓需要扩大，系统不会缩小约定梯宽强行塞入。
- 手绘梯目前是单跑直梯，折返梯由系统择位。隔墙可开洞和安装关闭的门扇，暂不含开关动画及自动房间分割。正式道路及高架影响控制器留在下一步。
