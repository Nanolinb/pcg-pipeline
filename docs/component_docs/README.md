# 组件文档

每个组件一份文档，供腾讯文档空间「PCG 建筑群编辑系统」同步使用：<https://docs.qq.com/space/DZWNhamhvUGtoQmRJ>

## 结构约定

每份文档固定两节：

1. **## 目标**——组件要达成什么样的目标，含完整功能解释（资源、坐标约定、规则、与其他组件的关系）。
2. **## 修改记录**——按日期追加；某次修改明显改变目标时，同步修订上面的「目标」一节（如 `roof_drying_rack_basic.md` 的“目标修订”写法）。

## 文档清单

### 建筑标准组件（assets/building_components/）
- [window_basic.md](window_basic.md) — 标准木框窗、多层放置和窗台高度
- [hangar_space.md](hangar_space.md) — 跨层机库门、中央挑空与沿墙回廊
- [hangar_door_basic.md](hangar_door_basic.md) — 机库门、主视图拖放、宽高手柄、实墙开洞与开关
- `door_basic.md` — 标准入口门
- `parapet_basic.md` — 屋顶女儿墙
- `corner_post_basic.md` — 墙角立柱
- `awning_basic.md` — 布艺遮阳棚
- `roof_hatch_basic.md` — 屋顶检修屋
- `roof_drying_rack_basic.md` — 屋顶晾衣架
- `window_drying_rod_basic.md` — 窗外晾衣杆 · 空杆
- `window_drying_clothes_basic.md` — 窗外晾衣杆 · 有衣服
- `balcony_basic.md` — 小阳台
- `double_door_canopy_basic.md` — 双门出口 · 带遮阳顶
- `skybridge_basic.md` — 标准廊桥
- [gate_industrial.md](gate_industrial.md) — 工业机库大门 · 自定义附着
- [air_conditioner_basic.md](air_conditioner_basic.md) — 窗外空调外机
- [facade_decoration_rules.md](facade_decoration_rules.md) — 窗外挂载装饰类型与独立密度规则

### 核心系统
- [plan_assets.md](plan_assets.md) — 原生方案、资产需求与固定版本回填
- [district_workbench.md](district_workbench.md) — 街区工坊、道路与图纸、室内路线、资产需求及 AI 提案
- [footprint_curve.md](footprint_curve.md) — 外轮廓加点、逐点贝塞尔手柄与曲墙生成
- [building_workbench.md](building_workbench.md) — 建筑平面工作台
- [workbench_menu.md](workbench_menu.md) — 八分类导航、二级工具和属性面板
- `building_generator.md` — 建筑生成器
- [interior_templates.md](interior_templates.md) — 室内原型、线稿导入、楼层复用、外围复制与裁切
- [interior_room_check.md](interior_room_check.md) — 房间门洞、通道朝向检查与受限补门
- [wall_attach.md](wall_attach.md) — 自定义墙面附着、拖动手柄与数值编辑
- [road_host.md](road_host.md) — 道路与建筑快照、候选校验与事务提交
- [road_module.md](road_module.md) — 道路独立演示、草稿与影响求解
- [ground_road.md](ground_road.md) — 正式地面道路、影响预览与退让/重排
- [slot_contracts.md](slot_contracts.md) — 槽位、需求、候选、绑定与 BuildingRecipe 闭环
- [wall_slide.md](wall_slide.md) — 外墙与隔墙平移、连接保持、选房应用全楼
- [room_tool.md](room_tool.md) — 选房、入口换向和拖动门位
- [room_access.md](room_access.md) — 裁切后检查封闭房间、门洞与通道
- `building_interior_generator.md` — 复合建筑内部结构生成器
- `skybridge_system.md` — 廊桥连接系统
- `pipeweaver.md` — PipeWeaver 管道工具
- `surface_components.md` — Surface Component 编辑器插件
- `shared_core.md` — 共享内核 pcg_shared

### 地图导入与建筑生成
- [map_import.md](map_import.md) — 在线与离线地图、校准、内院分翼、用地限制和增量更新
- [roof.md](roof.md) — 参数化屋顶、混合分区、阁楼净空和廊桥入口
- [八阶段验收与实机用法](../map_roof_acceptance.md)
- [双院工坊与小楼估算示例](../../assets/map_samples/courtyards.geojson) · [操作截图](../screenshots/map-courtyards.png)
