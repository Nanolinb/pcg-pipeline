# 槽位契约与生产闭环（slot_contracts）

## 目标

建立可追踪、可复用、失败无副作用的建筑组件生产链：`ComponentSlot → RequirementSpec → ProductionBatch → CandidateEnvelope → L1 发布 → SlotBinding → BuildingRecipe`。

- **ComponentSlot**：稳定槽位/建筑/族、类别、毫米尺寸、位置、朝向、必需性、风格和白盒/程序/Deco 占位类型。
- **RequirementSpec**：按族、类别、尺寸、风格、固定/可变/禁止特征、LOD 和材质预算形成兼容签名。
- **ProductionBatch**：同规格槽位共享任务；先重载并复用合格历史任务，只保存缺失任务，批量失败回滚新任务文件。
- **CandidateEnvelope**：人工、AI、外部和程序候选统一入口。AI 必须提供工具、提示词和种子；候选必须属于当前批次。
- **统一 L1**：复用 `PCGAssetMeshInspector` 与 `PCGStandardAssetStore`，检查尺寸、几何、材质/三角预算、发布重载和每级 LOD 预算；不绕过既有发布规则。
- **SlotBinding**：记录 slot/spec/task、资产 ID、不可变版本和依赖哈希；同一发布物可批量回填兼容槽位。
- **BuildingRecipe**：保留槽位、绑定、锁、种子和显示实例哈希，支持原子保存重开。替换显示不删除占位；局部重建只更新指定槽位实例哈希，其他槽位与绑定保持不变。
- **Deco 前置**：缺资产槽位保持明确 `placeholder` 状态；`deco` 类型在资产替换后仍保留，为后续环境装饰占位和批量替换提供数据基础。

本轮是最小纵向契约闭环，不包含完整 Socket/Port schema、目录/压缩包/manifest 导入 UI、参数化组合件、城市级依赖升级或完整样本工作台。

## 修改记录

### 2026-12-29 · 首版

新增 `scripts/contracts/` 与 `G3A_SlotLoop`。24 项检查使用 12 槽位/3 族，覆盖任务归并与复用、AI/人工/程序候选、L1 发布、批量绑定、Recipe 重开、单槽位局部更新，以及缺溯源和开放网格时 Recipe/绑定/任务/发布目录零变化。
