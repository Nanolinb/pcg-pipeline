# 建筑平面工作台 · 第一步验收记录

2026-12-15 · macOS · Apple M3 Pro · Godot 4.6.2 · GL Compatibility

[独立开发分支](https://github.com/Nanolinb/pcg-pipeline/tree/codex/district-workbench) · [实际窗口截图](https://github.com/Nanolinb/pcg-pipeline/tree/codex/district-workbench/reports/plan-workbench) · [操作指南](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/docs/component_docs/district_workbench.md)

## 首先检查原工作流

1. 双击「街区工坊.command」。左上直接显示三栋原生建筑面岛和廊桥。拖动一个轮廓顶点，观察三维模型及门窗重排。滚动左栏下方的工具，检查小窗保持在原位置。
2. 在没有结合点的相邻建筑上 Shift 加选，接触后融合。查看两种融合规则、交叉节点编辑、分离及撤销。若选中建筑已有廊桥连接，原来的拒绝条件继续生效。
3. 「放大顶视图」使用同一文档和历史。切换「廊桥编辑」查看结合点、曲线和截面。返回「主体平面」后，桥身和端点仍可见。
4. 「自动附着」隐藏后再显示，检查门窗、阳台、遮阳棚、晾衣杆和屋顶附属。该操作不删除任何已解算组件。
5. 打开「表面组件」，放置窗后返回并再次打开，检查组件和建筑编辑仍在。打开「管道组件」，检查 PipeWeaver 路径编辑、接头、固化和重编辑。
6. 保存方案，修改后读取，再撤销读取。检查楼层差、廊桥手柄、用途和原有绑定。

## 开发侧证据

| 验证 | 结果 |
| --- | --- |
| 干净目录导入及 tools/run_gate.sh | 17 组通过。含架构扫描、原建筑 172、墙板 55、廊桥 133、管道 56、预设 35、Surface、L0/L1、三个消费者冷导入 |
| run_plan_integration.gd | headless 96 项，实际图形窗口 118 项通过。小窗鼠标事件验证拖点、平移、Shift 多选。控件信号及接口验证融合分离、保存重开、撤销、表面窗口保留及资产回填 |
| run_wall_panel_graphical_test.gd | 实际鼠标与键盘输入 15 项通过，改变模数、确认融合、局部重建与撤销 |
| run_fusion_graphical_test.gd | 两个来源分区分别 3 层和 6 层，最低总层数 4，外观、内部侧视、独立窗口截图通过 |
| PipeWeaver | 在一次性副本中从启动器触发管道按钮，独立进程生成 3.775 m 管道、625 顶点和 4 接头。另以图形方式运行 pipeweaver_smoke.tscn，56 项通过 |
| MCP | uv run --python 3.12 tools/test_district_mcp.py 通过。隔离 HOME 的真实 stdio 客户端验证五个工具、原生方案快照与待审提案、越界禁止和不改原文件 |
| 既有实验 | 12 个 L 形实心轮廓和沿三类道路的样本布置，旧道路草案图形 30 项通过。测试不代表地面编辑器已经完成 |

完整门禁的既有退出清理 ERROR 行与主线基线一致，仍有 RID、ObjectDB 和资源释放提示。图形测试混合使用鼠标输入、控件信号和接口调用。断言数仅反映该脚本覆盖的检查。

## 美术验证边界

隔离任务库复用不同 ID 的同规格任务。将已有封闭测试盒调整至遮阳棚包络，经过原 L1 校准、三主体试装、白盒、碰撞、LOD、发布和重载，在测试场景批量回填 95 个窗位挂件，验证撤销、重开、局部重建、旧请求拒绝和缺失 LOD 时保留原显示。测试资产未进入工程发布库。材质和外观尚未用正式风格资产验收。

完整关卡玩法、路径可达性、真实资产包和道路影响规则需要分别验证。旧版 12 月 14 日截图仅记录早期草案。
