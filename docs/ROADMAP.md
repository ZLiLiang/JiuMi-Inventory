# JiuMi-Inventory 产品路线图（Roadmap）

> 面向鞋服/多规格商品的轻量级、离线优先（Offline-First）库存管理软件。本文档作为全阶段顶层索引，详细决策与实施追踪以 GitHub Issues、`GLOSSARY.md` 与 `docs/adr/` 为准。

## 阶段总览

| 阶段 | 核心目标 | 目标平台 | 状态 | 追踪入口 |
| --- | --- | --- | --- | --- |
| **Phase 1** | 单机库存数量闭环（录入、出入库/调拨/盘点/撤销、查询筛选、低库存与断码预警、Excel/CSV 导出、本地 `.jmbak` 备份恢复、离线打包） | Windows + Android | 规划已完成，待生成 Spec 与开发实施 | [Phase 1 规划地图 (#3)](https://github.com/ZLiLiang/JiuMi-Inventory/issues/3) |
| **Phase 2** | 扩展价格/成本/货值统计与商品图片管理 | Windows + Android | Backlog（待 Phase 1 稳定后 `/wayfinder` 细化） | [Phase 2 Backlog (#21)](https://github.com/ZLiLiang/JiuMi-Inventory/issues/21) |
| **Phase 3** | 无服务器局域网多端双向同步（本地 HTTP 服务 + 二维码配对 + 只增不改流水 UUID 去重合并） | Windows ↔ Android | Backlog（待 Phase 2 后 `/wayfinder` 细化） | [Phase 3 Backlog (#22)](https://github.com/ZLiLiang/JiuMi-Inventory/issues/22) |
| **后续增强** | iOS 适配与打包分发、手机扫码录货号、可选手动联网检查更新、多语言翻译与运行时语言切换 | Windows + Android + iOS | Backlog（按需拆分推进） | [后续增强 Backlog (#23)](https://github.com/ZLiLiang/JiuMi-Inventory/issues/23) |

---

## 各阶段核心范围与衔接约束

### Phase 1 — 单机库存数量闭环
- **领域与核心能力**：`Style`（货号）→ `SKU`（颜色 × 码数）两层建模、底层多仓（Phase 1 UI 固定双仓可改名）、`Inbound` / `Outbound` / `Transfer` / `Stocktake` / `Reversal` 严格只增不改事件流水、跨字段搜索与组合筛选、低库存（Low Stock）与断码（Size Break）预警、`.xlsx` / `.csv` 导出、`.jmbak` 本地备份与快照回滚。
- **工程基线**：Flutter + `drift`（SQLite WAL + `VACUUM INTO`）、简体中文界面（工程预留官方 `flutter_localizations` + ARB 骨架）、纯离线零网络请求。
- **关键沉淀**：`GLOSSARY.md`、`docs/adr/`（ADR 0001~0003）、Windows/Android 交互原型分支。

### Phase 2 — 价格/成本与商品图片
- 在不破坏 Phase 1 轻量单机体验的前提下，通过正式 `drift` Schema 迁移（遵循 ADR 0001 迁移契约，不提前建占位列）补充进价/售价/货值汇总与款式/颜色级商品图片管理，并同步扩展导出视图与 `.jmbak` 备份策略。

### Phase 3 — 无服务器局域网多端双向同步
- 坚持**无云端服务器、无第三方账号、禁止整库覆盖**原则。
- 直接复用 Phase 1 已落地的只增不改事件流水（UUID v7 主键、UTC 毫秒时间戳、DB 外独立 `device_id`、预置双仓固定 UUID），通过局域网本地 HTTP 服务 + 二维码配对实现增量双向合并，并视兼容性评估 mDNS 自动发现。

### 后续增强
- **iOS 适配与分发**：macOS 构建流水线、Apple 签名/TestFlight 分发、`NSLocalNetworkUsageDescription` 权限与三端互通。
- **手机扫码录货号**：条形码/二维码扫描快速查款与盘点。
- **可选手动联网检查更新**：在「设置 → 关于」增加手动检查 GitHub Releases 更新入口。
- **多语言切换**：基于 Phase 1 预留的 ARB 骨架补充英文/繁体等翻译与设置页切换入口。
