# 安全与隐私设计

> 状态：M0 交接版 · 2026-12-20
> 原则：**默认私有、少存、不外发。仓库公开 ≠ App 公开 ≠ 数据公开。**

## 1. 威胁模型（个人版）

| 我们要防的 | 主要手段 |
|---|---|
| 陌生人找到网址后登录或注册 | 关闭注册 + 服务端邮箱白名单 + 全站登录拦截 |
| 有人拿到公开的 Supabase 地址和公开 key 直接查数据库 | RLS：未登录（anon）没有任何表权限；登录后只能看到自己的行 |
| 有人猜到图片路径 | 私有存储桶 + 路径以 `user_id` 开头的存储策略 + 短时效签名链接 |
| 密钥或私人数据进入公开仓库 | `.gitignore`、GitHub Push Protection / Secret Scanning、审查清单 |
| 私人数据被第三方 AI 用于训练 | AI 默认关闭；免费层只用 `test_fixture`；向付费层发送真实数据需 Muxi 批准 |
| 退出登录后从手机缓存看到数据 | 不缓存私人数据；退出时清除缓存 |
| 意外产生费用 | 全部免费计划、不绑卡；AI 预算在服务端强制执行 |

个人版**不防**：Muxi 本人账号被攻破（因此建议登录邮箱开启两步验证）、高级持续性攻击、复杂作弊。

## 2. 登录：只有 Muxi 能进入

三层防护，任何一层失效，另外两层仍然有效：

1. **Supabase 关闭公开注册**（Auth 设置中关闭 “Allow new users to sign up”）。Muxi 的账号由 Muxi 在 Supabase 后台手动创建。代码中调用 `signInWithOtp` 时设置 `shouldCreateUser: false`。
2. **服务端邮箱白名单**：环境变量 `ALLOWED_EMAILS`（只在服务端读取，**不加 `NEXT_PUBLIC_` 前缀**，真实值只放在 `.env.local` 和 Vercel 环境变量中，不进仓库）。请求拦截层和服务端都检查当前用户邮箱是否在白名单中，不在则立即退出登录。
3. **全站登录拦截**：Next.js 请求拦截文件（Next.js 16 起叫 `proxy.ts`，旧版叫 `middleware.ts`）拦截所有页面和接口，未登录一律跳转 `/login`。只有 `/login`、登录回调和静态资源例外。

### 邮箱验证码（OTP）的限制 —— 已核实

来源：[Supabase Auth SMTP 文档](https://supabase.com/docs/guides/auth/auth-smtp)（2026-12-20 核实）

- Supabase 自带的邮件服务**只会发给该 Supabase 组织团队成员的邮箱**，其他地址会报 “Email address not authorized”。
- 发送上限**每小时 2 封**，所有套餐相同，且官方说明“不适用于生产环境”，没有送达保证。

**已确认（Muxi 2026-12-20）**：M0 及个人开发阶段使用 Supabase 默认邮件服务，只用于符合其限制的个人测试；不启用付费邮件服务。

对个人版的影响和做法：

- **组织成员邮箱**：登录 App 的邮箱必须是该 Supabase 组织的团队成员——最简单的做法是用注册 Supabase 时的同一个邮箱。如果用其他邮箱登录 App，需要先把它邀请进组织。M2 新建 prod 项目时同样适用（两个项目放在同一个组织下）。
- **保持登录**：access token 约 1 小时过期，由 refresh token 自动续期；`@supabase/ssr` 把会话保存在 HttpOnly Cookie 中，由请求拦截层负责刷新。正常使用中不需要反复收验证码，只有主动退出、长时间未使用或换设备时才需要。
- **发送限制**：每小时最多 2 封（整个项目共用）。登录页在发送后显示倒计时，达到上限时给出友好提示；测试登录流程时注意不要频繁发送。
- **验证码模板**：邮件模板需要包含 `{{ .Token }}` 才会显示 6 位验证码（否则是登录链接）。实现前请 Cursor 按当时的 Supabase 文档再核实一次。
- 如果将来收信不稳定或需要更多发送次数，可以接入自定义 SMTP 服务——这属于新增第三方服务，**需要 Muxi 批准**。

### Supabase 密钥命名

Supabase 正在用 **publishable key**（`sb_publishable_…`）和 **secret key**（`sb_secret_…`）替代旧的 `anon` / `service_role` key，两者作用对应。以初始化时控制台显示为准：

- publishable / anon key：可以放在浏览器（`NEXT_PUBLIC_`），**安全性完全依赖 RLS**。
- secret / service_role key：**绕过 RLS**，只能在 `src/server/` 中使用，绝不进入浏览器、日志或仓库。只用于写 `weather_cache`、`ai_usage`、`ai_results` 等服务端表。

## 3. 数据库访问控制（RLS）

详见迁移文件中的第 9 节。规则摘要：

| 表 | anon | authenticated（本人） | 服务端（secret key） |
|---|---|---|---|
| profiles | ✗ | 读、改自己的 | 全部 |
| garments / outfits / outfit_items | ✗ | 增删改查自己的 | 全部 |
| feedback | ✗ | 读、增、删自己的 | 全部 |
| reward_ledger | ✗ | 只读自己的（写入由触发器完成） | 全部 |
| rooms | ✗ | 读自己的；只能改名称和布局；新增只能用 `claim_room()` | 全部 |
| weather_cache | ✗ | ✗ | 全部 |
| ai_usage / ai_results | ✗ | 只读自己的 | 全部 |

要点：

- 每张表都 `enable row level security`，并 `revoke all … from anon`。
- 策略统一写成 `user_id = (select auth.uid())`（加 `select` 是 Supabase 推荐的性能写法）。
- `security definer` 函数（奖励触发器、`claim_room`、新用户初始化）都设置 `search_path = ''`，并在需要时检查 `auth.uid()`。
- **函数最小权限**：Supabase 默认把 `public` 下的新表和新函数授权给 `anon`、`authenticated`、`service_role`，而且 `public` 下的函数都能通过 Data API 当作 RPC 调用。迁移因此撤销**所有角色**对全部函数的执行权限，只给 `authenticated` 开放 `claim_room()`（领取房间）和 `reward_rules()`（只读常量）。`record_garment_fingerprints` 等内部函数只能由触发器调用。迁移还修改了默认授权，之后新建的函数和表不会自动对客户端开放，**每个新 RPC 或新表都必须显式授权**——这是审查重点。
- **物品身份不可变**：`garments.id`、`user_id`、`created_at` 创建后不能修改。客户端没有这几列的更新权限，另有触发器对任何角色（包括服务端）拒绝修改，保证奖励记录和指纹始终指向同一件物品。
- 测试：`supabase/tests/rls_and_rewards_test.sql` 用虚构用户验证“看不到别人的数据”“anon 什么都读不到”“只有两个函数可被客户端调用”“物品身份不可改”“不能直接写奖励”等。运行方法见 [`supabase/tests/README.md`](../../supabase/tests/README.md)。**只在本地或 dev 执行，不在 prod 执行。**
- **白名单只在 App 层检查**：数据库本身不知道 `ALLOWED_EMAILS`。由于关闭了注册，正常情况下项目里只有 Muxi 一个用户；即使存在其他用户，RLS 也保证他只能看到自己的（空）数据。M0-07 会在真实环境中直接调用 Data API 验证这一点。如果将来需要，可以再加数据库层面的白名单（需单独评估）。

## 4. 照片与 Storage

- **存储桶**：`wardrobe`，`public = false`，单文件上限 5 MB，只允许 `image/webp`、`image/jpeg`、`image/png`。
- **路径**：`<user_id>/<garment_id>/original.webp | cutout.webp | thumb.webp`。存储策略只允许路径第一段等于当前用户 ID 的读写删。
- **上传前处理（浏览器端）**：通过 canvas 重新编码为 WebP，自动去掉 EXIF（包括 GPS 和设备信息）；生成缩略图；在重新编码**之前**计算原文件的 SHA-256 用于去重。
- **访问**：只用签名链接，有效期约 **10 分钟**（`STORAGE_SIGNED_URL_TTL_SECONDS=600`，Muxi 2026-12-20 确认）。签名链接不写入数据库、日志或本地缓存。
- **自动重新获取（M1 实现）**，保证正常浏览不受影响：
  1. 列表或详情页加载时，服务端一次性为当前页面的所有图片批量生成签名链接（`createSignedUrls`），而不是每张图单独请求。
  2. 前端只把链接放在内存缓存中（例如 TanStack Query），缓存时间约 8 分钟，比有效期短，到期前自动换新。
  3. 图片加载失败（`onError`，例如链接刚好过期）时，自动重新获取该图片的链接并重试**一次**；仍失败才显示占位图。
  4. 页面从后台切回前台、或长时间停留后，自动刷新当前页面的链接。
  5. 只为当前屏幕需要的图片签发链接（缩略图优先），避免一次签发上千个。
- **永久删除**：删除物品时，应用先通过 Storage API 删除三张图片，再删除数据库行（**不要**直接用 SQL 删除 `storage.objects`，那样不会删除真实文件）。删除完成后提示用户。
- **导出**：设置页提供“导出全部数据”（JSON + 图片压缩包），由浏览器直接下载到本地。免费版 Supabase 没有自动备份，建议 Muxi 定期导出。
- **删除账号**：删除全部图片后删除 `auth.users` 中的用户，数据库通过 `on delete cascade` 删除所有相关行。

## 5. 位置

- 只在用户主动点击“使用当前位置”时请求浏览器定位权限；也可以手动搜索城市。
- 只保存城市名和两位小数坐标；天气请求由服务端发出，缓存键按 0.1 度取整。
- 不保存位置历史；不向 AI 服务发送位置。

## 6. PWA 与浏览器缓存

PWA 让 App 可以“添加到主屏幕”。风险是 Service Worker 可能把私人数据缓存在手机上，退出登录后仍能看到。规则：

1. M0 只加 Web App Manifest（图标、名称、主题色），**不加 Service Worker**（Muxi 2026-12-20 确认推迟到 M2）。M2 设计离线缓存时，先在 ADR-0010 中补充方案并经 Muxi 确认，再实现。
2. Service Worker 只缓存构建产物（JS、CSS、字体、图标）。**不缓存**：`/api/*`、页面 HTML、Supabase 请求、签名图片链接。
3. 所有返回私人数据的服务端响应加 `Cache-Control: private, no-store`。
4. 退出登录时：调用 Supabase `signOut`，清除 Cache Storage、IndexedDB 中的应用数据和 `localStorage` 中的应用键，然后跳转登录页。
5. 浏览器端背景移除的**模型文件**可以缓存（不含个人信息）。
6. M2 验收时在真机（iPhone Safari 和 Android Chrome）上测试：退出登录后，开启飞行模式重新打开 PWA，不能看到任何衣物或照片；浏览器开发者工具中 Cache Storage 不包含任何图片或 API 响应。
7. Service Worker 更新时，旧版本缓存要清理，避免旧代码长期留在手机上。

## 7. 密钥与公开仓库

- 真实密钥只放在：本地 `.env.local`（已被 `.gitignore` 忽略）、Vercel 环境变量、各服务控制台。
- `NEXT_PUBLIC_` 前缀的变量会被打包进浏览器代码，**只能放可以公开的值**（Supabase URL、publishable key、功能开关）。
- 用 Zod 在 `src/lib/env.ts` 中分开校验 server 与 public 变量；服务端变量缺失时启动失败，而不是静默运行。
- 日志中不得出现：密钥、token、Cookie、邮箱、照片内容、精确坐标、AI 请求原文。

### GitHub 公开仓库的免费安全功能（已核实）

来源：[GitHub security features](https://docs.github.com/en/code-security/getting-started/github-security-features)、[规则集文档](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/about-rulesets)（2026-12-20 核实）

公开仓库在免费账号下可以使用，**不需要升级任何付费套餐**：

- Secret Scanning（密钥扫描）与 Push Protection（推送时拦截密钥）
- Dependabot alerts（依赖漏洞提醒）
- Code scanning（代码扫描）
- 分支保护规则 / 规则集（例如：`main` 必须通过 PR 合并、必须通过 CI）

这些需要 **Muxi 在仓库 Settings 中手动开启**（AI 不修改仓库设置）。步骤见 [`../handoff/m0-cursor-tasks.md`](../handoff/m0-cursor-tasks.md) 中的 “Muxi 需要完成的操作”。

## 8. AI 与第三方数据

完整规则见 [`ai-service-layer.md` §4](ai-service-layer.md)（唯一完整版本）。摘要：

- AI 默认关闭；关闭时 App 功能完整。
- **免费层（包括 Gemini 免费层）只允许使用 `test_fixture`，即虚构的或经 Muxi 确认的非敏感测试数据。真实个人数据在任何设置下都不发送到免费层。向付费层发送真实个人数据，需要 Muxi 明确批准。**
- 原因：Gemini 免费层的数据可能被 Google 用于改进产品并经人工审阅，官方条款建议不要提交敏感或个人信息（[Gemini API Additional Terms](https://ai.google.dev/gemini-api/terms_preview)，2026-12-20 核实）。
- 数据的敏感度由服务端按数据来源判定，不接受客户端声明。
- 任何模式下都不发送：位置、邮箱、姓名、家庭地址、照片元数据。

## 9. 安全检查表（每个阶段验收时使用）

- [ ] 未登录访问任意页面 / 接口都被拦截
- [ ] 非白名单邮箱无法登录（dev 项目用虚构测试账号验证）
- [ ] RLS 测试脚本在 dev 上通过
- [ ] anon key 直接查询任何表都返回空或权限错误
- [ ] 只有 `claim_room`、`reward_rules` 可被 `authenticated` 调用（真实环境查询）
- [ ] 非白名单测试用户通过 Data API 看不到任何他人数据，也不能修改物品身份
- [ ] 图片只能通过签名链接访问，链接过期后失效
- [ ] 永久删除后，存储桶中对应文件确实不存在
- [ ] 上传后的图片不含 EXIF / GPS
- [ ] 浏览器打包产物中搜索不到 secret key、AI key
- [ ] 退出登录后 PWA 离线打开看不到私人数据（M2 起）
- [ ] GitHub Secret Scanning / Push Protection 已开启
