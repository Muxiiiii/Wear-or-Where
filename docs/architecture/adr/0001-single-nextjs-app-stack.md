# ADR-0001：单一 Next.js 应用 + Supabase + Vercel 的个人版技术栈

- 状态：已接受（v0.2 Personal App Edition，Muxi 2026-12-20 确认）
- 日期：2026-12-20

## 背景
现阶段只有一位用户，目标是新增固定成本 0 美元、维护简单，同时保留未来扩展和移动端的可能。

## 决定
- 一个 Next.js（App Router + TypeScript）应用，同时承担网页和后端（Route Handlers / Server Actions）。
- Supabase Free 提供 Postgres、登录和文件存储。
- Vercel Hobby 托管（M2 起），使用免费 `*.vercel.app` 域名。
- 天气使用 Open-Meteo 免费 API。
- 业务规则写在 `src/core/`（纯 TypeScript），将来移动端可复用。

## 后果
- 好处：只有一个代码库；本地和云端同一份代码；全部免费。
- 代价：Vercel Hobby 和 Open-Meteo 免费版都限个人非商业用途，商业化时需要升级为付费套餐（届时重新核实价格）。

## 考虑过的备选方案
- monorepo（Web + Expo）：现在没有移动端，推迟。
- 自建后端（Express / FastAPI）：多一个需要部署和维护的服务，没有必要。
- Firebase：NoSQL 不适合衣物、穿搭、反馈之间的关系数据；迁移出口不如标准 Postgres。
