# 文档地图

| 目录 | 内容 | 负责人 | 状态 |
|---|---|---|---|
| [`product/`](product/README.md) | 产品需求文档（PRD）、用户故事、各阶段验收标准 | G老师 + Muxi | 待编写 |
| [`design/`](design/README.md) | UI/UX、视觉规范、2.5D 家园风格与素材 | G老师 + Muxi | 待编写 |
| [`algorithms/`](algorithms/README.md) | 推荐算法规则、游戏化机制、AI Evals | G老师 + Muxi | 待编写 |
| [`architecture/`](architecture/overview.md) | 技术架构、数据模型、安全设计、AI Service Layer、ADR | C老师 | M0 版 |
| [`handoff/`](handoff/m0-cursor-tasks.md) | 各里程碑给 Cursor 的任务清单与验收标准 | C老师 | M0 版 |
| [`project/`](project/status.md) | 进度、路线、决策记录、[风险](project/risks.md) | C老师 + Muxi | M0 版 |
| [`history/`](history/README.md) | 历史版本说明 | — | — |

## 阅读顺序

- **新加入的 AI 协作者**：`/AGENTS.md` → `architecture/overview.md` → 当前里程碑的 `handoff/` 文件。
- **Muxi 想了解技术全貌**：`architecture/overview.md` → `architecture/adr/README.md`（每个决定为什么这样做）→ `project/status.md`。

## 避免重复的约定

- 规则只写在 `AGENTS.md`；其他文件引用它。
- “是什么”写在架构文档；“为什么”写在 ADR；“谁在什么时候做”写在 `handoff/` 和 `project/`。
- 产品规则（推荐、奖励数值、文案）以 `product/` 和 `algorithms/` 为准；技术文档只描述如何实现。
