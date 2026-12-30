# M0 开发任务清单 —— 项目地基（给 Cursor）

> 状态：进行中（交接 PR #1 已于 2026-12-20 合并） · 更新于 2026-12-30
> 开工前必读：[`AGENTS.md`](../../AGENTS.md)、[`architecture/overview.md`](../architecture/overview.md)、[`architecture/security.md`](../architecture/security.md)

## M0 的目标

搭好一个**能登录、能中英切换、能连上 dev 数据库、CI 全绿**的空壳 App。
**M0 不做任何产品功能**（衣橱、天气、推荐、星星、房间、AI 都不做）。

完成后 Muxi 可以：在自己电脑上运行 App → 用邮箱验证码登录 → 看到一个中英文可切换的空白首页 → 退出登录。

## 开工前：Muxi 需要完成的操作

这些涉及创建账号、云端资源或仓库设置，**由 Muxi 本人操作**，AI 不代做。全部免费，不需要绑定支付方式。

| # | 操作 | 说明 |
|---|---|---|
| H0 | 在 Mac 上安装 Node.js 26 | 与现有 Node 22 **并存**，不需要卸载；可以和 G老师、Cursor 一起选择安装方式（见 ADR-0011） |
| H1 | 审核并合并本交接 PR | 合并后 Cursor 才开始 M0 |
| H2 | 开启 GitHub 免费安全功能 | 仓库 Settings → Advanced Security（或 Code security）：开启 Secret Protection / Secret scanning、Push protection、Dependabot alerts |
| H3 | 为 `main` 设置规则集 | Settings → Rules → Rulesets → New branch ruleset：目标 `main`；勾选 “Require a pull request before merging”、“Block force pushes”；M0 的 CI 合并后再加 “Require status checks to pass” |
| H4 | 创建 Supabase 账号和 **dev** 项目 | 免费计划，不绑卡。项目名建议 `wear-or-where-dev`。prod 项目等到 M2 再建 |
| H5 | 在 dev 项目中关闭公开注册，手动添加自己的账号（用注册 Supabase 时的同一个邮箱，见 security.md §2） | Authentication → Sign In / Providers：关闭 “Allow new users to sign up”；Users → Add user |
| H6 | 修改登录邮件模板以显示验证码 | Authentication → Emails → Magic Link 模板中加入 `{{ .Token }}`（Cursor 实现时会按当时文档确认具体位置） |
| H7 | 把 dev 项目的 URL、publishable key、secret key 填入本地 `.env.local` | **不要发到聊天里，不要提交到 GitHub** |
| H8 | 批准把初始迁移应用到 dev 项目 | 在 M0-07 的 PR 中回复确认 |

## 任务列表

每个任务一个分支、一个 PR（可以把很小的任务合并为一个 PR，但不要超过 3 个）。分支名示例：`chore/m0-01-init-nextjs`。

### M0-01 初始化 Next.js 项目

- 使用当时稳定版的 Next.js（App Router、TypeScript、Tailwind、ESLint、`src/` 目录、npm）。
- ⚠️ `create-next-app` 会拒绝在非空目录中运行（仓库里已有 `AGENTS.md`、`CLAUDE.md`、`docs/`、`supabase/`、`.cursor/`、`.env.example`、`.gitignore`）。请在**临时目录**生成项目，再把文件移入仓库，并**合并**而不是覆盖已有的 `.gitignore`、`README.md`、`AGENTS.md`、`CLAUDE.md`。如果生成器自带 `AGENTS.md` / `CLAUDE.md`，把其中有用的内容合并进现有文件，在 PR 中说明。
- **Node.js 26 LTS**（见 [ADR-0011](../architecture/adr/0011-nodejs-26-lts.md)）：开工前确认 Cursor Cloud 环境为 Node 26，并在 PR 中贴出 `node -v` 和 `npm -v`；添加 `.nvmrc`（内容 `26`）和 `package.json` 的 `"engines": { "node": "26.x" }`。**不要求、也不要尝试卸载** Muxi 电脑上现有的 Node 22；如需帮 Muxi 配置本地 Node 26，先提出方案（与 22 并存）并经确认。
- 锁定依赖版本（提交 `package-lock.json`）。
- 脚本：`dev`、`build`、`start`、`lint`、`typecheck`（`tsc --noEmit`）、`test`、`format`（`prettier --write .`）、`format:check`（`prettier --check .`）、`licenses:check`。

**验收**：在 Node 26 下 `npm ci && npm run lint && npm run typecheck && npm run build` 全部通过；`package-lock.json` 由 Node 26 自带的 npm 生成；已有文档文件内容未丢失。

### M0-02 代码规范与目录骨架

- TypeScript `strict: true`；路径别名 `@/*` → `src/*`。
- Prettier（与 ESLint 不冲突）。
- 按 [`overview.md` §4](../architecture/overview.md) 只创建 M0 需要的目录：`src/app`、`src/components`、`src/core`、`src/lib`、`src/server`、`src/i18n`、`messages/`。**不要为后续阶段创建空目录或空文件。**

**验收**：`npm run format:check` 通过（不要用 `npm run format -- --check`：它会直接改写文件并返回成功）；目录结构与文档一致。

### M0-03 单元测试框架

- 安装 Vitest（MIT），配置只运行 `src/**/*.test.ts`。
- 写一个示例：`src/core/units/temperature.ts`（摄氏 ↔ 华氏转换，数据库统一存摄氏）及其测试。这是 M3 会用到的真实工具函数，不是产品功能。

**验收**：`npm test` 通过；`src/core/` 中没有 import React / Next / Supabase。

### M0-04 环境变量校验

- `src/lib/env.ts`：用 Zod 分别定义 `serverEnv` 与 `publicEnv`。服务端变量所在模块 `import 'server-only'`。
- 必填变量缺失时，启动或构建时报出清楚的错误信息（不打印变量值）。
- `AI_*` 变量在 M0 只做解析和默认值（`AI_MODE` 默认 `off`），不实现 AI 功能。

**验收**：删除 `.env.local` 中的某个必填项，`npm run dev` 给出明确提示；浏览器打包产物中搜索不到 `SUPABASE_SECRET_KEY` 的值。

### M0-05 国际化（中 / 英）

- next-intl，**不使用 URL 语言前缀**；当前语言存在 cookie 中（M1 起同步到 `profiles.locale`）。
- `messages/zh.json`、`messages/en.json`，默认中文。
- 页面右上角语言切换。
- 页面标题与 PWA 名称使用 “Wear or Where?”。

**验收**：所有界面文字来自 messages 文件；切换语言后刷新页面仍保持；中英文页面都没有缺失的文案键。

### M0-06 Supabase 客户端与登录

依赖：H4–H7。

- `@supabase/supabase-js` + `@supabase/ssr`；在 `src/lib/supabase/` 中提供 browser 和 server 两个客户端（Cookie 会话）。
- `/login` 页面：输入邮箱 → 发送验证码（`signInWithOtp`，`shouldCreateUser: false`）→ 输入 6 位验证码（`verifyOtp`）→ 跳转首页。
- 请求拦截（Next.js 16 为 `src/proxy.ts`；如果初始化的版本仍使用 `middleware.ts`，以版本为准并在 PR 中说明）：未登录访问任何页面或接口 → 跳转 `/login`；刷新会话 Cookie。
- `src/server/auth/allowlist.ts`：检查当前用户邮箱是否在 `ALLOWED_EMAILS` 中，不在则退出登录并显示“无权限”。
- 退出登录：`signOut` + 清除应用的 localStorage / Cache Storage / IndexedDB（为 M2 的 PWA 做准备）+ 用整页跳转（不是客户端路由跳转）回到 `/login`，以清除 Next.js 保留在浏览器内存中的页面。
- 考虑 Supabase 默认邮件服务的限制（见 [security.md §2](../architecture/security.md)）：
  - 发送验证码后，按钮显示倒计时，防止连续点击；
  - 达到发送上限时显示友好的中英文提示（“验证码发送太频繁，请稍后再试”），而不是技术错误；
  - 登录页说明“请使用 Supabase 组织成员邮箱”（只在 dev 环境显示）。
- 日志中不得打印邮箱、验证码或 token。

**SSR Cookie 与会话：实现前先核对官方文档**

实现前阅读当时的 [Supabase Next.js 服务端登录文档](https://supabase.com/docs/guides/auth/server-side/nextjs)，并在 PR 中写明核对日期和与下列要点的差异。以下是 2026-12-20 核对的要点：

- Cookie 适配器只使用 `getAll()` / `setAll()`。在 Server Components 中写 Cookie 可能失败，按文档用 try/catch 忽略（由请求拦截层负责刷新）。
- 请求拦截层调用 `supabase.auth.getClaims()` 刷新并校验会话，把刷新后的 Cookie 同时写到请求和响应上，并**原样返回**文档中的 `supabaseResponse`（如需返回其他响应，先复制 Cookie 和缓存头）。
- 服务端保护页面和数据时用 `getClaims()`（校验 JWT 签名）；需要最新用户信息时用 `getUser()`。**不要在服务端信任 `getSession()`。**
- 带 `Set-Cookie` 的响应不能被共享缓存：按文档设置缓存头，登录后页面不使用静态缓存（ISR）。
- Next.js 16 使用 `proxy.ts`；Next.js 15 及以前使用 `middleware.ts`。用错文件名时，会话不会刷新，用户会被意外退出。

**验收**：
- Muxi 能用自己的邮箱收到验证码并登录。
- 未登录访问 `/` 和任意 `/api/*` 都被拦截。
- 用一个**不在白名单**的虚构测试账号（仅在 dev 项目中创建，测试后删除）无法进入首页。
- 退出登录后，浏览器后退按钮看不到登录后的内容。
- 会话续期：把 dev 项目的 JWT 有效期临时调短（或等待过期）后刷新页面，仍保持登录且 Cookie 被更新；测试后恢复设置。
- PR 中附上实际的 Cookie 名称、属性（HttpOnly、Secure、SameSite、Path）截图或说明，并确认响应中没有把会话写进可被共享缓存的页面。

### M0-07 数据库迁移、函数权限与 RLS 测试

依赖：H8（Muxi 批准后才能对 dev 执行）。

- 先在本地运行数据库测试（[`supabase/tests/README.md`](../../supabase/tests/README.md) 方式 A 或 B），确认通过后再申请对 dev 执行。
- `npx supabase init`（只生成 `supabase/config.toml`，**不要覆盖**已有的 `migrations/` 和 `tests/`）。
- 用 Supabase CLI（通过 `npx supabase`，不全局安装）关联 **dev** 项目，`supabase db push` 应用迁移。
- 在 dev 上运行 `supabase/tests/rls_and_rewards_test.sql`（方式 C；整个脚本在事务中执行并回滚，不留下数据）。
- **真实环境中的函数权限检查**（在 dev 的 SQL 编辑器中执行，把结果贴到 PR）：
  ```sql
  select p.proname,
         has_function_privilege('anon', p.oid, 'execute')          as anon,
         has_function_privilege('authenticated', p.oid, 'execute') as authenticated,
         has_function_privilege('service_role', p.oid, 'execute')  as service_role
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' order by 1;
  ```
  预期：只有 `claim_room` 和 `reward_rules` 对 `authenticated` 为 true，其余全部为 false。
- **默认授权是否生效**：在 dev 上临时创建一个测试函数（`create function public.zz_probe() returns int language sql as 'select 1';`），用上面的查询确认它对 anon / authenticated 不可执行，然后删除它。
- **非白名单用户直接访问 Supabase Data API**（不经过 App）：
  1. 用一个本地脚本（只在本机运行，使用 dev 的 secret key，脚本不提交密钥）创建虚构测试用户 `probe@example.test`，用 `auth.admin.generateLink` 取得登录令牌并换取会话，不需要收邮件。
  2. 用该用户的 JWT 直接调用 Data API（REST），确认：读 `garments`、`reward_ledger`、`garment_fingerprints` 只能得到自己的空结果，看不到 Muxi 的任何数据；写 `reward_ledger` / `garment_fingerprints` 被拒绝；`rpc/record_garment_fingerprints` 等内部函数不可调用；修改 `garments.id` / `user_id` 被拒绝；读取 `wardrobe` 桶中别人的路径失败。
  3. 只用 publishable / anon key、不带用户 JWT 时，所有表都读不到数据。
  4. 测试后删除测试用户，并在 PR 中贴出每项结果（不贴任何密钥或真实数据）。
- 如果迁移在真实 Supabase 上报错（例如权限、默认授权与本地模拟环境不同），**不要随意改动安全相关语句**，在 PR 中说明错误，由 Claude 审查修正。

**验收**：迁移成功；dev 上测试输出 `ALL RLS/REWARD TESTS PASSED`；函数权限查询结果符合预期；Data API 探测全部符合预期；Supabase 控制台显示所有表的 RLS 均已启用；`wardrobe` 存储桶为私有；本地测试按 README 可以复现。

### M0-08 PWA 清单（不含 Service Worker）

- `src/app/manifest.ts`（或 `public/manifest.webmanifest`）：名称 “Wear or Where?”、短名称、主题色、`display: standalone`、占位图标（自绘或 CC0）。
- **不要添加 Service Worker**（见 [ADR-0010](../architecture/adr/0010-pwa-no-private-cache.md)）。

**验收**：Chrome DevTools → Application → Manifest 无错误。

### M0-09 CI 与许可证检查

- `.github/workflows/ci.yml`：使用 `actions/setup-node` 的 `node-version-file: .nvmrc`（Node 26）；在 PR 和推送到 `main` 时运行 `npm ci`、`lint`、`format:check`、`typecheck`、`test`、`build`、`licenses:check`。
- CI 中增加数据库测试任务：使用 GitHub Actions 的 `postgres` 服务容器（与 Supabase 相同的大版本），运行 `bash supabase/tests/local/run.sh`。不连接任何 Supabase 项目。
- CI **不需要任何密钥**：构建时用占位的公开环境变量（例如 `https://example.supabase.co`），不连接真实数据库。
- `licenses:check`：使用 `license-checker-rseidelsohn`（BSD-3-Clause）或同类工具，按 [ADR-0007](../architecture/adr/0007-license-policy.md) 的白名单检查生产依赖；遇到禁止类许可证时失败；已确认的例外按 ADR-0007 逐个包名列出。注意 `UNLICENSED`（未授权使用）不等于 `Unlicense`，不得放入白名单。
- 只使用 GitHub 官方 Action（如 `actions/checkout`、`actions/setup-node`），并固定主版本。

**验收**：PR 上 CI 全绿；故意加入一个 GPL 依赖时许可证检查失败（验证后移除）；Muxi 可以在规则集中把 CI 设为必须通过（H3）。

### M0-10 README 与开发说明

- 更新 `README.md`：本地运行步骤（安装、复制 `.env.example`、启动、测试）、项目文档入口。
- 不写入任何真实邮箱、项目 ID 或密钥。

**验收**：按 README 从零开始可以在新电脑上运行（Muxi 验证）。

## M0 整体验收标准（Definition of Done）

- [ ] M0-01 至 M0-10 全部合并
- [ ] 本地：登录 → 中英切换 → 退出，流程正常
- [ ] CI 全绿，并已设为 `main` 的必需检查
- [ ] 本地数据库测试可按 `supabase/tests/README.md` 复现并通过
- [ ] dev 数据库迁移完成；RLS、函数权限、Data API 探测在真实环境中通过
- [ ] [`security.md` §9](../architecture/security.md) 中适用于 M0 的检查项通过（登录拦截、白名单、RLS、密钥不在打包产物中、Secret Scanning 已开启）
- [ ] 仓库中没有密钥、真实个人数据
- [ ] Claude 完成全部 PR 的代码审查
- [ ] `docs/project/status.md` 更新为 M0 完成

## M0 明确不做

衣物录入、照片上传、背景移除、天气、推荐、反馈、星星、房间、AI、Vercel 部署、prod 项目、Service Worker、Playwright E2E（M1 引入）。
