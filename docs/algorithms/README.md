# 推荐算法与游戏化文档（预留）

由 **G老师与 Muxi** 制定。

建议放置：

- `recommendation.md`：天气分档、温度区间、搭配模板、颜色 / 风格评分、反馈学习规则
- `gamification.md`：有效物品定义、星星与房间规则（技术实现见 [ADR-0005](../architecture/adr/0005-reward-ledger.md)）
- `ai-evals.md`：AI 任务的评估集与标准（只使用虚构或 CC0 测试图片）

技术约束：基础推荐必须是可以用普通代码实现的确定性规则，不依赖 AI；规则会实现为 `src/core/` 中的纯函数并配单元测试。
