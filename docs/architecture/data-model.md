# 数据模型（初版）

> 状态：草案，待 Muxi 审核 · 2026-12-20
> SQL：[`supabase/migrations/20261220000000_init.sql`](../../supabase/migrations/20261220000000_init.sql)
> 测试：[`supabase/tests/rls_and_rewards_test.sql`](../../supabase/tests/rls_and_rewards_test.sql)（已在本地 Postgres 16 + 模拟的 Supabase `auth` / `storage` 结构上跑通；尚未在真实 Supabase 项目上执行）

## 1. 表一览

```mermaid
erDiagram
  USERS ||--|| PROFILES : has
  USERS ||--o{ GARMENTS : owns
  USERS ||--o{ OUTFITS : owns
  OUTFITS ||--o{ OUTFIT_ITEMS : contains
  GARMENTS ||--o{ OUTFIT_ITEMS : "used in"
  OUTFITS ||--o{ FEEDBACK : receives
  USERS ||--o{ REWARD_LEDGER : earns
  GARMENTS |o--o{ REWARD_LEDGER : "rewarded by"
  USERS ||--o{ ROOMS : unlocks
  USERS ||--o{ AI_USAGE : logs
  USERS ||--o{ AI_RESULTS : caches
```

| 表 | 用途 | 谁能写 |
|---|---|---|
| `profiles` | 每人一行：界面语言、温度单位、常用城市（粗略坐标）、冷热偏移量、偏好、AI 开关 | 本人（只能更新，注册时由触发器创建） |
| `garments` | 数字衣橱：衣服、鞋、包、首饰、围巾、帽子等 | 本人 |
| `outfits` / `outfit_items` | 穿搭记录、收藏、天气快照（不含坐标） | 本人 |
| `feedback` | 喜欢 / 不喜欢 / 太冷 / 太热 / 穿了 | 本人 |
| `reward_ledger` | 星星奖励流水，只增不改 | **只能由数据库触发器写入** |
| `reward_summary`（视图） | 实时计算：物品分、星星数、可解锁房间数 | 只读 |
| `rooms` | 2.5D 房间与布局 JSON | 本人可改名和布局；新增只能通过 `claim_room()` |
| `weather_cache` | 天气缓存，不含个人信息 | **只有服务端** |
| `ai_usage` | AI 调用记录：供应商、模型、token、估算费用、状态 | **只有服务端**；本人可读 |
| `ai_results` | AI 结果缓存（按输入哈希） | **只有服务端**；本人可读 |

预留但**暂不建表**：家庭物品（`items`）。将来按同样的 `user_id + RLS + 私有存储` 模式新增，不影响现有表。

## 2. 关键设计说明（用通俗语言）

### 2.1 为什么每张表都有 `user_id`？

现在只有 Muxi 一个人，但给每行数据标上“属于谁”几乎没有成本。数据库的行级安全（RLS）就是靠这个字段判断“当前登录的人能不能看这一行”。将来如果开放给其他人，不需要改表结构。

### 2.2 删除：软删除和永久删除

- **移出衣橱（软删除）**：设置 `archived_at`，物品不再出现在推荐里，但历史穿搭记录还在。
- **永久删除**：删除 `garments` 行，并由应用代码删除存储桶里的三张图片。相关的穿搭条目会一起删除。
- 已获得的星星**不扣回**；奖励流水里只保留一个不可逆的“指纹”（哈希），不保留图片。删除账号时所有数据（包括流水）一起删除。

### 2.3 星星奖励如何防止重复计奖

规则（已由 Muxi 确认）：每录入 10 件有效物品得 1 颗星；每累计 5 颗星可解锁 1 个自选房间；解锁不消耗星星；每个里程碑只能领一次。

实现：

1. 每保存一件物品，数据库触发器自动往 `reward_ledger` 写一条记录，带一个**去重键**：
   - 有照片：`img:` + 原图的 SHA-256 哈希（在浏览器里计算）。
   - 无照片（手动录入）：`manual:` + 规范化后的“类别 + 子类 + 名称 + 颜色”的哈希（忽略大小写、多余空格和颜色顺序）。
2. 表上有唯一约束 `(user_id, dedupe_key)`，重复的键直接被忽略。所以：重复上传同一张照片、删掉再重新上传、或者重复手动录入同一件物品，都不会再得分。
3. 星星数和可解锁房间数**不单独存储**，由 `reward_summary` 视图实时计算（`分 ÷ 10`、`星 ÷ 5`，向下取整），因此不会出现“数字被改错”的情况。
4. 前端没有 `reward_ledger` 的写权限；房间只能通过 `claim_room()` 函数领取，函数会检查是否还有未使用的里程碑，并由唯一约束 `(user_id, milestone)` 保证每个里程碑只用一次。注册时自动送一个初始房间（里程碑 0）。

已知取舍（**需要 Muxi 确认**）：两件真正一模一样、且都没有照片、名称和颜色也完全相同的物品，只会计 1 分。解决方法很简单：给第二件起个不同的名字（例如“白色 T 恤 2”）。个人版不做更复杂的防作弊。

### 2.4 位置只存粗略值

`profiles.home_lat / home_lon` 只保留两位小数（约 1 公里精度）；穿搭记录里的天气快照不含坐标；不保存位置历史。天气缓存按 0.1 度取整（约 10 公里），不含任何个人信息。

### 2.5 为什么 `outfit_items` 用“组合外键”

`(garment_id, user_id)` 一起指向 `garments(id, user_id)`，数据库层面保证一套穿搭里不可能引用别人的衣物，即使有人猜到了别人的衣物 ID。

## 3. 字段约定

- 主键：`uuid`（`gen_random_uuid()`）；只追加的日志表用自增 `bigint`。
- 时间：`timestamptz`，统一 UTC 存储，界面按本地时区显示。
- 温度：数据库一律存**摄氏度**，界面按 `profiles.temp_unit` 转换显示。
- 类别枚举：用 `check` 约束（`top`、`bottom`、`dress`、`outerwear`、`shoes`、`bag`、`jewelry`、`scarf`、`hat`、`accessory`、`other`）。具体分类体系以 G老师的产品文档为准，变更时新增迁移文件。
- 偏好、标签、布局等还在变化的结构用 `jsonb`，并在 `src/core/` 中用 Zod 定义其格式和 `version` 字段。

## 4. 修改流程

1. 新建迁移文件 `supabase/migrations/<时间戳>_<描述>.sql`，**不修改已合并的迁移文件**。
2. 新表必须：启用 RLS、`revoke all … from anon`、只授予需要的权限、写策略、在 `supabase/tests/` 加测试。
3. 在 PR 中说明改动原因；经 Muxi 批准后，先应用到 dev，验证通过后再应用到 prod。
