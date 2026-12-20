# AI Service Layer 设计与预算控制

> 状态：接口设计（不实现）· 2026-12-20
> 当前付费 AI 预算：**0 美元**。当前 AI 模式：**off**。
> 现阶段只设计接口和扩展方案；**不实现多模型调度、不调用任何付费模型**。

## 1. 目标与边界

**AI 是增强，不是地基。** 以下功能永远不依赖 AI：基础穿搭推荐、天气判断、星星奖励、物品管理。

AI 只用于（每项可单独开关）：

| 任务 ID | 用途 | 输入 | 无 AI 时的替代 |
|---|---|---|---|
| `garment_attributes` | 识别衣物类别、颜色、材质、保暖等级等，**作为建议值**预填表单 | 单件衣物图（最好是抠图后的） | 手动点选 + 浏览器端取色 |
| `style_analysis` | 分析单品或衣橱的风格标签 | 衣物属性（文字） | 用户手动标签 |
| `outfit_aesthetic` | 对一套穿搭给出审美评分和建议 | 衣物属性 + 拼图（可选） | 规则引擎的颜色/风格评分 |
| `recommendation_rerank` | 在规则引擎的候选中重新排序并给出理由 | 候选穿搭（文字）+ 天气摘要（不含位置） | 规则引擎排序 + 模板理由 |

具体用哪些任务、效果怎么评估，由 G老师在 `docs/algorithms/` 中定义（AI Evals）。

## 2. 三种模式

| `AI_MODE` | 含义 | 前提 |
|---|---|---|
| `off`（默认） | 不调用任何 AI。所有 AI 入口直接返回“降级” | 无 |
| `gemini` | 使用 Gemini API（当前为免费层） | Muxi 确认 API Key、可用模型、额度和数据条款；**免费层只用虚构测试图片** |
| `openai` | 使用 OpenAI API | Muxi 明确授权、配置 Key、设定预算 > 0 |

切换模式只改环境变量，不改业务代码。

## 3. 架构

```text
页面 / Server Action
        │  aiService.run('garment_attributes', input)
        ▼
src/server/ai/service.ts         ← 唯一入口（import 'server-only'）
  1. 开关检查   AI_MODE、AI_TASKS_ENABLED、profiles.ai_settings
  2. 隐私检查   输入的 sensitivity 是否允许发给当前供应商
  3. 缓存检查   ai_results（user_id, task, input_hash, schema_version）
  4. 限额检查   今日 / 本月次数（ai_usage）
  5. 预算检查   本月已用 + 本次最大估算费用 ≤ 月预算
  6. 调用供应商 providers/gemini.ts | providers/openai.ts
  7. 校验输出   Zod schema（src/core/ai/schemas.ts）
  8. 记录       ai_usage（每次，包括被拦截的）+ ai_results（成功时）
        │
        ▼
返回 { status: 'ok', data } 或 { status: 'fallback', reason }
调用方收到 fallback 时，使用规则逻辑 / 手动输入
```

### 3.1 接口草案（TypeScript，供 Cursor 实现时参考）

```ts
// src/core/ai/types.ts —— 纯类型，无框架依赖
export type AiProviderId = 'gemini' | 'openai';
export type AiMode = 'off' | AiProviderId;

export type AiTask =
  | 'garment_attributes'
  | 'style_analysis'
  | 'outfit_aesthetic'
  | 'recommendation_rerank';

/** 输入数据的敏感程度，决定能发给哪个供应商 */
export type Sensitivity =
  | 'test_fixture'     // 仓库中的虚构测试数据
  | 'personal_text'    // 真实衣物的文字属性
  | 'personal_photo';  // 真实照片

export interface AiInput {
  sensitivity: Sensitivity;
  text?: string;
  images?: { mimeType: 'image/webp' | 'image/jpeg' | 'image/png'; bytes: Uint8Array }[];
}

export type FallbackReason =
  | 'ai_off' | 'task_disabled' | 'no_api_key'
  | 'privacy_blocked' | 'budget_exceeded' | 'limit_reached'
  | 'provider_error' | 'rate_limited' | 'timeout' | 'invalid_output';

export type AiOutcome<T> =
  | { status: 'ok'; data: T; source: 'ai' | 'cache'; provider: AiProviderId; model: string }
  | { status: 'fallback'; reason: FallbackReason };
```

```ts
// src/server/ai/provider.ts —— 每个供应商实现同一个接口
export interface StructuredRequest {
  model: string;                 // 来自配置，不硬编码
  instructions: string;          // 版本化的提示词（src/server/ai/prompts/<task>.v<N>.ts）
  input: AiInput;
  jsonSchema: object;            // 由 Zod schema 生成，要求供应商返回结构化 JSON
  maxOutputTokens: number;
  timeoutMs: number;
}

export interface ProviderResponse {
  rawJson: unknown;              // 交给 Zod 校验
  usage: { inputTokens: number; outputTokens: number };
  model: string;                 // 供应商实际返回的模型名
}

export interface AiProvider {
  id: AiProviderId;
  isConfigured(): boolean;       // Key 是否存在
  isPaid(): boolean;             // 决定预算检查和隐私规则
  generateStructured(req: StructuredRequest): Promise<ProviderResponse>;
}
```

```ts
// src/server/ai/service.ts —— 应用唯一调用的函数
export async function runAiTask<T>(
  task: AiTask,
  input: AiInput,
  opts?: { forceRefresh?: boolean },
): Promise<AiOutcome<T>>;
```

### 3.2 为什么这样设计

- **统一的结构化输出**：每个任务的输出用 Zod schema 定义并带 `schema_version`。无论哪家模型，结果都被转换成同一种格式存储。换供应商时，只需新增一个 provider 文件。
- **核心逻辑不绑定供应商**：业务代码只认识 `runAiTask` 和 `AiOutcome`，不认识 Gemini 或 OpenAI。
- **模型名不硬编码**：模型名来自环境变量（见 `.env.example`），供应商更新模型时只改配置。
- **提示词版本化**：`prompt_version` 记录到 `ai_results`，方便 G老师做 Evals 对比。

## 4. 隐私规则（服务端强制执行）

> **本节是 AI 隐私规则的唯一完整版本。** `AGENTS.md`、`security.md` 和 ADR-0006 只引用本节的一句话摘要：
> **免费层（包括 Gemini 免费层）只允许使用 `test_fixture`，即虚构的或经 Muxi 确认的非敏感测试数据。真实个人数据在任何设置下都不发送到免费层。向付费层发送真实个人数据，需要 Muxi 明确批准。**

### 4.1 数据分类

| 敏感度 | 定义 | 例子 |
|---|---|---|
| `test_fixture` | 虚构的或经 Muxi 确认的非敏感测试数据，存放在仓库的 `tests/fixtures/ai/` 中，并在该目录的 `MANIFEST.md` 中登记来源、许可证和 Muxi 的确认日期 | 自绘的衣服图、CC0 商品图、虚构的属性 JSON |
| `personal_text` | 来自数据库的真实衣物文字属性、穿搭记录、反馈 | 真实衣物名称、颜色、风格标签 |
| `personal_photo` | 来自 Storage 的任何真实照片（包括抠图和缩略图） | 衣物照片 |

**敏感度由服务端根据数据来源判定，不接受客户端声明。** 只有从 `tests/fixtures/ai/` 读取的数据才能标为 `test_fixture`；从数据库或存储桶读取的数据一律是 `personal_*`。

### 4.2 允许矩阵

| 敏感度 | AI off | 免费层（Gemini 免费层等） | 付费层（条款写明不以 API 数据训练） |
|---|---|---|---|
| `test_fixture` | — | ✅ | ✅ |
| `personal_text` | — | ❌ **始终禁止** | 仅当 `AI_ALLOW_PERSONAL_DATA=true` |
| `personal_photo` | — | ❌ **始终禁止** | 仅当 `AI_ALLOW_PERSONAL_DATA=true` |

- `AI_ALLOW_PERSONAL_DATA` 默认 `false`，只有 Muxi 明确批准后才能改为 `true`。它**对免费层不起作用**。
- 供应商是否属于“免费层”由服务端配置决定（`provider.isPaid()`），接入前按官方条款核实。Gemini 免费层的数据可能被用于改进产品并经人工审阅（[条款](https://ai.google.dev/gemini-api/terms_preview)，2026-12-20 核实）。
- 任何模式下都**不发送**：位置、邮箱、姓名、家庭地址、照片元数据（EXIF）。发送图片前一律使用已去除 EXIF 的版本。
- 被拦截的请求记为 `ai_usage.status = 'blocked_privacy'`，并降级为规则逻辑。

## 5. 缓存

- 缓存键：`(user_id, task, input_hash, schema_version)`。`input_hash` = 规范化输入（图片字节 + 文本）的 SHA-256。
- 同一张图片的属性识别**只调用一次**；结果存在 `ai_results`，之后直接返回 `source: 'cache'`。
- 修改提示词但不改输出格式时，默认复用旧结果；需要重新分析时传 `forceRefresh`（同样受预算限制）。
- 缓存命中也写一条 `ai_usage`（`status = 'cache_hit'`，费用 0），方便统计节省了多少调用。

## 6. 预算与限额

### 6.1 三道关

1. **我们的服务端**（最重要，不依赖供应商）：每次调用前检查次数和预算，超限直接降级。
2. **供应商控制台**：如果将来使用付费 API，使用预付费额度 + 关闭自动充值作为硬上限（以控制台当时提供的选项为准，需 Muxi 操作）。
3. **缓存**：减少重复调用。

### 6.2 服务端检查逻辑

```text
if AI_MODE == 'off'                                  → fallback(ai_off)
if task 不在 AI_TASKS_ENABLED 或用户关闭了该任务        → fallback(task_disabled)
if provider 的 Key 缺失                               → fallback(no_api_key)
if 隐私规则不允许                                      → fallback(privacy_blocked)
if 命中缓存且非 forceRefresh                           → ok(cache)
if 今日调用 ≥ AI_DAILY_CALL_LIMIT 或本月 ≥ AI_MONTHLY_CALL_LIMIT → fallback(limit_reached)
if provider 是付费的:
    if AI_MONTHLY_BUDGET_USD == 0                     → fallback(budget_exceeded)
    if 价格配置里找不到该模型                           → fallback(budget_exceeded)   # 宁可不调，也不盲调
    最大估算 = 输入 token 估算 × 输入单价 + maxOutputTokens × 输出单价
    if 本月已用 + 最大估算 > AI_MONTHLY_BUDGET_USD     → fallback(budget_exceeded)
调用 → 成功：按实际 token 计算费用写 ai_usage
     → 429：fallback(rate_limited)；超时：fallback(timeout)；其他：fallback(provider_error)
     → 输出不符合 schema：fallback(invalid_output)（不重试，避免重复计费）
```

- **并发安全（M5 实现时必须做到）**：“检查预算 → 调用 → 记账”不能被并发请求同时通过。做法是先“预留”再“结算”：
  1. 在一个数据库事务中，对当前用户加锁（例如 `pg_advisory_xact_lock`），计算“本月已结算 + 已预留”的金额和次数；
  2. 未超限时写入一条 `ai_usage`（`status = 'reserved'`，`estimated_cost_usd` = 本次最大估算），提交事务；
  3. 调用结束后，把这条记录更新为实际状态和实际费用（失败时费用为 0）；
  4. 超过一定时间仍为 `reserved` 的记录按最大估算计入，宁可多算，不可少算。
  M5 的验收必须包含并发测试：例如同时发出 20 个请求、预算只够 3 个时，最多只有 3 个真正调用供应商。
- 免费层的调用费用记为 0，但仍然计入次数限额（次数检查同样使用上面的预留机制）。
- 本月已用 ≥ `AI_BUDGET_WARN_RATIO` × 预算时，设置页显示预算预警。
- “本月”按 UTC 自然月计算。
- **当前月预算为 0，所以即使误填了 OpenAI Key，也不会产生任何付费调用。**

### 6.3 价格配置

价格不写在代码里，而是放在 `config/ai-pricing.json`（实现阶段创建，可以提交到仓库，因为不含密钥）：

```json
{
  "verified_at": "YYYY-MM-DD",
  "currency": "USD",
  "models": {
    "<provider>:<model-name>": {
      "input_per_million_tokens": 0,
      "output_per_million_tokens": 0,
      "source": "<官方价格页链接>"
    }
  }
}
```

接入前由 Cursor 从官方价格页核实并填写，PR 中附来源链接，由 Muxi 确认。

### 6.4 设置页（实现阶段）

- AI 总开关和每个任务的开关（写入 `profiles.ai_settings`；服务端 `AI_MODE` 仍是总闸）。
- “本月 AI 已用 $x.xx / $y.yy · 今日 n / N 次”。
- 当前模式和降级原因的简要说明。

## 7. 实施顺序

| 阶段 | 内容 |
|---|---|
| M0 | 只有本文档和数据库表（`ai_usage`、`ai_results`）；`.env.example` 中有变量名。**不写 AI 代码。** |
| M1–M4 | 所有功能按 AI off 实现。表单设计上预留“建议值”填充位置。 |
| M5（可选，需批准） | 1. 实现 `src/core/ai` 类型与 schema、`src/server/ai/service.ts` 的检查逻辑和单元测试（用假的 provider），包括隐私矩阵测试和**并发预算测试**（§6.2）。2. Muxi 确认 Gemini Key、模型、额度和条款后，接入 Gemini provider，只用 `test_fixture`。3. G老师完成 Evals 后，再讨论是否以及何时启用付费 OpenAI。 |

## 8. 密钥规则

- `GEMINI_API_KEY`、`OPENAI_API_KEY` 只在服务端读取，没有 `NEXT_PUBLIC_` 前缀。
- 不写入日志、错误信息、`ai_usage` 表、客户端构建产物或 GitHub。
- 错误日志只记录：任务 ID、供应商、模型、状态码、降级原因。
- 未经 Muxi 明确授权：不启用付费 API、不绑定支付方式、不开启自动充值。
