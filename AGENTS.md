# AGENTS.md — Wear or Where? 协作规范

> 所有 AI 协作者（Claude、ChatGPT、Cursor 及其他代理）在每次开工前必须阅读本文件。
> 本文件是**唯一的共同规范来源**；`CLAUDE.md` 和 `.cursor/rules/` 只引用它，不重复内容。

**Wear or Where?** — *Dress your day. Build your world.*
一个结合天气、地理位置、个性化穿搭、数字衣橱和 2.5D 虚拟家园的个人 App。

## 1. 项目定位（每次做决定前先想这一条）

- **Personal App / MVP**：现阶段只有 Product Owner 本人使用，不公开提供 App、不商业化。
- **新增固定运营成本目标：0 美元。** 当前付费 AI API 预算：**0 美元**。
- 保留未来扩展和商业化的可能，但**不为尚不存在的用户做过度设计**。
- GitHub 仓库是 **Public**，但 **App、数据库、照片和个人数据都是私有的**。仓库公开与否不影响 App 的访问控制。
- 仓库**暂不添加开源许可证**（默认保留所有权利）。任何人不得自行添加 LICENSE 文件。

## 2. 角色与决策

| 角色 | 负责 |
|---|---|
| Muxi — Founder & Product Owner | 产品愿景、需求确认、**所有最终决策**、合并 PR |
| G老师（ChatGPT）— Product Strategy & Design | PRD、UI/UX、推荐算法规则、游戏化机制、AI Evals、产品验收 |
| C老师（Claude）— Technical Architect | 技术架构、数据库与安全设计、技术交接、代码审查 |
| Cursor — Software Engineer | 项目初始化、代码实现、测试、Debug、技术维护 |

- 产品需求、UI/UX、推荐规则、游戏化机制和验收标准由 Muxi 与 G老师制定，存放在 `docs/product/`、`docs/design/`、`docs/algorithms/`。
- 技术决策记录在 `docs/architecture/adr/`。重要技术变更**先提建议并说明原因，Muxi 确认后再实施**。
- **不擅自扩展产品范围。** 文档没写的功能，不要做；有想法就在 PR 或 Issue 里提出。

## 3. 必须先获得 Muxi 明确批准的事项

以下任何一项，都必须先在 PR / Issue 中说明，并得到 Muxi 的书面确认：

1. 任何付费服务、充值、绑定支付方式、套餐升级、自定义域名。
2. 创建新的云端资源（Supabase 项目、Vercel 项目、存储桶、第三方账号等）。
3. 对远程数据库（dev 或 prod）执行迁移或任何写操作。
4. 启用任何 AI 供应商、填写 API Key、提高 AI 预算或调用上限。
5. 向**付费** AI 服务发送真实个人数据（照片、衣物信息、位置等）。向**免费层**（包括 Gemini 免费层）发送真实个人数据是**禁止**的，即使获得批准也不行（见第 6 节第 5 条）。
6. 修改仓库公开状态、添加许可证、修改分支保护规则。
7. 引入许可证不在白名单内的依赖、模型或素材（见第 7 节）。
8. 产品范围的任何扩展。

接入任何第三方服务前，必须**重新核实**免费额度、价格、模型名称、数据使用条款和许可证，并在 PR 中附上来源链接和核实日期。

## 4. Git 与 PR 流程

- **不直接修改 `main`。** 每项工作建独立分支：`feat/…`、`fix/…`、`docs/…`、`chore/…`。
- **AI 不得合并 PR。** 只有 Muxi 合并。
- 不覆盖、不回退其他协作者的工作；有冲突先在 PR 里说明。
- 一个 PR 只做一件事，PR 描述写清：做了什么、为什么、如何验证、新增依赖及其许可证。
- 每个 PR 的完成标准（Definition of Done）：
  - [ ] `npm run lint`、`npm run typecheck`、`npm test`、`npm run build`、许可证检查全部通过
  - [ ] 中文、英文界面都能正常显示（没有写死的界面文字）
  - [ ] 涉及数据库的改动附带新的迁移文件和 RLS 测试
  - [ ] 没有提交密钥、真实照片、真实个人数据
  - [ ] Claude 完成代码审查，Muxi 合并

## 5. 隐私与密钥 —— 公开仓库的红线

**绝对不得提交到 GitHub 的内容：**

- API Key、数据库密码、Supabase secret / service_role key、任何 token
- `.env`、`.env.local` 等真实环境变量文件（只提交 `.env.example`）
- 真实的衣物照片、家庭物品照片、截图中出现的个人信息
- 数据库导出、备份文件、用户数据 JSON
- 真实邮箱、住址、精确坐标、日程等个人信息（包括写在文档、注释、测试和提交信息里）

**示例数据、测试数据、截图一律使用虚构或非敏感数据**（例如 `alice@example.test`、虚构城市坐标、自绘或 CC0 图片）。

如果发现误提交了密钥：**立即停止，告诉 Muxi，先在供应商后台作废该密钥**，再处理 Git 历史。删除文件不等于密钥安全。

## 6. 技术规则

技术栈与架构见 [`docs/architecture/overview.md`](docs/architecture/overview.md)。核心规则：

1. **数据库**：所有表结构只通过 `supabase/migrations/` 中的 SQL 迁移文件修改。每张用户数据表必须有 `user_id` 和 RLS 策略，并在 `supabase/tests/` 中有“别人读不到”的测试。新表默认 `revoke all … from anon`。
2. **密钥只在服务端**：带密钥的调用只能写在 `src/server/` 下（文件顶部 `import 'server-only'`）。`NEXT_PUBLIC_` 前缀的变量只允许放可以公开的值。
3. **业务规则放 `src/core/`**：推荐、奖励、天气判断等规则写成不依赖 React / Next.js / Supabase 的纯 TypeScript 函数，并配单元测试。
4. **外部 API 统一封装**：天气等外部调用只能经过 `src/server/external/`；AI 调用只能经过 `src/server/ai/`（见 [`docs/architecture/ai-service-layer.md`](docs/architecture/ai-service-layer.md)）。封装里统一做缓存、限流、计量和失败降级。
5. **AI 是可选模块**：基础穿搭推荐、天气判断、星星奖励、物品管理**不得依赖 AI**。AI 默认关闭，任何失败都自动降级为规则逻辑。**免费层（包括 Gemini 免费层）只允许使用 `test_fixture`，即虚构的或经 Muxi 确认的非敏感测试数据。真实个人数据在任何设置下都不发送到免费层。向付费层发送真实个人数据，需要 Muxi 明确批准。** 完整规则见 [`ai-service-layer.md` §4](docs/architecture/ai-service-layer.md)。
6. **界面文字不写死**：所有文案同时加到 `messages/zh.json` 和 `messages/en.json`。温度单位与界面语言独立设置，默认摄氏度。
7. **照片**：上传前在浏览器端去除 EXIF 并重新编码；只存私有存储桶；只用短时效签名链接访问；必须支持永久删除。
8. **PWA**：Service Worker 不得缓存 API 响应、签名图片链接或任何私人数据；退出登录时清除本地缓存。
9. **日志**：不记录 API Key、token、照片内容、精确坐标或邮箱。
10. **不过度设计**：不引入 ORM、消息队列、微服务、monorepo、状态管理库等，除非有 ADR 说明理由并经 Muxi 确认。

## 7. 依赖、模型与素材许可证

目标是保留未来**闭源商业化**的可能。代码、模型权重、美术素材**分别**核实许可证。

- ✅ 默认允许：MIT、Apache-2.0、BSD-2-Clause、BSD-3-Clause、ISC、0BSD、CC0-1.0、Unlicense、SIL OFL 1.1（字体）、CC-BY-4.0（仅限数据，如 caniuse-lite，需署名时按要求署名）
- ⚠️ 需在 PR 中说明并经确认：MPL-2.0、LGPL、CC-BY（素材）、任何“自定义许可证”、任何 AI 生成素材
- ❌ 禁止：GPL、AGPL、SSPL、BUSL、CC-BY-NC、“仅限非商业 / 仅限研究”的模型或素材（例如 `@imgly/background-removal`（AGPL）、BRIA RMBG（非商业））

新增依赖时，在 PR 描述里写明名称、版本、许可证和用途。CI 中的许可证检查失败时，不得绕过。

## 8. 沟通与文档

- 文档用中文撰写，代码、标识符、提交信息用英文。
- 重要决定写进文档：技术决定 → ADR；进度与风险 → `docs/project/`。
- 不确定时提问，不要猜测并实施。
- 向 Muxi 解释技术决定时，用清晰易懂的语言，说明“是什么、为什么、有什么取舍”。

## 9. 文档地图

见 [`docs/README.md`](docs/README.md)。

<!-- BEGIN:nextjs-agent-rules -->

## Next.js 版本说明

This version has breaking changes — APIs, conventions, and file structure may all differ from your training data. Read the relevant guide in `node_modules/next/dist/docs/` (resolved from this file's directory; in monorepos the `next` package may not be visible from the repo root) before writing any code. Heed deprecation notices.

This block is written and re-added by `next dev`. 项目协作规范仍以本文件第 1–8 节为准。

<!-- END:nextjs-agent-rules -->
