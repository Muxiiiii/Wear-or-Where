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
  GARMENTS ||--o| REWARD_LEDGER : "rewarded once"
  GARMENTS ||--o{ GARMENT_FINGERPRINTS : "identified by"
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
| `reward_ledger` | 奖励记录：每件物品最多一条（1 分或 0 分），只增不改 | **只能由数据库触发器写入** |
| `garment_fingerprints` | 物品的不可逆哈希指纹，删除后保留，用于识别“重新录入” | **只能由数据库触发器写入**；本人可读 |
| `reward_summary`（视图） | 实时计算：积分、星星、房间解锁资格，以及距离下一颗星 / 下一次解锁的进度 | 只读 |
| `rooms` | 2.5D 房间与布局 JSON | 本人可改名和布局；新增只能通过 `claim_room()` |
| `weather_cache` | 天气缓存，不含个人信息 | **只有服务端** |
| `ai_usage` | AI 调用记录：供应商、模型、token、估算费用、状态 | **只有服务端**；本人可读 |
| `ai_results` | AI 结果缓存（按输入哈希） | **只有服务端**；本人可读 |

预留但**暂不建表**：家庭物品（`items`）。将来按同样的 `user_id + RLS + 私有存储` 模式新增，不影响现有表。

## 2. 关键设计说明（用通俗语言）

### 2.1 为什么每张表都有 `user_id`？

现在只有 Muxi 一个人，但给每行数据标上“属于谁”几乎没有成本。数据库的行级安全（RLS）就是靠这个字段判断“当前登录的人能不能看这一行”。将来如果开放给其他人，不需要改表结构。

### 2.2 物品身份与删除

- 每件真实物品都是 `garments` 中的一行，有固定的 `id`。两件完全相同的衣服就是两行、两个 ID。
- `id`、`user_id`、`created_at`、`confirmed_distinct_item` 创建后**不能修改**（客户端没有这几列的更新权限；触发器对任何角色都拒绝修改），所以编辑物品永远不会改变它的身份，也不会断开它和奖励记录、指纹之间的关联。
- `id` 由浏览器在提交前生成，作为“幂等键”：重复点击保存或网络重试都用同一个 ID，数据库不会出现两条。
- **移出衣橱（默认的删除方式）**：设置 `archived_at`，物品不再出现在推荐里，可以一键恢复，历史穿搭记录还在。
- **永久删除**：删除 `garments` 行，并由应用代码删除存储桶里的三张图片，相关穿搭条目一起删除。奖励记录和指纹只保留不可逆的哈希，不保留图片；删除账号时全部删除。
- 已获得的星星在任何情况下都**不扣回**。

### 2.3 星星奖励如何保证只发一次

完整规则和理由见 [ADR-0005](adr/0005-reward-ledger.md)。简要说：

1. 新增物品时，数据库触发器为它写**唯一一条**奖励记录（唯一约束 `(user_id, garment_id)`）。编辑、移出衣橱、恢复都不是“新增”，所以不会再计奖。
2. 同时保存它的“指纹”（照片哈希、名称+类别+颜色哈希）。和**衣橱里现有**物品一致时正常计分（App 只提示确认，允许相同的两件衣服）。和**已移出或已删除**的物品一致时，由用户选择：恢复原物品（仅限已移出）或重新录入原物品记 0 分；确认“这是另一件新物品”时以 `confirmed_distinct_item = true` 新建，记 1 分。这个标记只能在创建时写入，之后不可修改。
3. 换算：1 件 = 1 分，10 分 = 1 颗星，5 颗星 = 1 次房间解锁资格。积分、星星、资格和进度由 `reward_summary` 视图实时计算；比例在 `reward_rules()` 函数中。
4. 前端没有奖励表和指纹表的写权限；房间只能通过 `claim_room()` 领取，每个里程碑只能领一次（唯一约束 `(user_id, milestone)`），领取不消耗星星。注册时自动送一个初始房间（里程碑 0）。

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
