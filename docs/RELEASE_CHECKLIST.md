# JiuMi-Inventory 离线发布构建与验收清单（Phase 1）

本文档沉淀 Windows 11 与 Android 双端离线打包分发流程、签名约定、清单隐私审计及发布前人工验收清单（遵循 [ADR 0003](adr/0003-packaging-data-dir-and-migration.md)）。

---

## 1. 发布前准备

1. **递增版本号与 `versionCode`**
   - 编辑 `pubspec.yaml` 中的 `version: <semver>+<build>`（例如 `1.0.1+2`）。
   - **硬约束**：每次正式发布必须严格递增 `+<build>`（Android `versionCode`），确保旧版本覆盖升级时完整保留私有 SQLite 与 `device_id`。
2. **确认 Release 签名凭据（Android）**
   - 参考 `android/key.properties.example` 创建本地被 Git 忽略的 `android/key.properties`，或配置环境变量：
     - `JIUMI_KEYSTORE_PATH`
     - `JIUMI_KEYSTORE_PASSWORD`
     - `JIUMI_KEY_ALIAS`
     - `JIUMI_KEY_PASSWORD`
   - **安全红线**：严禁将 `.jks` / `.keystore` 或 `android/key.properties` 提交至 Git 仓库；离线 Keystore 须长期安全异地备份。
3. **确认本地环境**
   - Windows 构建依赖：已开启 Windows「开发者模式」（Flutter Windows 插件符号链接所需）、已安装 Visual Studio 2022 C++ 桌面工具链与 Inno Setup（默认 `D:\Tools\InnoSetup6\ISCC.exe`）。
   - Android 构建依赖：JDK 17 + Android SDK（`ANDROID_HOME` 已配置，含 `build-tools` 中的 `aapt2.exe`）。
   - 缓存环境变量：`PUB_CACHE`、`GRADLE_USER_HOME` 指向非 `C:` 路径（如 `D:\Tools\cache\...`）。

---

## 2. 一键发布构建命令

### 2.1 Windows 11 双形态离线包（Per-User 安装包 + Portable 便携版）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_windows_release.ps1
```

产出物位于 `dist/`：
- `JiuMi-Inventory-v<semver>-windows-x64-setup.exe`（Per-User 安装包，默认安装至 `%LOCALAPPDATA%\Programs\JiuMi-Inventory`，免 UAC）
- `JiuMi-Inventory-v<semver>-windows-x64-portable.zip`（便携版压缩包，根目录内置 `portable.flag`）
- `SHA256SUMS-windows.txt`

脚本自动校验项：
- 两种产物均随包内置必需 Visual C++ 运行时 DLL（`vcruntime140.dll`、`vcruntime140_1.dll`、`msvcp140.dll`、`msvcp140_1.dll`、`msvcp140_2.dll`、`concrt140.dll`）。
- 安装包 Staging 目录不含 `portable.flag`；便携 ZIP 根目录必须包含 `portable.flag` 与 `jiumi_inventory.exe`。

### 2.2 Android 离线分架构 APK（含合并清单自动审计）

正式签名发布：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_android_release.ps1
```

> 仅限本地未配置正式 Keystore 时的流程演练（严禁对外分发）：追加 `-AllowDebugSigning`。

产出物位于 `dist/`：
- `JiuMi-Inventory-v<semver>-android-arm64-v8a.apk`（64 位主推包）
- `JiuMi-Inventory-v<semver>-android-armeabi-v7a.apk`（32 位兼容包）
- `SHA256SUMS-android.txt`

脚本通过 `aapt2 dump xmltree` 自动审计两份最终合并后的 `AndroidManifest.xml`：
- `package="com.jiumi.inventory"`
- `android:allowBackup="false"`
- `android:fullBackupContent="false"`
- `android:dataExtractionRules` 指向 `@xml/data_extraction_rules`（排除全部云备份与设备迁移域）
- `uses-permission` 严格仅允许 `INTERNET`、`ACCESS_NETWORK_STATE`、`CAMERA`（以及 AndroidX 自动注入的私有 `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`），无多余敏感权限。

---

## 3. 发布前全链路人工验收清单

### 3.1 Windows 11 安装、隔离、单实例与升级卸载

- [ ] **离线纯净环境安装（免 UAC）**：在未联网 Windows 11（或普通标准用户账户）运行 `JiuMi-Inventory-v<semver>-windows-x64-setup.exe`，确认不弹出 UAC 管理员提权框，默认安装到 `%LOCALAPPDATA%\Programs\JiuMi-Inventory`，安装完成后可正常启动且无缺失 VC++ DLL 报错。
- [ ] **便携版数据完全隔离**：解压 `JiuMi-Inventory-v<semver>-windows-x64-portable.zip` 至任意可写目录（如 `D:\Temp\JiuMi-Portable\`），确认根目录存在 `portable.flag`；启动后录入测试款式/库存，确认数据严格写入同级 `./data/inventory.sqlite` 与 `./data/device.json`，且 `%LOCALAPPDATA%\JiuMi-Inventory\` 未受任何影响。
- [ ] **同目录双开唤醒 & 跨目录并存**：
  - [ ] 最小化已运行的安装版窗口，再次双击安装版快捷方式：原窗口自动恢复并置顶，无第二个安装版进程残留。
  - [ ] 保持安装版运行的同时启动便携版：两者同时正常运行、互不阻塞、数据各自独立。
  - [ ] 再次双击同一便携版目录的 `jiumi_inventory.exe`：仅唤醒便携版窗口并退出新进程（不会误唤醒安装版窗口）。
- [ ] **安装互斥 & 覆盖升级保数据**：
  - [ ] 在安装版运行状态下运行同版或新版 `setup.exe`：Inno Setup 通过 `AppMutex` 提示关闭正在运行的安装版进程（仅运行便携版时不应阻止安装/升级）。
  - [ ] 关闭后完成覆盖升级：启动后原有款式、SKU、库存流水与 `设置 -> 关于` 中的 `device_id` 完整保留。
- [ ] **卸载保数据**：通过「应用和功能」卸载安装版，确认卸载界面无「删除用户数据」勾选项；卸载完成后核对 `%LOCALAPPDATA%\JiuMi-Inventory\` 目录及其中的 `data/inventory.sqlite`、`device.json`、`backups/` 完整保留。

### 3.2 Android 离线 APK 安装与隐私核验

- [ ] **离线侧载安装**：将 `JiuMi-Inventory-v<semver>-android-arm64-v8a.apk` 传输至离线 Android 手机完成安装，确认应用图标与名称为「JiuMi库存本」，无任何公网连接提示或联网报错。
- [ ] **同签名覆盖升级保数据**：使用递增 `+<build>` 的新版 APK 覆盖安装，确认原有库存数据、`device_id` 与同步历史完整保留。
- [ ] **权限与零公网验证**：拒绝相机权限时，仍可通过「手动输入 IP + 6 位配对码」完成局域网同步；飞行模式（仅开局域网 Wi-Fi）下全部核心功能正常。

### 3.3 跨端局域网同步与 `.jmbak` 跨机恢复

- [ ] **手机 ↔ 电脑局域网双向同步**：同一局域网 Wi-Fi 下，分别在手机端与 Windows 端各自录入/调整库存后发起双向同步，确认两端最终在库数量、款式列表与流水记录完全一致，且重复同步具备幂等性。
- [ ] **`.jmbak` 跨机备份与恢复**：在一端导出 `.jmbak` 备份文件，拷贝至另一端执行恢复，确认恢复前自动生成 `backups/pre-restore/` 快照、恢复后全量数据与库存汇总准确无误，且本机 `device_id` 保持不变。
