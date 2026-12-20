# ADR-0006：AI Service Layer —— 默认关闭、多供应商、服务端预算

- 状态：已接受（Muxi 与 G老师 2026-12-20 提出的 Hybrid AI Architecture）
- 日期：2026-12-20
- 取代：v0.2 中“只接入 Claude Haiku”的方案

## 背景
当前付费 AI 预算为 0；Muxi 只有 Gemini 免费服务可用；未来可能在授权后使用 OpenAI。核心功能不能依赖 AI，也不能绑定单一供应商。

## 决定
- 一个独立的 AI Service Layer（`src/server/ai/`），支持 `off`（默认）、`gemini`、`openai` 三种模式，用环境变量切换。
- 业务代码只调用 `runAiTask(task, input)`，收到 `ok` 或 `fallback`；fallback 时使用规则逻辑。
- 输出统一用 Zod schema + `schema_version`；模型名来自配置；价格来自 `config/ai-pricing.json`。
- 服务端执行：开关、隐私、缓存、次数、预算检查；当前预算 0 时付费供应商一律拒绝。
- 隐私：**免费层（包括 Gemini 免费层）只允许使用 `test_fixture`，即虚构的或经 Muxi 确认的非敏感测试数据。真实个人数据在任何设置下都不发送到免费层。向付费层发送真实个人数据，需要 Muxi 明确批准。** 敏感度由服务端按数据来源判定（完整规则见 [ai-service-layer.md §4](../ai-service-layer.md)）。
- 预算检查采用“预留 → 结算”，M5 实现时必须通过并发测试。

## 后果
- 换供应商只需新增一个 provider 文件。
- M0–M4 不写任何 AI 代码；设计成本仅为文档和两张表。

## 考虑过的备选方案
- 直接在业务代码中调用某个 SDK：绑定供应商，难以控制预算。
- 第三方 AI 网关 / 路由服务：多一个第三方和潜在费用，个人版不需要。
- 复杂的多模型自动调度：过度设计。
