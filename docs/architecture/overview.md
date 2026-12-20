# 技术架构总览（Personal App Edition）

> 状态：M0 交接版 · 2026-12-20 · 维护人：C老师（Technical Architect）
> 本文是技术架构的**定稿入口**。历史分析报告见 [`docs/history/`](../history/README.md)。
> 每个关键决定的理由见 [`adr/`](adr/README.md)，本文只写“是什么”。

## 1. 一句话架构

**一个 Next.js 应用 + 两个免费服务（Supabase、Open-Meteo）+ 一个默认关闭的可选 AI 层。**
没有单独的后端服务器、没有队列、没有微服务。

```mermaid
flowchart LR
  subgraph Device["Muxi 的手机 / 电脑（浏览器 / PWA）"]
    UI["Next.js 页面<br/>（React）"]
    BG["浏览器端处理<br/>EXIF 去除 · 压缩 · 取色<br/>可选背景移除"]
  end
  subgraph Vercel["Vercel Hobby（免费）"]
    SRV["Next.js 服务端<br/>Route Handlers / Server Actions"]
    CORE["src/core<br/>推荐 · 奖励 · 天气规则<br/>（纯 TypeScript）"]
    AI["src/server/ai<br/>AI Service Layer<br/>默认 off"]
    EXT["src/server/external<br/>天气封装 + 缓存"]
  end
  subgraph Supabase["Supabase Free（dev / prod 两个项目）"]
    AUTH["Auth<br/>邮箱验证码 · 关闭注册"]
    DB["Postgres<br/>RLS"]
    ST["Storage<br/>私有桶 wardrobe"]
  end
  OM["Open-Meteo<br/>免费天气 API"]
  GEM["Gemini（可选）"]
  OAI["OpenAI（未来可选）"]

  UI --> SRV
  UI -- "用户 JWT（anon/publishable key）" --> DB
  UI -- "上传 / 签名链接" --> ST
  SRV --> CORE
  SRV --> AI
  SRV --> EXT --> OM
  AI -. 默认关闭 .-> GEM
  AI -. 需批准 + 预算 .-> OAI
  SRV --> DB
  UI --> AUTH
```

**本地开发**：Next.js 跑在 Muxi 的电脑上，连接 Supabase **dev** 项目。
**私人云端**（M2 起）：同一份代码跑在 Vercel 上，连接 Supabase **prod** 项目。两者只有环境变量不同。

## 2. 技术栈

| 层 | 选择 | 许可证 | 备注 |
|---|---|---|---|
| 运行时 | Node.js 26 LTS（npm 随附） | MIT | 本地、Cursor Cloud、CI、Vercel 统一，见 ADR-0011 |
| 框架 | Next.js（App Router）+ React + TypeScript | MIT | 初始化时使用当时的稳定版并锁定版本 |
| 样式 | Tailwind CSS（+ 按需复制 shadcn/ui 组件） | MIT | |
| 国际化 | next-intl（不使用 URL 语言前缀） | MIT | 语言存 cookie + profiles |
| 校验 | Zod | MIT | 环境变量、表单、AI 结构化输出 |
| 数据库 / 登录 / 文件 | Supabase（`@supabase/supabase-js` + `@supabase/ssr`） | MIT | Free 计划 |
| 天气 | Open-Meteo | 数据 CC BY 4.0；免费版限非商业 | 需在页面署名 |
| 测试 | Vitest（单元）、Playwright（E2E，M1 起） | MIT / Apache-2.0 | |
| 代码质量 | ESLint、Prettier | MIT | |
| 托管 | Vercel Hobby | 条款：个人非商业 | M2 起 |
| CI | GitHub Actions | 公开仓库标准 runner 免费 | |
| 2.5D 家园（M4） | CSS 等距视角 + dnd-kit | MIT | 素材优先 CC0 |
| 背景移除（M1，可选） | Transformers.js + BiRefNet_lite（ONNX） | Apache-2.0 / MIT | 浏览器端运行，需真机测试 |
| PWA | Web App Manifest；Service Worker 在 M2 再加 | — | 见安全设计 §6 |

**明确不使用**：ORM、monorepo、Edge Functions、pgvector、消息队列、状态管理库、分析/广告/错误监控 SDK、AGPL/非商业许可的背景移除方案。

## 3. 代码组织原则

1. **规则与框架分离**：`src/core/` 中的推荐、奖励、天气判断是纯函数，不 import React / Next / Supabase，便于测试，也便于将来移动端复用。
2. **一个入口访问一个外部系统**：数据库与存储只经过 `src/lib/supabase/`；天气只经过 `src/server/external/`；AI 只经过 `src/server/ai/`。将来换服务时只改这些地方。
3. **服务端边界清晰**：所有用到密钥的代码放在 `src/server/`，文件顶部 `import 'server-only'`，防止被打包进浏览器。
4. **数据库是规则的最后一道防线**：RLS、唯一约束和触发器保证“只能看自己的数据”和“不会重复计奖”，即使前端代码有 bug 也成立。

## 4. 建议目录结构

M0 由 Cursor 创建框架部分；标注“（M1+）”的目录在对应阶段再建，不要提前建空壳。

```text
Wear-or-Where/
├── AGENTS.md                 # 共同开发规范（必读）
├── CLAUDE.md                 # Claude 专属指引
├── README.md
├── .cursor/rules/            # Cursor 规则：指向 AGENTS.md
├── .env.example              # 环境变量模板（无真实值）
├── .nvmrc                    # Node.js 版本：26
├── .github/workflows/ci.yml  # lint · typecheck · test · build · 许可证检查
├── docs/
│   ├── README.md             # 文档地图
│   ├── product/              # PRD、用户故事、验收标准（G老师 + Muxi）
│   ├── design/               # UI/UX、视觉规范（G老师）
│   ├── algorithms/           # 推荐算法、游戏化规则、AI Evals（G老师）
│   ├── architecture/         # 架构、数据模型、安全、AI 层、ADR（C老师）
│   ├── handoff/              # 给 Cursor 的阶段任务清单
│   ├── project/              # 进度、决策记录、风险
│   └── history/              # 历史版本说明
├── messages/
│   ├── zh.json
│   └── en.json
├── public/                   # manifest、图标（虚构/自绘素材）
├── src/
│   ├── app/                  # Next.js 路由（页面、Route Handlers）
│   │   ├── login/
│   │   ├── (app)/            # 登录后才能访问的页面
│   │   └── api/
│   ├── components/           # 通用 UI 组件
│   ├── core/                 # 纯业务规则（无框架依赖）+ 单元测试
│   │   ├── rewards/          # （M4）
│   │   ├── weather/          # （M3）
│   │   ├── recommendation/   # （M3）
│   │   └── ai/               # AI 任务类型与输出 Schema（纯类型，M5 前只放类型）
│   ├── lib/
│   │   ├── env.ts            # 用 Zod 校验环境变量，区分 server / public
│   │   └── supabase/         # browser / server 客户端（数据库 + 存储的唯一入口）
│   ├── server/               # 仅服务端（import 'server-only'）
│   │   ├── auth/             # 白名单检查
│   │   ├── external/         # （M3）Open-Meteo 封装 + 缓存
│   │   └── ai/               # （M5 或经批准后）AI Service Layer
│   ├── i18n/                 # next-intl 配置
│   └── proxy.ts              # 请求拦截：未登录跳转登录页（Next.js 16 起由 middleware.ts 更名为 proxy.ts，以初始化时的版本为准）
├── supabase/
│   ├── config.toml           # `supabase init` 生成
│   ├── migrations/           # SQL 迁移（唯一的表结构来源）
│   └── tests/                # RLS 与奖励规则测试（只在本地或 dev 运行）
└── tests/e2e/                # （M1+）Playwright
```

## 5. 环境与部署

| 环境 | 运行位置 | Supabase 项目 | 说明 |
|---|---|---|---|
| local | Muxi 的电脑 `npm run dev` | dev | 日常开发；可随时清空 |
| preview（可选） | Vercel 预览部署 | dev | 建议开启 Vercel Authentication |
| production | Vercel Hobby，`*.vercel.app` 免费域名 | prod | M2 起；只有 Muxi 能登录 |

- 本地开发**不要求安装 Docker**，直接连 dev 项目。如果将来想完全离线开发，可选用 Supabase CLI 本地栈（需要 Docker）。
- 所有云端资源都由 **Muxi 本人账号创建**，保持免费计划、不绑定支付方式；超额时服务暂停而不是扣费。
- 环境变量清单见 [`/.env.example`](../../.env.example)。

## 6. 相关文档

- 数据模型：[`data-model.md`](data-model.md)
- 安全设计（RLS、Storage、登录、PWA、密钥）：[`security.md`](security.md)
- AI Service Layer 与预算控制：[`ai-service-layer.md`](ai-service-layer.md)
- 架构决策记录：[`adr/`](adr/README.md)
- 开发路线与进度：[`../project/status.md`](../project/status.md)
