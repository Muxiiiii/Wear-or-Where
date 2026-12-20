# Architecture Decision Records（架构决策记录）

ADR 是“为什么这样做”的简短记录。代码会变，但几个月后回头看时，ADR 能告诉我们当时为什么做了这个选择、放弃了什么。

## 规则

- 一个决定一个文件：`NNNN-简短标题.md`，编号递增，不重复使用。
- 状态：`提议` → `已接受`（Muxi 确认）→ 将来可能 `已取代（见 ADR-XXXX）`。
- 已接受的 ADR 不改内容；改变主意时写一份新的 ADR 取代旧的。
- 详细设计放在架构文档里，ADR 只写：背景、决定、后果、备选方案。

## 模板

```markdown
# ADR-NNNN：标题
- 状态：提议 / 已接受 / 已取代
- 日期：YYYY-MM-DD
## 背景
## 决定
## 后果（好处与代价）
## 考虑过的备选方案
```

## 索引

| 编号 | 标题 | 状态 |
|---|---|---|
| [0001](0001-single-nextjs-app-stack.md) | 单一 Next.js 应用 + Supabase + Vercel 的个人版技术栈 | 已接受（v0.2） |
| [0002](0002-supabase-free-dev-prod.md) | Supabase Free：dev / prod 两个项目，本地开发直连 dev | 已接受（v0.2） |
| [0003](0003-owner-only-access.md) | 仅本人访问：邮箱验证码 + 关闭注册 + 白名单 + RLS | 已接受 |
| [0004](0004-private-photo-storage.md) | 照片私有存储、签名链接、去 EXIF、可永久删除 | 已接受 |
| [0005](0005-reward-ledger.md) | 星星奖励：按物品计奖一次 + 指纹识别重新录入 | 已接受（星星换算比例待确认） |
| [0006](0006-ai-service-layer.md) | AI Service Layer：默认关闭、多供应商、服务端预算 | 已接受 |
| [0007](0007-license-policy.md) | 依赖、模型与素材的许可证政策 | 已接受 |
| [0008](0008-2-5d-home-css-isometric.md) | 2.5D 家园：CSS 等距 + 与渲染无关的布局 JSON | 已接受（v0.2） |
| [0009](0009-public-repo-private-app.md) | 公开仓库、不加许可证、App 与数据保持私有 | 已接受 |
| [0010](0010-pwa-no-private-cache.md) | PWA：不缓存私人数据（Service Worker 推迟到 M2） | 已接受 |
| [0011](0011-nodejs-26-lts.md) | 统一使用 Node.js 26 LTS | 已接受 |
