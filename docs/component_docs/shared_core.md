# 共享内核（pcg_shared）

## 目标

两个工程（根工程与 PipeWeaver）共用的公共内核插件（`addons/pcg_shared/`），保证核心能力只有一份物理来源。

- **契约能力**：稳定 ID、格式迁移、编辑命令、确定性随机流、重建签名、原子保存和三类表面宿主接口。
- **共享方式**：根工程、PipeWeaver 和第三消费者通过相对目录链接使用同一物理来源，禁止双向复制同步；无 `.godot/` 缓存冷导入无重复类名、UID、Autoload 或插件缓存冲突。
- **共享内容**：Material Profile、编辑命令与确定性随机、规范化签名、表面宿主接口；2026-11-14 起新增共享网格原语、表面数学、共享类解析器与 JSON 文档骨架，移除多份重复实现。
- **边界**：PipeWeaver、CSG、领域资源和主程序保持独立，不为减少行数强行合并；共享链接一致性由 `tools/check_architecture.py` 门禁检查。

## 修改记录

### 2026-11-14 · 编辑历史释放
- 新增 `PCGEditCommandHistory.dispose()`，清空历史并释放内部非 RefCounted UndoRedo，避免工作台退出泄漏。

### 2026-10-29 · BASE-05 共享内核 Spike 与 BASE-06 契约评审
- 建立共享载体与 `docs/core_contracts.md` 公共契约。

### 2026-11-02 · v0.15.0 公共内核与共享迁移
- 正式迁移两个工程重复核心脚本；物理来源统一到根工程 `addons/pcg_shared/`。

### 2026-11-14 · 代码审查、共享原语与编辑器解耦
- 新增共享网格原语、表面数学、类解析与 JSON 骨架；架构检查纳入门禁；需求与验收文档新增代码审查要求。

### 2026-12-15 · 原生工作台恢复

- PCGAssetTask 支持立面挂点相对最小坐标约定 facade_min_mm，使用现有 origin_convention 字段。默认任务保持 root_center。
