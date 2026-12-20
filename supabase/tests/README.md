# 数据库测试

`rls_and_rewards_test.sql` 验证 RLS、函数权限、物品身份和星星奖励规则。整个脚本在一个事务里运行，**结束时回滚**，不会留下数据。测试只使用虚构用户（`*@example.test`）。

成功时输出 `ALL RLS/REWARD TESTS PASSED`；任何一项检查失败都会以 `ERROR: <检查名称>` 停止。

## 方式 A：本地普通 Postgres（最快，不需要 Docker，也不需要 Supabase 账号）

`local/supabase_mock.sql` 用最小的结构模拟迁移脚本依赖的 Supabase 部分：`anon` / `authenticated` / `service_role` 角色、`auth.users`、`auth.uid()`、`storage` 表，以及 Supabase 的**默认授权**（新建的表和函数会自动授权给客户端角色）。迁移脚本必须自己撤销这些授权，测试会检查撤销是否到位。

1. 安装 PostgreSQL 15 或更高版本（建议与 Supabase 项目相同的大版本；本仓库的测试已在 PostgreSQL 16 上通过）。在 Mac 上可以用 Homebrew：

   ```bash
   brew install postgresql@17
   brew services start postgresql@17
   ```

2. 在仓库根目录运行：

   ```bash
   ADMIN_DB_URL="postgres://$(whoami)@localhost:5432/postgres" bash supabase/tests/local/run.sh
   ```

   脚本会：新建临时数据库 `wear_or_where_test` → 加载模拟结构 → 按顺序执行 `supabase/migrations/*.sql` → 运行 `supabase/tests/*_test.sql` → 删除临时数据库。如果 `ADMIN_DB_URL` 指向 Supabase，脚本会拒绝运行。

## 方式 B：Supabase CLI 本地环境（最接近真实环境，需要 Docker）

```bash
npx supabase start            # 在本机启动完整的 Supabase（首次会下载镜像）
npx supabase db reset         # 应用 supabase/migrations/ 中的全部迁移
psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" \
  -v ON_ERROR_STOP=1 -f supabase/tests/rls_and_rewards_test.sql
npx supabase stop
```

端口和默认密码以 `npx supabase status` 的输出为准。此方式**不加载**模拟结构，使用的是真实的 Supabase 角色和授权。

## 方式 C：Supabase dev 项目（M0-07，需要 Muxi 批准）

迁移经批准应用到 **dev** 项目后，用 dev 项目的数据库连接串运行同一个测试文件（方式 B 的第三条命令，把连接串换成 dev 的）。**不要在 prod 项目上运行。** 连接串含密码，只放在本地环境变量中，不要写进文件或提交。

## 模拟环境与真实 Supabase 的已知差异

- 真实 `auth.users` 有更多列；测试只插入 `id` 和 `email`，其余列在 Supabase 中有默认值或允许为空。如果在真实环境中插入失败，按报错补充必要的列，不要修改安全相关语句。
- 真实 Supabase 的默认授权由平台设置；迁移中的 `alter default privileges … revoke …` 是否对之后的迁移生效，需要在 M0-07 中检查（见任务清单）。
- Storage 只模拟了表结构和 `storage.foldername()`；上传、签名链接等行为需要在 dev 项目中通过 API 测试。
