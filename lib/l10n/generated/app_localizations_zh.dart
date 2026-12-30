// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'JiuMi库存本';

  @override
  String get bootstrapInitializing => '正在初始化本地库存库…';

  @override
  String get bootstrapFailedTitle => '启动失败';

  @override
  String get emptyInventoryTitle => '当前仓库暂无库存记录';

  @override
  String get storageModeInstalled => '安装模式';

  @override
  String get storageModePortable => '便携模式';

  @override
  String get storageModeAndroid => '本机私有存储';

  @override
  String get storageModeIos => '本机私有存储';

  @override
  String warehouseCountLabel(int count) {
    return '已就绪仓库：$count 个';
  }

  @override
  String get registerStockButton => '登记库存';

  @override
  String get registerFirstStockButton => '登记第一件库存';

  @override
  String get exportExcelButton => '导出 Excel';

  @override
  String get lanSyncButton => '局域网同步';

  @override
  String get settingsButton => '设置';

  @override
  String get searchHint => '搜索货号、颜色、码数或备注';

  @override
  String get clearSearchTooltip => '清空搜索';

  @override
  String get emptySearchTitle => '未找到匹配的库存记录';

  @override
  String get clearSearchButton => '清空搜索';

  @override
  String styleTotalQuantityLabel(int count) {
    return '共 $count 件';
  }

  @override
  String warehouseSummaryLabel(int styleCount, int totalQuantity) {
    return '$styleCount 个货号 · 共 $totalQuantity 件';
  }

  @override
  String get addToThisStyleButton => '记本款';

  @override
  String get editStyleTooltip => '编辑货号与备注';

  @override
  String get deleteStyleTooltip => '删除整款';

  @override
  String get editSkuTooltip => '编辑颜色与码数';

  @override
  String get deleteSkuTooltip => '删除规格';

  @override
  String get decrementQtyTooltip => '减少 1 件';

  @override
  String get incrementQtyTooltip => '增加 1 件';

  @override
  String get zeroStockBadge => '0 库存';

  @override
  String get registerDialogTitle => '登记库存';

  @override
  String get targetWarehouseLabel => '目标仓库';

  @override
  String get itemCodeLabel => '货号';

  @override
  String get itemCodeHint => '如：6112';

  @override
  String get colorLabel => '颜色';

  @override
  String get colorHint => '如：黑色';

  @override
  String get sizeLabel => '码数';

  @override
  String get sizeHint => '如：M / XL';

  @override
  String get quantityLabel => '数量';

  @override
  String get noteLabel => '备注（可选）';

  @override
  String get noteHint => '如：档口名 / 供应商';

  @override
  String get saveAndContinueButton => '保存并继续记本款';

  @override
  String get saveAndReturnButton => '保存并返回';

  @override
  String get cancelButton => '取消';

  @override
  String get confirmButton => '确定';

  @override
  String get saveButton => '保存';

  @override
  String get deleteButton => '删除';

  @override
  String mergedQuantitySnack(int count) {
    return '已合并累加至 $count 件';
  }

  @override
  String get savedContinueSnack => '已保存';

  @override
  String get savedStockSnack => '已登记库存';

  @override
  String get editStyleDialogTitle => '编辑货号';

  @override
  String get editSkuDialogTitle => '编辑规格';

  @override
  String get deleteStyleDialogTitle => '确认删除整款？';

  @override
  String deleteStyleDialogMessage(String itemCode) {
    return '将从当前仓库删除货号「$itemCode」及其下全部规格。';
  }

  @override
  String get deleteSkuDialogTitle => '确认删除规格？';

  @override
  String deleteSkuDialogMessage(String itemCode, String color, String size) {
    return '将从货号「$itemCode」下删除「$color · $size」。';
  }

  @override
  String get settingsDialogTitle => '仓库与本机设置';

  @override
  String get defaultWarehouseBadge => '默认';

  @override
  String get setAsDefaultButton => '设为默认';

  @override
  String get renameWarehouseTooltip => '重命名仓库';

  @override
  String get renameWarehouseDialogTitle => '重命名仓库';

  @override
  String get addWarehouseButton => '新增仓库';

  @override
  String get addWarehouseDialogTitle => '新增仓库';

  @override
  String get addWarehouseNameHint => '例如：广州十三行仓';

  @override
  String warehouseCreatedSnack(String warehouseName) {
    return '已新增仓库「$warehouseName」';
  }

  @override
  String get deleteWarehouseTooltip => '删除仓库';

  @override
  String get deleteWarehouseDialogTitle => '确认删除仓库？';

  @override
  String deleteWarehouseNonEmptyMessage(
    String warehouseName,
    int styleCount,
    int totalQuantity,
  ) {
    return '将删除仓库「$warehouseName」及其下 $styleCount 个货号（共 $totalQuantity 件）。';
  }

  @override
  String deleteWarehouseEmptyMessage(String warehouseName) {
    return '将删除空仓库「$warehouseName」。';
  }

  @override
  String warehouseDeletedSnack(String warehouseName) {
    return '已删除仓库「$warehouseName」';
  }

  @override
  String get warehouseNameLabel => '仓库名称';

  @override
  String get deviceIdLabel => '本机设备 ID';

  @override
  String get storageModeLabel => '存储模式';

  @override
  String get featureComingSoonExport => '导出 Excel 功能将在后续版本接入。';

  @override
  String get featureComingSoonLanSync => '局域网同步功能将在后续版本接入。';

  @override
  String get featureComingSoonBackupRestore => '备份与恢复功能将在后续版本接入。';

  @override
  String get switchWarehouseTitle => '切换仓库';

  @override
  String get warehouseSwitcherTooltip => '切换当前仓库';

  @override
  String get moreActionsTooltip => '更多操作';

  @override
  String get styleActionsTooltip => '款式操作';

  @override
  String get warehouseSectionTitle => '仓库管理';

  @override
  String get backupRestoreSectionTitle => '备份与恢复';

  @override
  String get aboutSectionTitle => '关于';

  @override
  String get invalidQuantityError => '请输入大于等于 0 的整数';

  @override
  String get bootstrapErrorUnsupportedPlatform =>
      '当前操作系统不受支持，仅支持 Windows、Android 与 iOS。';

  @override
  String bootstrapErrorPortableDirCreateFailed(String path, String detail) {
    return '便携模式数据目录无法创建（$path）：$detail。请检查目录写入权限。';
  }

  @override
  String bootstrapErrorPortableDirNotWritable(String path) {
    return '便携模式数据目录不可写（$path）。请将程序放到有写入权限的目录后重试。';
  }

  @override
  String get bootstrapErrorLocalAppDataUnavailable =>
      '无法获取 Windows 本地应用数据目录（%LOCALAPPDATA%）。';

  @override
  String get bootstrapErrorAndroidStorageUnavailable =>
      '无法获取 Android 应用私有存储目录。';

  @override
  String get bootstrapErrorIosStorageUnavailable => '无法获取 iOS 应用私有存储目录。';

  @override
  String bootstrapErrorLayoutDirInitFailed(String path, String detail) {
    return '无法初始化数据目录（$path）：$detail';
  }

  @override
  String get inventoryErrorItemCodeRequired => '货号不能为空';

  @override
  String get inventoryErrorColorRequired => '颜色不能为空';

  @override
  String get inventoryErrorSizeRequired => '码数不能为空';

  @override
  String get inventoryErrorNegativeQuantity => '数量不能小于 0';

  @override
  String get inventoryErrorWarehouseNameRequired => '仓库名称不能为空';

  @override
  String get inventoryErrorWarehouseNotFound => '指定的仓库不存在';

  @override
  String get inventoryErrorDefaultWarehouseNotFound => '未找到默认仓库';

  @override
  String get inventoryErrorStyleNotFound => '指定的货号不存在或已删除';

  @override
  String get inventoryErrorSkuNotFound => '指定的规格不存在或已删除';

  @override
  String get inventoryErrorSkuParentStyleNotFound => '该规格所属的货号不存在或已删除';

  @override
  String inventoryErrorStyleDeletedConflict(String itemCode) {
    return '当前仓库曾删除过货号「$itemCode」，无法直接改名冲突，请更换货号或重新登记恢复';
  }

  @override
  String inventoryErrorStyleAlreadyExists(String itemCode) {
    return '当前仓库已存在货号「$itemCode」，无法重复命名';
  }

  @override
  String inventoryErrorSkuDeletedConflict(String color, String size) {
    return '该货号下曾删除过「$color / $size」规格，无法直接改名冲突，请更换名称或重新登记恢复';
  }

  @override
  String inventoryErrorSkuAlreadyExists(String color, String size) {
    return '该货号下已存在「$color / $size」规格，无法重复命名';
  }

  @override
  String inventoryErrorWarehouseNameConflict(String warehouseName) {
    return '已存在同名仓库「$warehouseName」';
  }

  @override
  String get inventoryErrorCannotDeleteLastWarehouse =>
      '至少需要保留 1 个仓库，无法删除最后一个仓库';

  @override
  String get lanSyncPageTitle => '局域网同步';

  @override
  String get lanSyncTabConnect => '连接另一端';

  @override
  String get lanSyncTabHost => '作为被连接端';

  @override
  String get lanSyncRememberedPeerTitle => '已配对设备';

  @override
  String lanSyncOneTapSyncButton(String deviceName) {
    return '一键同步 $deviceName';
  }

  @override
  String lanSyncLastAddressLabel(String host, int port) {
    return '上次地址：$host:$port';
  }

  @override
  String get lanSyncScanQrButton => '扫码同步';

  @override
  String get lanSyncManualSectionTitle => '手动输入连接信息';

  @override
  String get lanSyncHostLabel => '对方局域网 IP';

  @override
  String get lanSyncHostHint => '例如：192.168.1.10';

  @override
  String get lanSyncPortLabel => '端口';

  @override
  String get lanSyncPortHint => '例如：45890';

  @override
  String get lanSyncPairCodeLabel => '6 位配对码';

  @override
  String get lanSyncPairCodeHint => '6 位数字';

  @override
  String get lanSyncStartSyncButton => '开始同步';

  @override
  String get lanSyncSyncingLabel => '正在同步…';

  @override
  String get lanSyncForgetPeerTooltip => '移除已记住设备';

  @override
  String get lanSyncHostIdleHint => '开启后，另一端可扫码或手动输入同步';

  @override
  String get lanSyncStartHostButton => '开启本机同步服务';

  @override
  String get lanSyncStopHostButton => '停止服务';

  @override
  String get lanSyncRefreshPairCodeButton => '刷新配对码';

  @override
  String get lanSyncHostRunningBadge => '同步服务已开启';

  @override
  String get lanSyncHostBackgroundRunningBadge => '后台运行中（关闭此页保持开启）';

  @override
  String get lanSyncQrCaption => '扫码同步';

  @override
  String get lanSyncManualFallbackTitle => '手动输入信息';

  @override
  String get lanSyncDeviceNameLabel => '本机名称';

  @override
  String get lanSyncWaitingForPeerHint => '等待另一端连接…';

  @override
  String lanSyncCompletedSnack(int sentCount, int receivedCount) {
    return '同步完成：发送 $sentCount 条，接收 $receivedCount 条';
  }

  @override
  String get lanSyncQrScanTitle => '扫描同步二维码';

  @override
  String get lanSyncQrScanHint => '将另一端屏幕上的同步二维码置于框内';

  @override
  String get lanSyncQrScanCameraDenied => '无法打开相机（可能未授予相机权限），可返回使用手动输入配对。';

  @override
  String get lanSyncBackToManualButton => '改用手动输入';

  @override
  String get lanSyncErrorInvalidQr => '二维码内容无效，请扫描本应用生成的局域网同步二维码。';

  @override
  String get lanSyncErrorInvalidHostOrPort => '请输入有效的局域网 IP 地址与端口号（1–65535）。';

  @override
  String get lanSyncErrorInvalidPairCode => '请输入 6 位数字配对码。';

  @override
  String get lanSyncErrorNonPrivateNetwork =>
      '安全限制：仅允许同一局域网（私网）或本机回环地址连接，已拒绝公网地址。';

  @override
  String get lanSyncErrorUnauthorized => '配对码错误或配对令牌已过期，请核对 6 位配对码或重新配对。';

  @override
  String lanSyncErrorSchemaMismatch(int localVersion, int remoteVersion) {
    return '两端数据结构版本不一致（本地 v$localVersion，对方 v$remoteVersion），请先升级低版本端后再同步。';
  }

  @override
  String get lanSyncErrorServerUnavailable =>
      '无法连接，请确认在同一 Wi-Fi 且对方已开启服务，或重新扫码配对';

  @override
  String get lanSyncErrorProtocol => '同步通信异常，请重试或重新配对。';

  @override
  String get lanSyncErrorLocalNetworkUnavailable =>
      '未检测到可用的局域网 IPv4 地址，请检查是否已连接 Wi-Fi 或局域网。';

  @override
  String get lanSyncErrorRestoreConflictGuard => '检测到备份恢复，自动同步已暂停，请先处理同步冲突。';

  @override
  String get lanSyncRestoreGuardBannerMessage => '检测到备份恢复，自动同步已暂停';

  @override
  String get lanSyncRestoreGuardBannerAction => '立即处理';

  @override
  String get lanSyncRestoreConflictDialogTitle => '检测到备份恢复冲突';

  @override
  String lanSyncRestoreConflictHostBody(String deviceName) {
    return '已配对的电脑「$deviceName」刚执行过备份恢复，为防止旧数据被自动同步静默覆盖，已暂停自动同步。请选择后续处理方式：';
  }

  @override
  String get lanSyncRestoreConflictLocalBody =>
      '本机刚执行过备份恢复，为防止手机数据与电脑静默双向合并，已暂停自动同步。请选择后续处理方式：';

  @override
  String get lanSyncRestoreConflictMergeButton => '常规双向合并（保留手机新增记录）';

  @override
  String get lanSyncRestoreConflictOverwriteButton => '以电脑数据覆盖手机';

  @override
  String get lanSyncRestoreConflictManualGuideTitle => '需要以电脑数据覆盖手机？';

  @override
  String get lanSyncRestoreConflictManualGuideBody =>
      '请在电脑端「设置 → 备份与恢复」导出最新 .jmbak 备份文件发送到手机，再在手机端「设置 → 备份与恢复」导入恢复。';

  @override
  String get lanSyncRestoreConflictOpenBackupButton => '前往备份与恢复';

  @override
  String get lanSyncRestoreConflictLaterButton => '稍后处理';

  @override
  String get lanSyncRestoreConflictMergingLabel => '正在执行双向合并…';

  @override
  String get lanSyncRestoreConflictOverwritingLabel => '正在下载并覆盖本机数据…';

  @override
  String get lanSyncRestoreConflictOverwriteSuccessSnack => '已以电脑数据覆盖手机库存';

  @override
  String get lanSyncDefaultAndroidDeviceName => 'Android 手机';

  @override
  String get lanSyncDefaultIosDeviceName => 'iPhone';

  @override
  String get lanSyncDefaultWindowsDeviceName => 'Windows 电脑';

  @override
  String get exportDialogTitle => '导出 Excel 库存明细表';

  @override
  String exportScopeCurrentWarehouse(String warehouseName) {
    return '当前仓库（$warehouseName）';
  }

  @override
  String exportScopeCurrentWarehouseSubtitle(int skuCount) {
    return '共 $skuCount 条规格';
  }

  @override
  String exportScopeAllWarehouses(int warehouseCount) {
    return '全部 $warehouseCount 个仓库';
  }

  @override
  String exportScopeAllWarehousesSubtitle(int skuCount) {
    return '按仓库分表 · 共 $skuCount 条规格';
  }

  @override
  String get exportNoDataHint => '当前条件下无可导出数据';

  @override
  String get exportConfirmButton => '确认导出';

  @override
  String get exportingLabel => '正在导出…';

  @override
  String get exportSaveDialogTitle => '导出库存明细表（.xlsx）';

  @override
  String get exportShareSubject => '久米库存明细表';

  @override
  String exportSuccessWindowsSnack(String fileName) {
    return '已保存：$fileName';
  }

  @override
  String exportSuccessAndroidSnack(String fileName) {
    return '已生成导出文件：$fileName';
  }

  @override
  String get exportOpenFileAction => '打开文件';

  @override
  String get exportOpenFolderAction => '打开所在文件夹';

  @override
  String get exportOpenLocallyAction => '用本机应用打开';

  @override
  String get exportErrorNoData => '当前条件下无可导出数据';

  @override
  String get exportErrorWarehouseNotFound => '未找到目标仓库，请刷新后重试。';

  @override
  String get exportErrorEncodeFailed => '生成 Excel 文件失败，请重试。';

  @override
  String get exportErrorCacheDirUnavailable => '无法访问应用导出缓存目录。';

  @override
  String get exportErrorOpenFileFailed => '无法使用本机应用打开该文件，请确认已安装表格查看软件。';

  @override
  String get exportErrorOpenFolderFailed => '无法打开文件所在文件夹。';

  @override
  String get exportErrorShareFailed => '调起系统分享失败，您仍可尝试用本机应用打开。';

  @override
  String get backupPageTitle => '备份与恢复';

  @override
  String get backupManualSectionTitle => '手动备份与外部恢复';

  @override
  String get backupNowButton => '立即导出备份 (.jmbak)';

  @override
  String get backupSaveToFolderButton => '保存到本机文件夹';

  @override
  String get backupRestoreExternalButton => '从外部 .jmbak 文件恢复';

  @override
  String get backupSaveDialogTitle => '保存库存备份文件 (.jmbak)';

  @override
  String get backupPickDialogTitle => '选择要恢复的 .jmbak 备份文件';

  @override
  String get backupShareSubject => 'JiuMi库存本备份文件';

  @override
  String get backupCreatingLabel => '正在生成备份…';

  @override
  String get backupValidatingLabel => '正在校验备份文件…';

  @override
  String get backupRestoringTitle => '正在恢复库存数据…';

  @override
  String get backupRestoringSubtitle => '请勿关闭应用，正在恢复数据…';

  @override
  String backupSuccessWindowsSnack(String fileName) {
    return '已导出备份：$fileName';
  }

  @override
  String backupSuccessAndroidSnack(String fileName) {
    return '已生成备份：$fileName';
  }

  @override
  String get backupOpenFolderAction => '打开所在文件夹';

  @override
  String get backupSnapshotsSectionTitle => '本机快照（自动 / 恢复前保护）';

  @override
  String get backupSnapshotsRetentionHint => '自动保留近 7 份日常快照与 3 份恢复前快照';

  @override
  String get backupSnapshotsEmpty => '暂无本机快照';

  @override
  String get backupSnapshotKindAuto => '自动快照';

  @override
  String get backupSnapshotKindPreRestore => '恢复前保护';

  @override
  String backupSnapshotCountsSummary(
    int styleCount,
    int skuCount,
    int movementCount,
  ) {
    return '$styleCount 款式 · $skuCount 规格 · $movementCount 条库存变动记录';
  }

  @override
  String get backupSnapshotRestoreButton => '还原';

  @override
  String get backupSnapshotExportButton => '导出';

  @override
  String get backupSnapshotShareButton => '分享';

  @override
  String get backupCompareDialogTitle => '确认覆盖恢复备份';

  @override
  String get backupCompareDialogWarning => '恢复将用备份覆盖本机全部仓库与库存数据。';

  @override
  String get backupCompareCurrentHeading => '当前本机数据';

  @override
  String get backupCompareBackupHeading => '待恢复备份数据';

  @override
  String get backupCompareTimeLabel => '备份时间';

  @override
  String get backupCompareAppVersionLabel => '软件版本';

  @override
  String get backupCompareStylesLabel => '款式数';

  @override
  String get backupCompareSkusLabel => '规格数';

  @override
  String get backupCompareMovementsLabel => '库存变动记录';

  @override
  String get backupCompareConfirmCheckbox => '我已核对差异，确认覆盖本机库存数据';

  @override
  String get backupCompareConfirmButton => '确认覆盖恢复';

  @override
  String get backupRestoreSuccessSnack => '已恢复备份数据';

  @override
  String get backupErrorInvalidZip => '所选文件不是有效的 .jmbak 备份压缩包，请检查文件是否完整。';

  @override
  String get backupErrorMissingManifest => '备份文件缺少有效的 manifest.json 清单信息，无法恢复。';

  @override
  String get backupErrorEncryptedUnsupported => '当前版本暂不支持恢复加密的 .jmbak 备份文件。';

  @override
  String get backupErrorAppIdMismatch => '该备份文件不属于「JiuMi库存本」，已拒绝恢复。';

  @override
  String get backupErrorMissingDatabase =>
      '备份文件中缺少 database.sqlite 数据库文件，无法恢复。';

  @override
  String get backupErrorChecksumMismatch =>
      '备份文件校验失败（SHA-256 不一致），文件可能已损坏或被篡改。';

  @override
  String get backupErrorCorruptedDatabase =>
      '备份中的 SQLite 数据库已损坏（完整性校验未通过），已中止恢复。';

  @override
  String get backupErrorMissingSchema => '备份数据库缺少核心数据表或只增不改触发器，无法安全恢复。';

  @override
  String backupErrorNewerSchema(int backupVersion, int appVersion) {
    return '该备份由更高版本软件生成（数据版本 v$backupVersion，当前软件仅支持 v$appVersion），请先升级软件后再恢复。';
  }

  @override
  String get backupErrorPreRestoreFailed => '创建恢复前保护快照失败，为保障数据安全已中止恢复。';

  @override
  String get backupErrorRestoreRolledBack => '恢复或数据迁移失败，已自动从恢复前保护快照完整还原原数据。';

  @override
  String get backupErrorRestoreRollbackFailed =>
      '恢复失败且自动还原也遇到异常，请从本机 backups/pre-restore 目录手动找回快照。';

  @override
  String get backupErrorCacheDirUnavailable => '无法访问应用备份缓存目录。';

  @override
  String get backupErrorCreateFailed => '生成备份文件失败，请重试。';

  @override
  String get backupErrorDatabaseUnavailable => '当前数据库不可用，无法执行备份或恢复。';

  @override
  String get migrationDowngradeTitle => '无法使用旧版本打开数据';

  @override
  String get migrationDowngradeHeadline => '当前本机数据库来自更新版本的JiuMi库存本';

  @override
  String migrationDowngradeDescription(int dbVersion, int appVersion) {
    return '检测到本机数据库结构版本为 v$dbVersion，而当前客户端仅支持至 v$appVersion。为防止数据损坏，应用已停止打开数据库且未对原文件做任何修改。';
  }

  @override
  String get migrationDowngradeGuidanceTitle => '如何处理';

  @override
  String get migrationDowngradeGuidanceBodyWindows =>
      '请安装更新版本的JiuMi库存本（安装包或便携包）后再启动。请勿降级覆盖或手动删除本地数据库文件。';

  @override
  String get migrationDowngradeGuidanceBodyAndroid =>
      '请安装更新版本的JiuMi库存本 APK 后再启动。请勿降级覆盖或手动删除本地数据库文件。';

  @override
  String get migrationDowngradeGuidanceBodyIos =>
      '请安装更新版本的JiuMi库存本 IPA 后再启动。请勿降级覆盖或手动删除本地数据库文件。';

  @override
  String get migrationRecoveryTitle => '数据库升级失败';

  @override
  String get migrationRecoveryHeadline => '升级本机数据库时发生异常，已禁止继续写入';

  @override
  String migrationRecoveryVersionSummary(int fromVersion, int toVersion) {
    return '升级路径：数据库结构 v$fromVersion → v$toVersion';
  }

  @override
  String get migrationReasonSnapshotFailed => '升级前创建保护快照失败，已中止迁移，原数据库未被修改。';

  @override
  String get migrationReasonExecutionFailed => '执行数据库结构升级时发生错误，无法完成迁移。';

  @override
  String get migrationReasonIntegrityFailed => '升级完成后数据库完整性校验未通过，已判定本次迁移不可信。';

  @override
  String get migrationRollbackRestoredNotice =>
      '已自动从迁移前保护快照完整还原原数据库文件，您的历史库存数据安全无损。';

  @override
  String get migrationRollbackFailedNotice =>
      '自动还原原数据库时遇到异常，请务必先导出下方迁移前 .jmbak 快照妥善保存，再联系排查。';

  @override
  String get migrationSnapshotAbortedGuidanceBody =>
      '1. 请检查本机磁盘剩余空间与数据目录写入权限；\n2. 退出当前程序后可重新启动重试，或重新安装此前使用的旧版本JiuMi库存本继续使用原数据库。';

  @override
  String get migrationExportSnapshotButton => '一键导出迁移前快照 (.jmbak)';

  @override
  String get migrationExportSnapshotDialogTitle => '导出迁移前保护快照 (.jmbak)';

  @override
  String get migrationExportSnapshotShareSubject => 'JiuMi库存本迁移前保护快照';

  @override
  String migrationExportSnapshotSuccessWindows(String fileName) {
    return '已导出迁移前快照：$fileName';
  }

  @override
  String migrationExportSnapshotSuccessAndroid(String fileName) {
    return '已调起分享迁移前快照：$fileName';
  }

  @override
  String migrationExportSnapshotFailed(String detail) {
    return '导出迁移前快照失败：$detail';
  }

  @override
  String get migrationRollbackGuidanceTitle => '退回旧版本指引';

  @override
  String get migrationRollbackGuidanceBody =>
      '1. 点击上方按钮导出迁移前 .jmbak 快照并妥善保存；\n2. 退出当前程序，重新安装您此前正常使用的旧版本JiuMi库存本；\n3. 启动旧版本即可继续使用已还原的原数据库（或在「设置 → 备份与恢复」中导入刚刚导出的 .jmbak 快照）。';

  @override
  String get migrationTechnicalDetailLabel => '失败详情';

  @override
  String get aboutPageTitle => '关于JiuMi库存本';

  @override
  String get aboutAppVersionLabel => '应用版本';

  @override
  String get aboutSchemaVersionLabel => '数据库结构版本';

  @override
  String aboutSchemaVersionValue(int version) {
    return 'v$version';
  }

  @override
  String get aboutDeviceIdLabel => '本机设备 ID';

  @override
  String get aboutCopyDeviceIdTooltip => '复制本机设备 ID';

  @override
  String get aboutCopyDeviceIdButton => '复制';

  @override
  String get aboutDeviceIdCopiedSnack => '已复制';

  @override
  String get aboutStorageModeLabel => '数据存储模式';

  @override
  String get aboutStorageModeWindowsInstalled => 'Windows 安装版';

  @override
  String get aboutStorageModeWindowsPortable => 'Windows 便携版';

  @override
  String get aboutStorageModeAndroidPrivate => 'Android 私有目录';

  @override
  String get aboutStorageModeIosPrivate => 'iOS 私有目录';

  @override
  String get aboutOfflineUpgradeTitle => '离线升级指引';

  @override
  String get aboutOfflineUpgradeBodyWindowsInstalled =>
      '直接运行新版安装包覆盖即可，数据不会丢失；升级前建议先备份。';

  @override
  String get aboutOfflineUpgradeBodyWindowsPortable =>
      '解压新版覆盖程序文件，保留同级 portable.flag 与 data 目录；升级前建议先备份。';

  @override
  String get aboutOfflineUpgradeBodyAndroid =>
      '直接覆盖安装新版 APK 即可保留本机数据；升级前建议先备份。';

  @override
  String get aboutOfflineUpgradeBodyIos =>
      '使用同一自签工具覆盖安装新版 IPA 即可保留本机数据；升级前建议先备份。';

  @override
  String get mobileManageModeButton => '管理';

  @override
  String get mobileManageModeDoneButton => '完成';

  @override
  String get mobileDeleteStyleShortButton => '删款';

  @override
  String get lanSyncManagementMenuLabel => '局域网同步管理';

  @override
  String get lanSyncOpenPageAction => '打开同步页';

  @override
  String lanSyncIncomingAppliedSnack(String deviceName) {
    return '已接收来自 $deviceName 的同步';
  }

  @override
  String lanSyncAutoSyncedSnack(String deviceName) {
    return '已自动同步来自 $deviceName 的更新';
  }

  @override
  String get updateCardTitle => '软件更新';

  @override
  String updateCurrentVersionSummary(String version) {
    return '当前版本：$version';
  }

  @override
  String updateAvailableSummary(String version) {
    return '发现新版本 v$version';
  }

  @override
  String get updateCheckButton => '检查更新';

  @override
  String get updateRecheckButton => '重新检查更新';

  @override
  String get updateCheckingButton => '正在检查更新...';

  @override
  String get updateDownloadingButton => '下载中...';

  @override
  String updateDownloadingButtonWithPercent(int percent) {
    return '下载中 $percent%';
  }

  @override
  String get updateVerifyingButton => '校验中...';

  @override
  String get updatePrimaryActionButton => '立即更新';

  @override
  String updateActionButtonWithVersion(String version) {
    return '下载新版本 v$version';
  }

  @override
  String get updateOpenDownloadPageButton => '前往下载页';

  @override
  String updateOpenDownloadPageButtonWithVersion(String version) {
    return '前往下载页 v$version';
  }

  @override
  String get updateAutoCheckSwitchTitle => '启动时自动检查更新';

  @override
  String get updateAutoCheckSwitchSubtitle => '联网检查最新正式版，离线时静默不打扰';

  @override
  String get updateDialogTitle => '发现新版本';

  @override
  String updateDialogVersionTransition(String current, String latest) {
    return 'v$current → v$latest';
  }

  @override
  String updateDialogPackageSize(String size) {
    return '安装包大小：$size';
  }

  @override
  String get updateDialogNotesLabel => '更新说明';

  @override
  String get updateDialogEmptyNotes => '暂无更新说明';

  @override
  String get updateDialogLaterButton => '稍后再说';

  @override
  String get updateDialogSkipButton => '跳过此版本';

  @override
  String get updateUpToDateSnack => '已是最新版本';

  @override
  String get updateOpenInBrowserFallbackButton => '在浏览器中打开下载页';

  @override
  String get updateErrorNetwork => '检查更新失败：网络连接不可用或超时，请稍后重试。';

  @override
  String updateErrorHttp(int statusCode) {
    return '检查更新失败：服务器返回异常状态（HTTP $statusCode）。';
  }

  @override
  String get updateErrorInvalidResponse => '检查更新失败：发布信息格式异常。';

  @override
  String get updateErrorOpenBrowserFailed => '无法打开外部浏览器，请手动访问发布页下载。';

  @override
  String updateDownloadingTitle(String version) {
    return '正在下载 v$version';
  }

  @override
  String get updateVerifyingTitle => '正在校验安装包完整性...';

  @override
  String get updateCancelDownloadButton => '取消';

  @override
  String get updateRetryDownloadButton => '重试';

  @override
  String get updateReadyDialogTitle => '下载完成，是否立即替换更新';

  @override
  String updateReadyDialogBody(String version) {
    return '新版本 v$version 已下载并通过 SHA-256 完整性校验，替换更新将保留您的本地库存数据。';
  }

  @override
  String get updateReadyInstallNowButton => '立即替换更新';

  @override
  String get updateReadyInstallLaterButton => '稍后安装';

  @override
  String updateInstallNowButtonWithVersion(String version) {
    return '立即安装 v$version';
  }

  @override
  String updateReadySummary(String version) {
    return '安装包 v$version 已就绪';
  }

  @override
  String updateDownloadProgressDetail(String downloaded, String total) {
    return '$downloaded / $total';
  }

  @override
  String updateDownloadProgressPercent(int percent) {
    return '$percent%';
  }

  @override
  String get updateErrorDownloadCancelled => '已取消更新下载，可随时重新下载或前往浏览器下载。';

  @override
  String get updateErrorChecksumMissing => '校验失败：发布版本缺少 SHA-256 校验信息，已阻止安装。';

  @override
  String get updateErrorChecksumMismatch =>
      '校验失败：安装包 SHA-256 不匹配，已自动删除损坏文件，请重试或前往浏览器下载。';

  @override
  String get updateErrorStorage => '下载失败：无法写入本地更新缓存目录。';

  @override
  String get updateErrorInstallFailed => '无法启动更新安装程序，请尝试在浏览器中打开下载页手动安装。';

  @override
  String get updateUnknownSourcesDialogTitle => '需要开启「允许安装未知应用」权限';

  @override
  String get updateUnknownSourcesDialogBody =>
      '应用内覆盖安装已校验的官方 APK 安装包需要系统「允许安装未知应用」权限。开启后返回本应用即可一键继续安装，无需重新下载，本机库存数据将完整保留。';

  @override
  String updateUnknownSourcesDialogReturnHint(String version) {
    return '已在系统设置中开启权限？点击下方「继续安装」即可直接安装 v$version，无需重新下载。';
  }

  @override
  String updateUnknownSourcesPermissionReadyHint(String version) {
    return '已检测到安装权限已开启，点击「继续安装」即可开始覆盖更新 v$version。';
  }

  @override
  String get updateUnknownSourcesStillDeniedHint =>
      '尚未开启「允许安装未知应用」权限，请先前往系统设置开启后再继续安装。';

  @override
  String get updateUnknownSourcesOpenSettingsButton => '前往系统设置';

  @override
  String get updateUnknownSourcesReopenSettingsButton => '重新打开设置';

  @override
  String get updateUnknownSourcesResumeInstallButton => '继续安装';

  @override
  String get updateUnknownSourcesOpenSettingsFailedSnack =>
      '无法打开系统权限设置，请手动前往系统设置开启「允许安装未知应用」。';

  @override
  String get reorderStyleTooltip => '拖动调整货号排序';

  @override
  String reorderStyleSemanticsLabel(String itemCode) {
    return '拖动调整货号 $itemCode 排序';
  }

  @override
  String skuQuantityInputSemanticsLabel(String color, String size) {
    return '$color $size 在库数量';
  }

  @override
  String get mobileEmptyInventorySubtitle => '点击下方「登记库存」，录入本仓库的首个货号与规格';

  @override
  String get closeButton => '关闭';

  @override
  String linkedStyleSummaryCompact(int colorCount, int totalQuantity) {
    return '已关联 $colorCount 色 · 共 $totalQuantity 件';
  }

  @override
  String linkedStyleSummaryFull(
    int colorCount,
    int skuCount,
    int totalQuantity,
  ) {
    return '已关联：$colorCount 色 · $skuCount 规格 · 共 $totalQuantity 件';
  }

  @override
  String get linkedStyleNewBadge => '新货号';

  @override
  String get linkedStyleNewHint => '新货号（将新建款式）';

  @override
  String linkedColorCountLabel(int count) {
    return '$count色';
  }

  @override
  String linkedSizeCountLabel(int count) {
    return '$count码';
  }

  @override
  String get linkedNoRecordLabel => '无记录';

  @override
  String get linkedPickColorFirstLabel => '先选颜色';

  @override
  String get linkedPickColorFirstShort => '选色';

  @override
  String get linkedNewColorLabel => '新颜色';

  @override
  String get linkedNewColorShort => '新色';

  @override
  String get linkedNewStyleShort => '新款';

  @override
  String linkedColorPickerTitle(String itemCode) {
    return '$itemCode 已有颜色';
  }

  @override
  String linkedColorPickerNewStyleTitle(String itemCode) {
    return '新货号 $itemCode';
  }

  @override
  String get linkedColorPickerNoItemCodeTitle => '未输入货号';

  @override
  String get linkedColorPickerEmptyNoItemCode => '请先输入货号，再查看该货号在库颜色。';

  @override
  String linkedColorPickerEmptyNewStyle(String itemCode) {
    return '当前仓库暂无货号「$itemCode」的颜色记录，请直接手动输入。';
  }

  @override
  String linkedColorSizesPreview(String sizes) {
    return '已有码数：$sizes';
  }

  @override
  String linkedOnHandBadge(int count) {
    return '在库 $count';
  }

  @override
  String linkedSizePickerTitle(String itemCode, String color) {
    return '$itemCode · $color 已有码数';
  }

  @override
  String linkedSizePickerStyleOnlyTitle(String itemCode) {
    return '$itemCode 已有码数';
  }

  @override
  String get linkedSizePickerNoLinkedTitle => '暂无关联码数';

  @override
  String get linkedSizePickerEmptyNoItemCode => '请先输入货号与颜色，再查看当前仓库已有码数。';

  @override
  String linkedSizePickerEmptyNewStyle(String itemCode) {
    return '当前仓库暂无货号「$itemCode」的码数记录，请直接手动输入。';
  }

  @override
  String linkedSizePickerEmptyNoColor(String itemCode) {
    return '请先选择或输入「$itemCode」的颜色，以查看该颜色在库码数。';
  }

  @override
  String linkedSizePickerEmptyNewColor(String itemCode, String color) {
    return '「$itemCode · $color」在当前仓库暂无已有码数，请直接手动输入新码数。';
  }
}
