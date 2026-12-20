# ADR-0011：统一使用 Node.js 26 LTS

- 状态：已接受（Muxi 与 G老师 2026-12-20 确认）
- 日期：2026-12-20

## 背景

Muxi 本地和 Cursor Cloud 目前是 Node.js 22（npm 10）。Node.js 22 的官方安全支持将于 2027-04-30 结束，早于个人版的预期开发周期。需要在正式开发前统一版本。

已核实（2026-12-20）：

| 版本 | 状态 | 安全支持截止 | 来源 |
|---|---|---|---|
| 22 | Maintenance LTS | 2027-04-30 | [endoflife.date](https://endoflife.date/node) |
| 24 | Maintenance LTS（2026-10 起） | 2028-04-30 | 同上 |
| **26** | **Active LTS**（2026-10 起，2027-10 转入维护） | **2029-04-30** | 同上；[Node.js 发布计划](https://nodejs.org/en/blog/announcements/evolving-the-nodejs-release-schedule) |

- [Vercel](https://vercel.com/docs/functions/runtimes/node-js/node-js-versions)：支持 22.x / 24.x / 26.x，新项目默认 26.x；`package.json` 的 `engines.node` 优先于项目设置。
- 依赖要求：Next.js ≥ 20.9，`@supabase/supabase-js` ≥ 22（npm registry 2026-12-20 查询），Node 26 均满足。

## 决定

所有环境统一使用 **Node.js 26.x**：

| 环境 | 如何固定版本 |
|---|---|
| 仓库 | `.nvmrc` 写 `26`；`package.json` 写 `"engines": { "node": "26.x" }` |
| Muxi 的 Mac | 通过版本管理工具或 Homebrew 的 `node@26` 安装，与现有 Node 22 **并存**，进入项目目录时使用 26。**不要求卸载 Node 22。** 具体方式由 Muxi、G老师和 Cursor 一起选择 |
| Cursor Cloud | 开工前把云端环境的 Node 版本设为 26，并在 PR 中贴出 `node -v` 的结果（具体设置方法由 Cursor 按当时文档确认） |
| CI（GitHub Actions） | `actions/setup-node` 使用 `node-version-file: .nvmrc` |
| Vercel（M2） | 由 `engines.node: "26.x"` 决定；项目设置中也选 26.x，保持一致 |

npm 随 Node 26 一起升级。`package-lock.json` 由 Node 26 自带的 npm 生成，之后所有环境都用 `npm ci` 安装。

## 后果

- 支持期最长（至 2029-04），且与 Vercel 默认一致。
- 新的大版本，少数依赖可能还没跟上；遇到兼容问题时，可以退回 24.x（只改 `.nvmrc` 和 `engines` 两行），需在 PR 中说明。
- 2027-10 起 Node 26 进入维护期，届时评估是否升级到下一个 LTS（单独的 PR）。

## 考虑过的备选方案

- 继续用 22：2027-04 结束支持，太早。
- 24：可用，但已进入维护期，支持期比 26 短一年。
