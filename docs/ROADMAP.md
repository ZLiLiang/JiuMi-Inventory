# JiuMi-Inventory 产品路线图（Roadmap）

> 面向服装电商及小微经营者的极简、离线优先（Offline-First）库存本。本文档作为全阶段顶层索引，详细决策与实施追踪以 GitHub Issues、`GLOSSARY.md` 与 `docs/adr/` 为准。

## 阶段总览

| 阶段 | 核心目标 | 目标平台 | 状态 | 追踪入口 |
| --- | --- | --- | --- | --- |
| **Phase 1** | 极简库存本闭环（双仓完全隔离、极简手打登记自动归组、行内 `+/-` 与直接改数自动保存、货号总量降序、跨字段搜索、局域网手机↔电脑无冲突互通、Excel 明细表导出、`.jmbak` 本地备份恢复、双端离线打包） | Android（主力）+ Windows 11 | 规格已根据真实用户问卷重构完成，待开发实施 | [Phase 1 规格书 (#25)](https://github.com/ZLiLiang/JiuMi-Inventory/issues/25) |
| **Phase 2** | 扩展价格/成本/货值统计与商品图片管理 | Android + Windows 11 | Backlog（待 Phase 1 稳定后细化） | [Phase 2 Backlog (#21)](https://github.com/ZLiLiang/JiuMi-Inventory/issues/21) |
| **后续增强** | iOS 适配与打包分发、手机扫码录货号、可选手动联网检查更新、多语言翻译与运行时语言切换 | Android + Windows 11 + iOS | Backlog（按需拆分推进） | [后续增强 Backlog (#23)](https://github.com/ZLiLiang/JiuMi-Inventory/issues/23) |

---

## 各阶段核心范围与衔接约束

### Phase 1 — 极简库存本 + 局域网双端互通
- **定位与核心能力**：直接替代手机便签，**Android 手机为主、Windows 11 配合**。支持 2 个完全隔离的 **仓库（Warehouse）**（如区分两个合伙模式，固定确定性 UUID、可自定义改名）、极简 5 字段手打登记（货号/颜色/码数/数量/货号级备注）并自动归并到同货号下、行内 `− [数字] +` 直接改数自动保存（下限 `0`，`0` 库存保留不删）、按货号总数量降序排列、跨字段搜索、**局域网无服务器双向同步（二维码 + 6 位配对码 + 记住上次设备一键重连）**、库存明细表 `.xlsx` 导出（当前仓单 Sheet / 全仓双 Sheet）、`.jmbak` 本地备份与快照回滚。
- **工程基线**：Flutter + `drift`（SQLite WAL + `VACUUM INTO`）+ 精简只增不改 `stock_movements` 差值表、简体中文界面（工程预留 `flutter_localizations` + ARB 骨架）、零公网请求（仅局域网直连同步）。
- **关键沉淀**：`GLOSSARY.md`、`docs/adr/`（ADR 0001~0003）、真实女装电商经营者 23 题流程问卷校准。

### Phase 2 — 价格/成本与商品图片
- 在不破坏 Phase 1 极简体验的前提下，通过正式 `drift` Schema 迁移（遵循 ADR 0001 迁移契约，不提前建占位列）补充进价/售价/货值汇总与款式/颜色级商品图片管理，并同步扩展导出视图与 `.jmbak` 备份策略。

### 后续增强
- **iOS 适配与分发**：macOS 构建流水线、Apple 签名/TestFlight 分发、`NSLocalNetworkUsageDescription` 权限与三端局域网互通。
- **手机扫码录货号**：条形码/二维码扫描快速查款与登记。
- **可选手动联网检查更新**：在「设置 → 关于」增加手动检查 GitHub Releases 更新入口。
- **多语言切换**：基于 Phase 1 预留的 ARB 骨架补充英文/繁体等翻译与设置页切换入口。
