# 项目协作约定

## 版本管理（GitHub）

- 远程仓库：<https://github.com/Nanolinb/pcg-pipeline>（`main` 分支）。
- 每次完成功能修改：更新 `docs/changelog.md`（日期 + 主题 + 改动 + 验证），提交并推送到 GitHub。

## 修改记录与组件文档

- `docs/changelog.md` 记录项目级修改历史，按日期倒序。
- 每个组件一份文档，位于 `docs/component_docs/<组件>.md`，结构固定为：
  1. **目标**——组件要达成什么样的目标（含完整功能解释）。
  2. **修改记录**——按日期追加。
- 每次修改若涉及某个组件，须同步在该组件文档的「修改记录」追加一条；若修改明显改变了组件目标，同时修订「目标」一节。
- 新组件上线时，新建对应文档并登记到 `docs/component_docs/README.md` 清单。

## 腾讯文档同步

- 组件文档与发布说明同步到腾讯文档空间「PCG 建筑群编辑系统」：<https://docs.qq.com/space/DZWNhamhvUGtoQmRJ>。
- 版本记录以 `docs/releases/版本汇总.md` 为单一维护源（已合并 v0.13.0～v0.16.2 及未发布更新），更新后重新上传同名文件替换。
- 上传方式：空间「知识模式」→「添加资料」→「选择文件」，本地文件位于 `docs/component_docs/` 与 `docs/releases/`；内置浏览器已登录 docs.qq.com 时可直接代为上传。
