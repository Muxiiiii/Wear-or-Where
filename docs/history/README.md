# 历史版本

技术可行性分析的早期版本保存在项目外部的私人文档中，不放入公开仓库：

- **v0.1**：初版技术可行性分析（项目原名 WearNest）。
- **v0.2 — Personal App Edition**：个人版架构与开发路线，已由 Muxi 确认，是当前架构文档的基础。

当前有效的技术架构以 [`../architecture/`](../architecture/overview.md) 为准。与 v0.2 相比的主要变化：

| 项目 | v0.2 | 当前 |
|---|---|---|
| 名称 | WearNest | Wear or Where? |
| 仓库 | Private | Public，无许可证（[ADR-0009](../architecture/adr/0009-public-repo-private-app.md)） |
| AI | 只接入 Claude Haiku | 多供应商 AI Service Layer：off / Gemini / OpenAI（[ADR-0006](../architecture/adr/0006-ai-service-layer.md)） |
| 无照片物品计奖 | 建议不计 | 计入，按属性哈希去重（[ADR-0005](../architecture/adr/0005-reward-ledger.md)） |
| 温度单位 | 中文摄氏 / 英文华氏 | 默认摄氏，与语言独立设置 |
| 签名链接有效期 | 1 小时 | 约 10 分钟 |
