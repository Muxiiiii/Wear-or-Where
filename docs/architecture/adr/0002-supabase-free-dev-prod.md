# ADR-0002：Supabase Free，dev / prod 两个项目，本地开发直连 dev

- 状态：已接受（v0.2）
- 日期：2026-12-20

## 背景
需要手机和电脑同步，并且将来部署到云端。纯本地存储（IndexedDB / SQLite）无法跨设备，之后还要迁移。

## 决定
- 使用 Supabase Free 的两个免费项目：`dev`（开发测试，可清空）和 `prod`（真实数据，M2 起使用）。
- 本地开发直接连接 dev 项目，不要求 Docker。
- 表结构只通过 `supabase/migrations/` 中的 SQL 文件管理；先 dev 后 prod，均需 Muxi 批准。

## 后果
- 免费额度（[官方价格页](https://supabase.com/pricing)，2026-12-20 核实）：每项目 500 MB 数据库、1 GB 文件存储、5 GB 流量，最多 2 个活跃项目；**一周不活跃会暂停**（可在后台免费恢复）；**没有自动备份**。
- 因此需要应用内“导出全部数据”功能，并由 Muxi 定期导出。
- 迁移出口：标准 Postgres（`pg_dump`）+ S3 兼容存储；访问只经过 `src/lib/supabase/`。

## 考虑过的备选方案
- IndexedDB：不能跨设备，清缓存即丢失。
- 本地 SQLite：手机访问需要电脑开机；Vercel 无法运行 SQLite 文件。
- Supabase CLI 本地栈：需要 Docker，可作为将来的可选项。
