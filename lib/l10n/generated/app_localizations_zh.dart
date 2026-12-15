// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => '久米库存本';

  @override
  String get bootstrapInitializing => '正在初始化本地库存库…';

  @override
  String get bootstrapFailedTitle => '启动失败';

  @override
  String get emptyInventoryTitle => '当前仓库暂无库存记录';

  @override
  String get emptyInventorySubtitle => '已完成离线数据库初始化，可随时登记货号与库存。';

  @override
  String get storageModeInstalled => '安装模式';

  @override
  String get storageModePortable => '便携模式';

  @override
  String get storageModeAndroid => '本机私有存储';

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
  String get searchHint => '搜索货号、颜色、码数或备注（空格分词）';

  @override
  String get clearSearchTooltip => '清空搜索';

  @override
  String get emptySearchTitle => '未找到匹配的库存记录';

  @override
  String get emptySearchSubtitle => '试试更换关键词，或清空搜索查看当前仓库全部库存。';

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
  String get itemCodeHint => '例如：6112';

  @override
  String get colorLabel => '颜色';

  @override
  String get colorHint => '例如：黑色';

  @override
  String get sizeLabel => '码数';

  @override
  String get sizeHint => '例如：M / XL / 均码';

  @override
  String get quantityLabel => '数量';

  @override
  String get quantityHint => '非负整数';

  @override
  String get noteLabel => '备注（可选，货号级）';

  @override
  String get noteHint => '例如：十三行三楼档口';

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
  String get savedContinueSnack => '已保存，可继续记本款';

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
    return '将从当前仓库删除货号「$itemCode」及其下全部规格，历史流水仍会保留以支持同步。';
  }

  @override
  String get deleteSkuDialogTitle => '确认删除规格？';

  @override
  String deleteSkuDialogMessage(String itemCode, String color, String size) {
    return '将从货号「$itemCode」下删除「$color · $size」，历史流水仍会保留以支持同步。';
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
  String get skuActionsTooltip => '规格操作';

  @override
  String get warehouseSectionTitle => '仓库管理';

  @override
  String get backupRestoreSectionTitle => '备份与恢复';

  @override
  String get backupRestoreSubtitle => '本地 .jmbak 备份与恢复';

  @override
  String get aboutSectionTitle => '关于';

  @override
  String get invalidQuantityError => '请输入大于等于 0 的整数';

  @override
  String get bootstrapErrorUnsupportedPlatform =>
      '当前操作系统不受支持，仅支持 Windows 与 Android。';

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
}
