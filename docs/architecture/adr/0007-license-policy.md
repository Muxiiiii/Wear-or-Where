# ADR-0007：依赖、模型与素材的许可证政策

- 状态：已接受
- 日期：2026-12-20

## 背景
现阶段不商业化，但希望保留未来闭源商业化的可能。代码依赖、AI 模型权重和美术素材的许可证相互独立，需要分别核实。

## 决定
- 白名单：MIT、Apache-2.0、BSD-2/3-Clause、ISC、0BSD、CC0-1.0、Unlicense、SIL OFL 1.1（字体）、CC-BY-4.0（仅数据）。
- 需确认：MPL-2.0、LGPL、CC-BY 素材、自定义许可证、AI 生成素材。
- 禁止：GPL、AGPL、SSPL、BUSL、非商业 / 仅研究许可（例：`@imgly/background-removal`、BRIA RMBG）。
- CI 中运行许可证检查（例如 `license-checker-rseidelsohn`，BSD-3-Clause），出现禁止类许可证时构建失败。
- 新增依赖、模型、素材时，在 PR 中写明许可证和来源。

## 后果
- 少数效果更好的模型或素材不能使用。
- 服务条款（Vercel Hobby、Open-Meteo 免费版）属于“使用条款”而非代码许可证，商业化时需要升级套餐，记录在风险表中。

## 考虑过的备选方案
- 不做检查、商业化时再清理：替换核心依赖代价很高。
