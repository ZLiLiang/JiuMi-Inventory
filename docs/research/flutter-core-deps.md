# Flutter 核心依赖与打包选型调研（Windows + Android）

- **关联工单**：[#4 调研 Flutter 在 Windows 与 Android 上的核心依赖选型（SQLite、Excel 导出、桌面表格与打包）](https://github.com/ZLiLiang/JiuMi-Inventory/issues/4)
- **所属规划地图**：[#3 Phase 1：JiuMi-Inventory 单机库存闭环（Windows + Android）规划地图](https://github.com/ZLiLiang/JiuMi-Inventory/issues/3)
- **调研范围**：本地 SQLite 存储、Excel/CSV 导出与文件分发、Windows 桌面高性能表格组件、Windows/Android 离线打包路径。

---

## 一、推荐技术栈速览

| 领域 | 推荐选型 | 开源协议 | 核心原因与关键注意事项 |
| :--- | :--- | :--- | :--- |
| **本地 SQLite** | `drift` + `drift_flutter` + `sqlite3` (`^3.x`) + `path_provider` | MIT / BSD-3-Clause | **`sqlite3_flutter_libs` 已弃用**；`sqlite3` 3.x 通过 Dart Build Hooks 自动打包双端原生库。支持 `stepByStep` 迁移与 `VACUUM INTO` 热备份。 |
| **Excel / CSV 导出** | `excel`（或维护分支 `excel_plus`）+ `csv` | MIT | 规避 `syncfusion_flutter_xlsio` 的商业/社区许可合规限制。CSV 必须写入 **UTF-8 BOM** 防 Windows Excel 乱码；大表导出放入 `Isolate.run`。 |
| **文件保存与分享** | `file_picker` + `share_plus` + `open_filex` | MIT / BSD-3-Clause | Windows 侧「另存为 + 一键打开」；Android 侧「系统分享（微信/WPS）+ SAF 保存」。 |
| **Windows 桌面表格** | `trina_grid`（明细表） / `two_dimensional_scrollables`（尺码矩阵） | MIT / BSD-3-Clause | 原 `pluto_grid` 已停更，社区迁至 `trina_grid`；鞋服二维尺码矩阵则优先用 Flutter 官方 `TableView.builder`。 |
| **双端离线打包** | Windows：**Inno Setup**（兼顾 Portable ZIP）；Android：**`apk --split-per-abi`** | — | Windows 必须随包处理 **VC++ Redistributable DLL**；离线场景避免 MSIX 自签名门槛；Android 固定签名 Keystore 保升级不丢库。 |

---

## 二、本地 SQLite 方案：`drift` + `sqlite3`

### 1. 关键生态变化：`sqlite3_flutter_libs` 已弃用

根据 `sqlite3` 与 `drift` 官方文档，**`sqlite3_flutter_libs` 现已正式弃用（deprecated / unmaintained）**。现代 Flutter 项目应直接使用 **`drift` + `drift_flutter` + `sqlite3: ^3.x`**（搭配 `drift_dev` 与 `build_runner`）：

- `package:sqlite3`（3.x）基于 Dart/Flutter 原生 **Build Hooks（Native Assets）**，编译时自动拉取或构建并打包最新 SQLite 原生库（Windows `sqlite3.dll`、Android 各 ABI `libsqlite3.so`），默认启用 FTS5、RTree、math 等扩展，无需再依赖 `sqlite3_flutter_libs` 或手动复制 DLL。
- `drift_flutter` 提供 `driftDatabase()` 与 `NativeDatabase.createInBackground`，默认在后台 Isolate 执行数据库 I/O，避免 Windows 桌面批量写入或 Android 端查询阻塞 UI 线程。
- 若未来需要数据库静态加密，可通过 `pubspec.yaml` 的 `hooks.user_defines.sqlite3.source: sqlite3mc` 平滑切换至 SQLite3MultipleCiphers。

> 参考来源：
> - [Drift Official Docs — Setup & Native](https://drift.simonbinder.eu/setup/)
> - [pub.dev — `sqlite3`](https://pub.dev/packages/sqlite3) / [`sqlite3_flutter_libs`](https://pub.dev/packages/sqlite3_flutter_libs) / [`drift_flutter`](https://pub.dev/packages/drift_flutter)

### 2. Schema 迁移机制（适配 Phase 1 → Phase 2 / 3 演进）

Drift 的迁移机制高度契合本项目「Phase 1 预留 Phase 2 扩展字段与 Phase 3 事件流水」的演进需求：

- 在 `build.yaml` 配置 `schema_dir: drift_schemas/` 后，每次变更表结构前/后运行 `dart run drift_dev make-migrations`。
- 工具会自动导出各版本 Schema 快照并生成强类型的 `stepByStep(from1To2: (m, schema) async { ... })` 迁移骨架，彻底避免手写 `if (from < X)` 漏步或列名拼写错误。
- 支持使用 `drift_dev` 生成的验证工具在单元测试中回放任意历史版本到最新版本的升级路径。

> 参考来源：[Drift Official Docs — Step-by-step Migrations](https://drift.simonbinder.eu/migrations/step_by_step/)

### 3. 原生库打包体积与离线稳定性

- **打包体积**：SQLite 原生库体积轻量（Windows x64 约 1.5–2 MB，Android 单 ABI 如 `arm64-v8a` 约 0.8–1.5 MB），搭配 Android `--split-per-abi` 不会造成明显包体膨胀。
- **离线稳定性必做配置**（写入 `MigrationStrategy.beforeOpen`）：
  1. **开启外键约束**：SQLite 默认关闭外键，必须在每次建连的 `beforeOpen` 中执行 `PRAGMA foreign_keys = ON;`（升级迁移期间按官方建议先关闭、迁移完再开启）。
  2. **启用 WAL 模式**：执行 `PRAGMA journal_mode = WAL;`（Write-Ahead Logging），显著提升读写并发性能与突发断电/杀进程时的数据安全性。
- **热备份与恢复避坑**：
  - WAL 模式下数据分散在主 `.sqlite` 文件及 `-wal` / `-shm` 旁路文件中，**切忌直接用 `File.copy()` 拷贝运行中的数据库文件**（易导致备份损坏或丢近期流水）。
  - 备份必须使用官方推荐的 `await customStatement('VACUUM INTO ?', [targetFile.path]);`（注意：`VACUUM INTO` 若目标文件已存在会报错，需先删除旧目标文件），可在线生成单一、完整且压缩过的 SQLite 快照。
  - 恢复时必须先关闭当前 Drift 数据库连接（`await db.close()`），清除目标路径旧的 `-wal`/`-shm` 文件后再替换或反向 `VACUUM INTO`，随后重建连接。

> 参考来源：[Drift Official Docs — Exporting / Backing up Databases](https://drift.simonbinder.eu/platforms/vm/#backing-up-databases)

---

## 三、Excel（`.xlsx`）与 CSV 导出及文件分发插件

### 1. 导出库横向对比

| 维度 | `excel`（及 MIT 维护分支 `excel_plus` / `excel_community`） | `syncfusion_flutter_xlsio` | `csv`（`^7.x` / `^8.x`） |
| :--- | :--- | :--- | :--- |
| **开源协议** | **MIT**（无商业/公开仓库限制） | **商业许可 / Community License**（**非 OSI 开源**） | **MIT** |
| **中文字符支持** | 支持 UTF-8（v3+/v4+ 使用强类型 `TextCellValue`） | 完整 UTF-8 支持 | 完整 UTF-8；**需手动前置 UTF-8 BOM** 避免 Windows Excel 双击乱码 |
| **合并单元格 / 尺码矩阵** | 支持 `sheet.merge(start, end, customValue: ...)`、行列样式与 `setColumnWidth` | 完整支持合并单元格、公式、图表、自动列宽 | 纯二维扁平表，不支持合并单元格与样式 |
| **性能表现** | 纯 Dart 内存构建；数百～数千行 SKU 可在百毫秒～数秒内完成；数万行时内存与耗时明显上升（分支 `excel_plus` 针对读写性能有优化） | 性能与功能最成熟，且自带 `saveAsCSV` | 极快，新版支持 `StreamTransformer` 流式编码，内存占用极低 |
| **Phase 1 建议** | **推荐用于 `.xlsx` 矩阵/台账导出**（放入 `Isolate.run` 执行） | **不推荐作为默认依赖**（许可合规负担） | **推荐用于轻量流水/SKU 明细导出** |

#### 关键避坑与许可说明

1. **`syncfusion_flutter_xlsio` 许可红线**：Syncfusion Community License 要求团队/公司同时满足年营收 < 100 万美元、开发者 ≤ 5 人、总员工 ≤ 10 人、历史外部融资 ≤ 300 万美元；且**若用于开源项目，官方条款明确要求使用前必须先联系 Syncfusion 注册登记**。若本仓库保持公开或未来演进为商业软件，直接引入会带来合规风险，Phase 1 应优先坚持纯 MIT 方案。
2. **`excel` 中文列宽坑点**：中文字符视觉宽度约为英文两倍，默认列宽或简单按字符数计算的自动列宽容易在 Excel 中截断或显示 `###`，导出时应针对中文列（如货号、颜色、仓库名、备注）显式调用 `sheet.setColumnWidth(colIndex, width)` 留足余量。
3. **CSV 中文乱码坑点**：Windows 版 Microsoft Excel 默认按系统 ANSI（GBK）解析无 BOM 的 `.csv` 文件，导致 UTF-8 中文乱码。导出 CSV 时必须在字节流开头显式写入 **UTF-8 BOM**（`[0xEF, 0xBB, 0xBF]` 或字符串前缀 `'\uFEFF'`），并使用 `\r\n` 行尾符。

> 参考来源：
> - [pub.dev — `excel`](https://pub.dev/packages/excel) / [`excel_plus`](https://pub.dev/packages/excel_plus) / [`csv`](https://pub.dev/packages/csv)
> - [GitHub — `justkawal/excel`](https://github.com/justkawal/excel)
> - [Syncfusion Community License Terms](https://www.syncfusion.com/products/communitylicense)

### 2. 双端文件保存、分享与打开插件

| 插件 | 协议 | 双端支持 | 核心用途与平台差异 |
| :--- | :--- | :--- | :--- |
| **`file_picker`** | MIT | Windows / Android / iOS / macOS / Linux / Web | 调用原生文件选择器与 `saveFile(fileName: ..., bytes: ...)`。Windows 弹出标准「另存为」框并写入 `bytes`；Android 受 Scoped Storage / SAF 限制，需传 `bytes` 交由系统写入（超大文件需注意内存峰值）。 |
| **`share_plus`** | BSD-3-Clause | Windows / Android / iOS / macOS / Linux / Web | 调用系统原生分享面板（`SharePlus.instance.share(ShareParams(files: [XFile(path)]))`）。**Android 端核心出口**：店主导出盘点表后可直接一键发往微信/钉钉/WPS。 |
| **`open_filex`** | MIT | Windows / Android / iOS / macOS / Linux | 原 `open_file` 的社区维护分支（移除了易触发应用商店审核拒绝的敏感权限）。导出文件后可直接调用系统关联应用（Excel / WPS）预览。 |

> 参考来源：
> - [pub.dev — `file_picker`](https://pub.dev/packages/file_picker) / [`share_plus`](https://pub.dev/packages/share_plus) / [`open_filex`](https://pub.dev/packages/open_filex)

---

## 四、Windows 桌面端表格组件选型（数百至数千条 SKU 明细）

| 候选组件 | 协议与维护状态 | 虚拟化与大数据性能 | 键盘快捷键与桌面交互 | 适用场景评价 |
| :--- | :--- | :--- | :--- | :--- |
| **原生 `DataTable` / `PaginatedDataTable`** | BSD-3-Clause（Flutter SDK 内置） | `DataTable` **无行虚拟化**，上千行一次性建树极易卡顿；`PaginatedDataTable` 依赖分页 | 几乎无内置表格级快捷键 | 仅适合 < 50 行的简单汇总，不适合桌面 SKU 主表。 |
| **`data_table_2`** | MIT（活跃维护） | 提供固定表头与定高优化，但 `DataTable2` 仍非完整双向懒加载；数千行需改用 `PaginatedDataTable2` 分页 | 弱，偏向 Material 展示表 | 适合需要快速做出固定表头分页表的场景，但桌面密集操作体验一般。 |
| **`pluto_grid` → `trina_grid`** | **MIT**（原 `pluto_grid` 已停更；**`trina_grid` 为活跃官方级接棒分支**） | 支持行列虚拟化、冻结列、分页/懒加载，可流畅承载数千条 SKU 明细 | **强**：内置类 Excel 方向键移动、Tab/Enter 编辑、复制粘贴、多选、列筛选与排序 | **桌面端 SKU 扁平明细表 / 流水查询表的首选**；缺点是组件较重，深度定制视觉有一定上手成本。 |
| **`two_dimensional_scrollables` (`TableView.builder`)** | **BSD-3-Clause**（Flutter 官方团队 `flutter.dev` 维护） | **原生双向虚拟化懒加载**，支持 `pinnedRowCount` / `pinnedColumnCount` 冻结行列与单元格合并，数千～数万行 60 FPS 无压力 | 无内置表格快捷键，需结合 Flutter 原生 `Shortcuts` / `Actions` / `Focus` 自行封装 | **鞋服「货号 × 颜色 × 码数」二维矩阵视图的首选**，长期维护确定性最高，零第三方 UI 锁定。 |

### 组合选型建议

- **按视图形态分工（推荐）**：
  - **鞋服尺码矩阵（如盘点/批量出入库录入矩阵）**：使用 Flutter 官方 **`two_dimensional_scrollables` (`TableView.builder`)**，天然支持左侧固定「货号+颜色」列、顶部固定动态尺码列、单元格点击/键盘快速增减数量。
  - **扁平 SKU 库存总表与事件流水表**：若希望开箱即用列排序、列筛选、列宽拖拽、键盘导航与 Ctrl+C 复制，选用 **`trina_grid`**；若 UI 设计追求极简统一且希望减少第三方重型依赖，也可统一基于 `two_dimensional_scrollables` 封装一套轻量项目级桌面表格组件。

> 参考来源：
> - [pub.dev — `two_dimensional_scrollables`](https://pub.dev/packages/two_dimensional_scrollables)
> - [pub.dev — `trina_grid`](https://pub.dev/packages/trina_grid) / [`pluto_grid`](https://pub.dev/packages/pluto_grid) / [`data_table_2`](https://pub.dev/packages/data_table_2)

---

## 五、双端离线打包路径（Windows + Android）

### 1. Windows 端离线分发

执行 `flutter build windows --release` 后，产物位于 `build\windows\x64\runner\Release\`。

| 打包形态 | 构建方式 | 优点 | 核心坑点与应对 |
| :--- | :--- | :--- | :--- |
| **Inno Setup 安装包（推荐主力）** | 编写 `.iss` 脚本或使用 `inno_bundle` 插件生成 `JiuMi-Inventory-Setup-x.y.z.exe` | 符合国内 Windows 用户双击安装习惯；支持快捷方式、卸载注册、静默附带 VC++ 运行库；覆盖升级时安全保留用户目录中的 SQLite 数据库 | 严禁将 SQLite 数据库写入 `Program Files` 安装目录（无写入权限且卸载易误删），应存放于 `path_provider` 的 `getApplicationSupportDirectory()`（`%APPDATA%`）。 |
| **绿色免安装目录（Portable ZIP，推荐辅助）** | 压缩 `Release\` 目录为 `.zip` | U 盘拷走即用，免管理员权限 | **VC++ 运行库坑点**：Flutter Windows 依赖 Visual C++ Redistributable（`vcruntime140.dll`、`vcruntime140_1.dll`、`msvcp140.dll` 等），纯净系统直接运行会报错闪退。必须在打包脚本中将这些 DLL 一并复制到 `Release\` 目录中。 |
| **MSIX（Phase 1 不推荐离线使用）** | `msix` 插件打包 | 适合上架 Microsoft Store，卸载干净 | 离线侧载必须使用 `.pfx` 数字证书签名；若无商业代码签名证书而用自签名证书，每台目标电脑都需手动安装受信任根证书，门店离线部署体验极差。 |

### 2. Android 端离线分发

- **构建命令（推荐 `--split-per-abi`）**：
  ```bash
  flutter build apk --release --split-per-abi
  ```
  - 相比默认 `flutter build apk` 生成包含全架构 `.so` 的 fat APK，分 ABI 构建可大幅缩小体积。
  - 日常离线分发主推 **`app-arm64-v8a-release.apk`**（覆盖绝大多数近 8 年 64 位安卓机），老旧 32 位设备备选 `app-armeabi-v7a-release.apk`。
  - `.aab`（`flutter build appbundle`）仅适用于 Google Play 分发，**无法在手机端直接双击离线安装**。
- **签名与覆盖升级数据保障**：
  - 正式构建必须配置固定的发布 Keystore（通过 `android/key.properties` 注入 Gradle，Keystore 与密码离线安全备份，**严禁提交至 Git 仓库**）。
  - 每次发版递增 `pubspec.yaml` 中 `version: x.y.z+N` 的构建号 `N`（对应 Android `versionCode`）。只要 `applicationId` 与签名保持一致，用户直接下载新 APK 覆盖安装即可无缝保留应用私有目录下的 SQLite 数据库，并在首次启动时自动触发 Drift 的 `stepByStep` 迁移。

> 参考来源：
> - [Flutter Official Docs — Build and release a Windows app](https://docs.flutter.dev/deployment/windows)
> - [Flutter Official Docs — Build and release an Android app](https://docs.flutter.dev/deployment/android)
> - [pub.dev — `inno_bundle`](https://pub.dev/packages/inno_bundle)
