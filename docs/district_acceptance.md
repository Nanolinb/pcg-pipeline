# 街区工坊 · 分支验收记录

2026-12-14 · Godot 4.6.2 · Apple M3 Pro · macOS · GL Compatibility

[代码与启动入口](https://github.com/Nanolinb/pcg-pipeline/tree/codex/district-workbench) · [使用指南](https://github.com/Nanolinb/pcg-pipeline/blob/codex/district-workbench/docs/component_docs/district_workbench.md) · [验收截图](https://github.com/Nanolinb/pcg-pipeline/tree/codex/district-workbench/reports/district)

## 结果

| 检查 | 执行证据 |
| --- | --- |
| 完整门禁 | tools/run_gate.sh 全部 16 组通过。含架构扫描、建筑 172、墙板 55、廊桥 133、共享内核冷导入及双工程其他回归 |
| 街区无界面测试 | 7,574 项断言，0 失败。覆盖 128 组种子、抽样实际建模、布局间距、八地块追踪、库存、文件恢复、非法命令、锁与撤销、坡道端点、UV、楼板开洞和错层连接 |
| 街区真实窗口 | 无缓存副本导入后 31 项检查，0 失败。窗口鼠标事件与控件信号混合驱动，主窗口 1440×900 和 1024×680，保存 10 张截图 |
| 原工具真实窗口 | 墙板输入回归 15 项通过。建筑融合图形流程通过，保留 3 层和 6 层来源及最小 4 层约束 |
| MCP | uv run --python 3.12 tools/test_district_mcp.py 通过。真实 stdio 客户端与服务端在隔离用户目录内验证三工具、批量道路与室内方案、过期提案、越权拒绝、无直接提交 |
| 美术交接 | 种子 317、原始仓库库存下有 8 栋建筑、957 个墙板及外部组件、8 个标准梯段，合计 965 实例、24 种需求。隔离目录实写并重载 24 份 L0，重复提交无覆盖，改变尺寸或拒收会重新出现缺口 |

以上数字是测试中的断言数量，不代表对应数量的独立人工关卡。旧工程部分无界面测试在退出时仍报 Godot RID、ObjectDB 与资源回收信息，本轮与修改前的 ERROR 行对比一致。新增街区测试未出现此类退出信息。

## 复验步骤

先用 Godot 导入根工程和 PipeWeaver，再执行以下命令。图形流程需可用的桌面会话，测试图写入 reports 目录。

```bash
export GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot
"$GODOT_BIN" --headless --path . --import
"$GODOT_BIN" --headless --path PipeWeaver --import
./tools/run_gate.sh
"$GODOT_BIN" --path . -s scripts/tests/run_district_graphical_test.gd
"$GODOT_BIN" --path . -s scripts/tests/run_wall_panel_graphical_test.gd
"$GODOT_BIN" --path . -s scripts/tests/run_fusion_graphical_test.gd
uv run --python 3.12 tools/test_district_mcp.py
```

## 策划试用清单

1. 从默认废土街区选 A2，锁定后切换风格并换种子，检查 A2 外观和布局。撤销恢复。
2. 选择环路，再切到弯路。增减转角、宽度和长度，打开高架、路灯、站亭和行道树。观察道路调整对地块的影响。
3. 导入有四个实心深色矩形的图纸，填写整图实际宽度。删除一个框并手工补画，确认生成后再撤销。
4. 在 A2 选择写字楼，用橙色线画楼梯，用青色线画通道。故意穿过梯洞应被拒绝。应用后查看室内剖视，保存并读取。
5. 在建筑精修副本中融合错层分区，检查梯段与标高。切到墙面 UV 检查一米方格和开口连续性。
6. 导出需求并查看槽位明细。若要在当前工程正式创建草稿，在资产预测页单独确认。

## 当前边界

- 图纸测试使用程序构造的矩形遮罩，尚未覆盖真实 CAD、复杂手绘语义、任意多边形识别。图纸与主路采用替代布局。道路为单条参数曲线，环路沿外圈排布。
- 风格是程序化样片。墙面 UV2 是重叠的局部遮罩坐标，光照烘焙需另行展开。未接正式美术贴图库、批量 L1 固定版本绑定或跨引擎适配。
- 标准层复用直梯和通道。融合按最近楼板标高差与可用区域生成错层梯段，支持相交和共边分区。复杂重叠仍可能有内部墙面、局部穿插或净空问题。未验收导航、碰撞和逐层差异化室内设计。
- 街区保存支持单个本地项目与备份。精修窗口是独立副本。高架、设施和通道用作空间预览，不能据此认定玩法路径完全可走。
