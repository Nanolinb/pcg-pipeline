# v0.18.0 三维道路阶段验证 · 2026-12-29

## 本阶段交付

- 顶视/主视共用逐节点三维道路；主视标高平面落点、平面拖动、垂直调高和数值输入。
- 高架坡面、共享斜接横截面、桥墩和基础；旧地面道路存档兼容。
- 根级 roads、LineString/MultiLineString 正式导入，保护手工道路和人工调高。

## 道路自动测试

- `ROAD_TEST: PASS checks=19`
- `ROAD_3D: PASS checks=11`
- `ROAD_IMPORT: PASS checks=11`
- 架构守卫通过，双工程版本均为 0.18.0。

## 真实图形验收

环境：Godot 4.6.2，Apple M3 Pro，OpenGL Compatibility。

- `ROAD_WORKBENCH_GRAPHICAL: PASS`：主视三次点击生成 6 m 高架，中间节点真实垂直拖动调高，应用、撤销、重做。
- `ROAD_IMPORT_GRAPHICAL: PASS`：roads.geojson 一次生成两栋建筑、三条道路和实际高架支撑。
- `ROAD_3D_GRAPHICAL: PASS`：独立场景查看地面道路、高架坡面、桥墩和标高手柄。
- 已逐张查看 `road_mainview_preview.png`、`road_mainview_applied.png`、`road_import_scene.png`、`road_3d_scene.png`。

## 全量门禁状态

`headless_gate.log` 中道路测试全部通过，但全部门禁不是全绿，仍有 2 个非道路失败组：

- `building plan workbench`：外立面装饰密度为 0 和装饰撤销 2 项失败。
- `district workbench`：外立面变化导致 demo golden 及 L0 文件相关 4 项失败。

这些修改与道路提交分开保留，未通过删除或改写测试强行转绿。

## 操作

1. 展开「地面道路与场地」，选择地面或高架类型、宽度和新节点标高。
2. 点「绘制道路（顶视 / 主视）」，在任一视图逐点放置，右键或双击完成。
3. 青色手柄调平面，黄色手柄调标高；也可选中后输入“选中节点标高”。
4. 预览无冲突后应用，Cmd/Ctrl+Z 撤销，Cmd/Ctrl+S 保存。
5. 外部导入：「地图导入与用地」→「导入地图」→「试用三维道路与高架示例」，或选择自己的矢量 GeoJSON。

## 后续边界

自动路口、完整 RoadGraph、隧道、建筑道路 Port、坡度/净空完整求解、图片道路识别和城市交通验证尚未纳入本阶段。
