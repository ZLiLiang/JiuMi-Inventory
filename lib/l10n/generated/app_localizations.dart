import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('zh')];

  /// Application display name
  ///
  /// In zh, this message translates to:
  /// **'JiuMi库存本'**
  String get appTitle;

  /// Loading text shown while initializing storage and database
  ///
  /// In zh, this message translates to:
  /// **'正在初始化本地库存库…'**
  String get bootstrapInitializing;

  /// Title shown when storage or database bootstrap fails
  ///
  /// In zh, this message translates to:
  /// **'启动失败'**
  String get bootstrapFailedTitle;

  /// Empty state headline for an initialized empty warehouse
  ///
  /// In zh, this message translates to:
  /// **'当前仓库暂无库存记录'**
  String get emptyInventoryTitle;

  /// Label for Windows installed storage mode
  ///
  /// In zh, this message translates to:
  /// **'安装模式'**
  String get storageModeInstalled;

  /// Label for Windows portable storage mode
  ///
  /// In zh, this message translates to:
  /// **'便携模式'**
  String get storageModePortable;

  /// Label for Android private storage mode
  ///
  /// In zh, this message translates to:
  /// **'本机私有存储'**
  String get storageModeAndroid;

  /// Label for iOS private storage mode
  ///
  /// In zh, this message translates to:
  /// **'本机私有存储'**
  String get storageModeIos;

  /// Summary count of initialized warehouses
  ///
  /// In zh, this message translates to:
  /// **'已就绪仓库：{count} 个'**
  String warehouseCountLabel(int count);

  /// No description provided for @registerStockButton.
  ///
  /// In zh, this message translates to:
  /// **'登记库存'**
  String get registerStockButton;

  /// No description provided for @registerFirstStockButton.
  ///
  /// In zh, this message translates to:
  /// **'登记第一件库存'**
  String get registerFirstStockButton;

  /// No description provided for @exportExcelButton.
  ///
  /// In zh, this message translates to:
  /// **'导出 Excel'**
  String get exportExcelButton;

  /// No description provided for @lanSyncButton.
  ///
  /// In zh, this message translates to:
  /// **'局域网同步'**
  String get lanSyncButton;

  /// No description provided for @settingsButton.
  ///
  /// In zh, this message translates to:
  /// **'设置'**
  String get settingsButton;

  /// No description provided for @searchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索货号、颜色、码数或备注'**
  String get searchHint;

  /// No description provided for @clearSearchTooltip.
  ///
  /// In zh, this message translates to:
  /// **'清空搜索'**
  String get clearSearchTooltip;

  /// No description provided for @emptySearchTitle.
  ///
  /// In zh, this message translates to:
  /// **'未找到匹配的库存记录'**
  String get emptySearchTitle;

  /// No description provided for @clearSearchButton.
  ///
  /// In zh, this message translates to:
  /// **'清空搜索'**
  String get clearSearchButton;

  /// No description provided for @styleTotalQuantityLabel.
  ///
  /// In zh, this message translates to:
  /// **'共 {count} 件'**
  String styleTotalQuantityLabel(int count);

  /// No description provided for @warehouseSummaryLabel.
  ///
  /// In zh, this message translates to:
  /// **'{styleCount} 个货号 · 共 {totalQuantity} 件'**
  String warehouseSummaryLabel(int styleCount, int totalQuantity);

  /// No description provided for @addToThisStyleButton.
  ///
  /// In zh, this message translates to:
  /// **'记本款'**
  String get addToThisStyleButton;

  /// No description provided for @editStyleTooltip.
  ///
  /// In zh, this message translates to:
  /// **'编辑货号与备注'**
  String get editStyleTooltip;

  /// No description provided for @deleteStyleTooltip.
  ///
  /// In zh, this message translates to:
  /// **'删除整款'**
  String get deleteStyleTooltip;

  /// No description provided for @editSkuTooltip.
  ///
  /// In zh, this message translates to:
  /// **'编辑颜色与码数'**
  String get editSkuTooltip;

  /// No description provided for @deleteSkuTooltip.
  ///
  /// In zh, this message translates to:
  /// **'删除规格'**
  String get deleteSkuTooltip;

  /// No description provided for @decrementQtyTooltip.
  ///
  /// In zh, this message translates to:
  /// **'减少 1 件'**
  String get decrementQtyTooltip;

  /// No description provided for @incrementQtyTooltip.
  ///
  /// In zh, this message translates to:
  /// **'增加 1 件'**
  String get incrementQtyTooltip;

  /// No description provided for @zeroStockBadge.
  ///
  /// In zh, this message translates to:
  /// **'0 库存'**
  String get zeroStockBadge;

  /// No description provided for @registerDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'登记库存'**
  String get registerDialogTitle;

  /// No description provided for @targetWarehouseLabel.
  ///
  /// In zh, this message translates to:
  /// **'目标仓库'**
  String get targetWarehouseLabel;

  /// No description provided for @itemCodeLabel.
  ///
  /// In zh, this message translates to:
  /// **'货号'**
  String get itemCodeLabel;

  /// No description provided for @itemCodeHint.
  ///
  /// In zh, this message translates to:
  /// **'如：6112'**
  String get itemCodeHint;

  /// No description provided for @colorLabel.
  ///
  /// In zh, this message translates to:
  /// **'颜色'**
  String get colorLabel;

  /// No description provided for @colorHint.
  ///
  /// In zh, this message translates to:
  /// **'如：黑色'**
  String get colorHint;

  /// No description provided for @sizeLabel.
  ///
  /// In zh, this message translates to:
  /// **'码数'**
  String get sizeLabel;

  /// No description provided for @sizeHint.
  ///
  /// In zh, this message translates to:
  /// **'如：M / XL'**
  String get sizeHint;

  /// No description provided for @quantityLabel.
  ///
  /// In zh, this message translates to:
  /// **'数量'**
  String get quantityLabel;

  /// No description provided for @noteLabel.
  ///
  /// In zh, this message translates to:
  /// **'备注（可选）'**
  String get noteLabel;

  /// No description provided for @noteHint.
  ///
  /// In zh, this message translates to:
  /// **'如：档口名 / 供应商'**
  String get noteHint;

  /// No description provided for @saveAndContinueButton.
  ///
  /// In zh, this message translates to:
  /// **'保存并继续记本款'**
  String get saveAndContinueButton;

  /// No description provided for @saveAndReturnButton.
  ///
  /// In zh, this message translates to:
  /// **'保存并返回'**
  String get saveAndReturnButton;

  /// No description provided for @cancelButton.
  ///
  /// In zh, this message translates to:
  /// **'取消'**
  String get cancelButton;

  /// No description provided for @confirmButton.
  ///
  /// In zh, this message translates to:
  /// **'确定'**
  String get confirmButton;

  /// No description provided for @saveButton.
  ///
  /// In zh, this message translates to:
  /// **'保存'**
  String get saveButton;

  /// No description provided for @deleteButton.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get deleteButton;

  /// No description provided for @mergedQuantitySnack.
  ///
  /// In zh, this message translates to:
  /// **'已合并累加至 {count} 件'**
  String mergedQuantitySnack(int count);

  /// No description provided for @savedContinueSnack.
  ///
  /// In zh, this message translates to:
  /// **'已保存'**
  String get savedContinueSnack;

  /// No description provided for @savedStockSnack.
  ///
  /// In zh, this message translates to:
  /// **'已登记库存'**
  String get savedStockSnack;

  /// No description provided for @editStyleDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'编辑货号'**
  String get editStyleDialogTitle;

  /// No description provided for @editSkuDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'编辑规格'**
  String get editSkuDialogTitle;

  /// No description provided for @deleteStyleDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'确认删除整款？'**
  String get deleteStyleDialogTitle;

  /// No description provided for @deleteStyleDialogMessage.
  ///
  /// In zh, this message translates to:
  /// **'将从当前仓库删除货号「{itemCode}」及其下全部规格。'**
  String deleteStyleDialogMessage(String itemCode);

  /// No description provided for @deleteSkuDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'确认删除规格？'**
  String get deleteSkuDialogTitle;

  /// No description provided for @deleteSkuDialogMessage.
  ///
  /// In zh, this message translates to:
  /// **'将从货号「{itemCode}」下删除「{color} · {size}」。'**
  String deleteSkuDialogMessage(String itemCode, String color, String size);

  /// No description provided for @settingsDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'仓库与本机设置'**
  String get settingsDialogTitle;

  /// No description provided for @defaultWarehouseBadge.
  ///
  /// In zh, this message translates to:
  /// **'默认'**
  String get defaultWarehouseBadge;

  /// No description provided for @setAsDefaultButton.
  ///
  /// In zh, this message translates to:
  /// **'设为默认'**
  String get setAsDefaultButton;

  /// No description provided for @renameWarehouseTooltip.
  ///
  /// In zh, this message translates to:
  /// **'重命名仓库'**
  String get renameWarehouseTooltip;

  /// No description provided for @renameWarehouseDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'重命名仓库'**
  String get renameWarehouseDialogTitle;

  /// No description provided for @addWarehouseButton.
  ///
  /// In zh, this message translates to:
  /// **'新增仓库'**
  String get addWarehouseButton;

  /// No description provided for @addWarehouseDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'新增仓库'**
  String get addWarehouseDialogTitle;

  /// No description provided for @addWarehouseNameHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：广州十三行仓'**
  String get addWarehouseNameHint;

  /// No description provided for @warehouseCreatedSnack.
  ///
  /// In zh, this message translates to:
  /// **'已新增仓库「{warehouseName}」'**
  String warehouseCreatedSnack(String warehouseName);

  /// No description provided for @deleteWarehouseTooltip.
  ///
  /// In zh, this message translates to:
  /// **'删除仓库'**
  String get deleteWarehouseTooltip;

  /// No description provided for @deleteWarehouseDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'确认删除仓库？'**
  String get deleteWarehouseDialogTitle;

  /// No description provided for @deleteWarehouseNonEmptyMessage.
  ///
  /// In zh, this message translates to:
  /// **'将删除仓库「{warehouseName}」及其下 {styleCount} 个货号（共 {totalQuantity} 件）。'**
  String deleteWarehouseNonEmptyMessage(
    String warehouseName,
    int styleCount,
    int totalQuantity,
  );

  /// No description provided for @deleteWarehouseEmptyMessage.
  ///
  /// In zh, this message translates to:
  /// **'将删除空仓库「{warehouseName}」。'**
  String deleteWarehouseEmptyMessage(String warehouseName);

  /// No description provided for @warehouseDeletedSnack.
  ///
  /// In zh, this message translates to:
  /// **'已删除仓库「{warehouseName}」'**
  String warehouseDeletedSnack(String warehouseName);

  /// No description provided for @warehouseNameLabel.
  ///
  /// In zh, this message translates to:
  /// **'仓库名称'**
  String get warehouseNameLabel;

  /// No description provided for @deviceIdLabel.
  ///
  /// In zh, this message translates to:
  /// **'本机设备 ID'**
  String get deviceIdLabel;

  /// No description provided for @storageModeLabel.
  ///
  /// In zh, this message translates to:
  /// **'存储模式'**
  String get storageModeLabel;

  /// No description provided for @featureComingSoonExport.
  ///
  /// In zh, this message translates to:
  /// **'导出 Excel 功能将在后续版本接入。'**
  String get featureComingSoonExport;

  /// No description provided for @featureComingSoonLanSync.
  ///
  /// In zh, this message translates to:
  /// **'局域网同步功能将在后续版本接入。'**
  String get featureComingSoonLanSync;

  /// No description provided for @featureComingSoonBackupRestore.
  ///
  /// In zh, this message translates to:
  /// **'备份与恢复功能将在后续版本接入。'**
  String get featureComingSoonBackupRestore;

  /// No description provided for @switchWarehouseTitle.
  ///
  /// In zh, this message translates to:
  /// **'切换仓库'**
  String get switchWarehouseTitle;

  /// No description provided for @warehouseSwitcherTooltip.
  ///
  /// In zh, this message translates to:
  /// **'切换当前仓库'**
  String get warehouseSwitcherTooltip;

  /// No description provided for @moreActionsTooltip.
  ///
  /// In zh, this message translates to:
  /// **'更多操作'**
  String get moreActionsTooltip;

  /// No description provided for @styleActionsTooltip.
  ///
  /// In zh, this message translates to:
  /// **'款式操作'**
  String get styleActionsTooltip;

  /// No description provided for @warehouseSectionTitle.
  ///
  /// In zh, this message translates to:
  /// **'仓库管理'**
  String get warehouseSectionTitle;

  /// No description provided for @backupRestoreSectionTitle.
  ///
  /// In zh, this message translates to:
  /// **'备份与恢复'**
  String get backupRestoreSectionTitle;

  /// No description provided for @aboutSectionTitle.
  ///
  /// In zh, this message translates to:
  /// **'关于'**
  String get aboutSectionTitle;

  /// No description provided for @invalidQuantityError.
  ///
  /// In zh, this message translates to:
  /// **'请输入大于等于 0 的整数'**
  String get invalidQuantityError;

  /// No description provided for @bootstrapErrorUnsupportedPlatform.
  ///
  /// In zh, this message translates to:
  /// **'当前操作系统不受支持，仅支持 Windows、Android 与 iOS。'**
  String get bootstrapErrorUnsupportedPlatform;

  /// No description provided for @bootstrapErrorPortableDirCreateFailed.
  ///
  /// In zh, this message translates to:
  /// **'便携模式数据目录无法创建（{path}）：{detail}。请检查目录写入权限。'**
  String bootstrapErrorPortableDirCreateFailed(String path, String detail);

  /// No description provided for @bootstrapErrorPortableDirNotWritable.
  ///
  /// In zh, this message translates to:
  /// **'便携模式数据目录不可写（{path}）。请将程序放到有写入权限的目录后重试。'**
  String bootstrapErrorPortableDirNotWritable(String path);

  /// No description provided for @bootstrapErrorLocalAppDataUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'无法获取 Windows 本地应用数据目录（%LOCALAPPDATA%）。'**
  String get bootstrapErrorLocalAppDataUnavailable;

  /// No description provided for @bootstrapErrorAndroidStorageUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'无法获取 Android 应用私有存储目录。'**
  String get bootstrapErrorAndroidStorageUnavailable;

  /// No description provided for @bootstrapErrorIosStorageUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'无法获取 iOS 应用私有存储目录。'**
  String get bootstrapErrorIosStorageUnavailable;

  /// No description provided for @bootstrapErrorLayoutDirInitFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法初始化数据目录（{path}）：{detail}'**
  String bootstrapErrorLayoutDirInitFailed(String path, String detail);

  /// No description provided for @inventoryErrorItemCodeRequired.
  ///
  /// In zh, this message translates to:
  /// **'货号不能为空'**
  String get inventoryErrorItemCodeRequired;

  /// No description provided for @inventoryErrorColorRequired.
  ///
  /// In zh, this message translates to:
  /// **'颜色不能为空'**
  String get inventoryErrorColorRequired;

  /// No description provided for @inventoryErrorSizeRequired.
  ///
  /// In zh, this message translates to:
  /// **'码数不能为空'**
  String get inventoryErrorSizeRequired;

  /// No description provided for @inventoryErrorNegativeQuantity.
  ///
  /// In zh, this message translates to:
  /// **'数量不能小于 0'**
  String get inventoryErrorNegativeQuantity;

  /// No description provided for @inventoryErrorWarehouseNameRequired.
  ///
  /// In zh, this message translates to:
  /// **'仓库名称不能为空'**
  String get inventoryErrorWarehouseNameRequired;

  /// No description provided for @inventoryErrorWarehouseNotFound.
  ///
  /// In zh, this message translates to:
  /// **'指定的仓库不存在'**
  String get inventoryErrorWarehouseNotFound;

  /// No description provided for @inventoryErrorDefaultWarehouseNotFound.
  ///
  /// In zh, this message translates to:
  /// **'未找到默认仓库'**
  String get inventoryErrorDefaultWarehouseNotFound;

  /// No description provided for @inventoryErrorStyleNotFound.
  ///
  /// In zh, this message translates to:
  /// **'指定的货号不存在或已删除'**
  String get inventoryErrorStyleNotFound;

  /// No description provided for @inventoryErrorSkuNotFound.
  ///
  /// In zh, this message translates to:
  /// **'指定的规格不存在或已删除'**
  String get inventoryErrorSkuNotFound;

  /// No description provided for @inventoryErrorSkuParentStyleNotFound.
  ///
  /// In zh, this message translates to:
  /// **'该规格所属的货号不存在或已删除'**
  String get inventoryErrorSkuParentStyleNotFound;

  /// No description provided for @inventoryErrorStyleDeletedConflict.
  ///
  /// In zh, this message translates to:
  /// **'当前仓库曾删除过货号「{itemCode}」，无法直接改名冲突，请更换货号或重新登记恢复'**
  String inventoryErrorStyleDeletedConflict(String itemCode);

  /// No description provided for @inventoryErrorStyleAlreadyExists.
  ///
  /// In zh, this message translates to:
  /// **'当前仓库已存在货号「{itemCode}」，无法重复命名'**
  String inventoryErrorStyleAlreadyExists(String itemCode);

  /// No description provided for @inventoryErrorSkuDeletedConflict.
  ///
  /// In zh, this message translates to:
  /// **'该货号下曾删除过「{color} / {size}」规格，无法直接改名冲突，请更换名称或重新登记恢复'**
  String inventoryErrorSkuDeletedConflict(String color, String size);

  /// No description provided for @inventoryErrorSkuAlreadyExists.
  ///
  /// In zh, this message translates to:
  /// **'该货号下已存在「{color} / {size}」规格，无法重复命名'**
  String inventoryErrorSkuAlreadyExists(String color, String size);

  /// No description provided for @inventoryErrorWarehouseNameConflict.
  ///
  /// In zh, this message translates to:
  /// **'已存在同名仓库「{warehouseName}」'**
  String inventoryErrorWarehouseNameConflict(String warehouseName);

  /// No description provided for @inventoryErrorCannotDeleteLastWarehouse.
  ///
  /// In zh, this message translates to:
  /// **'至少需要保留 1 个仓库，无法删除最后一个仓库'**
  String get inventoryErrorCannotDeleteLastWarehouse;

  /// No description provided for @lanSyncPageTitle.
  ///
  /// In zh, this message translates to:
  /// **'局域网同步'**
  String get lanSyncPageTitle;

  /// No description provided for @lanSyncTabConnect.
  ///
  /// In zh, this message translates to:
  /// **'连接另一端'**
  String get lanSyncTabConnect;

  /// No description provided for @lanSyncTabHost.
  ///
  /// In zh, this message translates to:
  /// **'作为被连接端'**
  String get lanSyncTabHost;

  /// No description provided for @lanSyncRememberedPeerTitle.
  ///
  /// In zh, this message translates to:
  /// **'已配对设备'**
  String get lanSyncRememberedPeerTitle;

  /// No description provided for @lanSyncOneTapSyncButton.
  ///
  /// In zh, this message translates to:
  /// **'一键同步 {deviceName}'**
  String lanSyncOneTapSyncButton(String deviceName);

  /// No description provided for @lanSyncLastAddressLabel.
  ///
  /// In zh, this message translates to:
  /// **'上次地址：{host}:{port}'**
  String lanSyncLastAddressLabel(String host, int port);

  /// No description provided for @lanSyncScanQrButton.
  ///
  /// In zh, this message translates to:
  /// **'扫码同步'**
  String get lanSyncScanQrButton;

  /// No description provided for @lanSyncManualSectionTitle.
  ///
  /// In zh, this message translates to:
  /// **'手动输入连接信息'**
  String get lanSyncManualSectionTitle;

  /// No description provided for @lanSyncHostLabel.
  ///
  /// In zh, this message translates to:
  /// **'对方局域网 IP'**
  String get lanSyncHostLabel;

  /// No description provided for @lanSyncHostHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：192.168.1.10'**
  String get lanSyncHostHint;

  /// No description provided for @lanSyncPortLabel.
  ///
  /// In zh, this message translates to:
  /// **'端口'**
  String get lanSyncPortLabel;

  /// No description provided for @lanSyncPortHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：45890'**
  String get lanSyncPortHint;

  /// No description provided for @lanSyncPairCodeLabel.
  ///
  /// In zh, this message translates to:
  /// **'6 位配对码'**
  String get lanSyncPairCodeLabel;

  /// No description provided for @lanSyncPairCodeHint.
  ///
  /// In zh, this message translates to:
  /// **'6 位数字'**
  String get lanSyncPairCodeHint;

  /// No description provided for @lanSyncStartSyncButton.
  ///
  /// In zh, this message translates to:
  /// **'开始同步'**
  String get lanSyncStartSyncButton;

  /// No description provided for @lanSyncSyncingLabel.
  ///
  /// In zh, this message translates to:
  /// **'正在同步…'**
  String get lanSyncSyncingLabel;

  /// No description provided for @lanSyncForgetPeerTooltip.
  ///
  /// In zh, this message translates to:
  /// **'移除已记住设备'**
  String get lanSyncForgetPeerTooltip;

  /// No description provided for @lanSyncHostIdleHint.
  ///
  /// In zh, this message translates to:
  /// **'开启后，另一端可扫码或手动输入同步'**
  String get lanSyncHostIdleHint;

  /// No description provided for @lanSyncStartHostButton.
  ///
  /// In zh, this message translates to:
  /// **'开启本机同步服务'**
  String get lanSyncStartHostButton;

  /// No description provided for @lanSyncStopHostButton.
  ///
  /// In zh, this message translates to:
  /// **'停止服务'**
  String get lanSyncStopHostButton;

  /// No description provided for @lanSyncRefreshPairCodeButton.
  ///
  /// In zh, this message translates to:
  /// **'刷新配对码'**
  String get lanSyncRefreshPairCodeButton;

  /// No description provided for @lanSyncHostRunningBadge.
  ///
  /// In zh, this message translates to:
  /// **'同步服务已开启'**
  String get lanSyncHostRunningBadge;

  /// No description provided for @lanSyncHostBackgroundRunningBadge.
  ///
  /// In zh, this message translates to:
  /// **'后台运行中（关闭此页保持开启）'**
  String get lanSyncHostBackgroundRunningBadge;

  /// No description provided for @lanSyncQrCaption.
  ///
  /// In zh, this message translates to:
  /// **'扫码同步'**
  String get lanSyncQrCaption;

  /// No description provided for @lanSyncManualFallbackTitle.
  ///
  /// In zh, this message translates to:
  /// **'手动输入信息'**
  String get lanSyncManualFallbackTitle;

  /// No description provided for @lanSyncDeviceNameLabel.
  ///
  /// In zh, this message translates to:
  /// **'本机名称'**
  String get lanSyncDeviceNameLabel;

  /// No description provided for @lanSyncWaitingForPeerHint.
  ///
  /// In zh, this message translates to:
  /// **'等待另一端连接…'**
  String get lanSyncWaitingForPeerHint;

  /// No description provided for @lanSyncCompletedSnack.
  ///
  /// In zh, this message translates to:
  /// **'同步完成：发送 {sentCount} 条，接收 {receivedCount} 条'**
  String lanSyncCompletedSnack(int sentCount, int receivedCount);

  /// No description provided for @lanSyncQrScanTitle.
  ///
  /// In zh, this message translates to:
  /// **'扫描同步二维码'**
  String get lanSyncQrScanTitle;

  /// No description provided for @lanSyncQrScanHint.
  ///
  /// In zh, this message translates to:
  /// **'将另一端屏幕上的同步二维码置于框内'**
  String get lanSyncQrScanHint;

  /// No description provided for @lanSyncQrScanCameraDenied.
  ///
  /// In zh, this message translates to:
  /// **'无法打开相机（可能未授予相机权限），可返回使用手动输入配对。'**
  String get lanSyncQrScanCameraDenied;

  /// No description provided for @lanSyncBackToManualButton.
  ///
  /// In zh, this message translates to:
  /// **'改用手动输入'**
  String get lanSyncBackToManualButton;

  /// No description provided for @lanSyncErrorInvalidQr.
  ///
  /// In zh, this message translates to:
  /// **'二维码内容无效，请扫描本应用生成的局域网同步二维码。'**
  String get lanSyncErrorInvalidQr;

  /// No description provided for @lanSyncErrorInvalidHostOrPort.
  ///
  /// In zh, this message translates to:
  /// **'请输入有效的局域网 IP 地址与端口号（1–65535）。'**
  String get lanSyncErrorInvalidHostOrPort;

  /// No description provided for @lanSyncErrorInvalidPairCode.
  ///
  /// In zh, this message translates to:
  /// **'请输入 6 位数字配对码。'**
  String get lanSyncErrorInvalidPairCode;

  /// No description provided for @lanSyncErrorNonPrivateNetwork.
  ///
  /// In zh, this message translates to:
  /// **'安全限制：仅允许同一局域网（私网）或本机回环地址连接，已拒绝公网地址。'**
  String get lanSyncErrorNonPrivateNetwork;

  /// No description provided for @lanSyncErrorUnauthorized.
  ///
  /// In zh, this message translates to:
  /// **'配对码错误或配对令牌已过期，请核对 6 位配对码或重新配对。'**
  String get lanSyncErrorUnauthorized;

  /// No description provided for @lanSyncErrorSchemaMismatch.
  ///
  /// In zh, this message translates to:
  /// **'两端数据结构版本不一致（本地 v{localVersion}，对方 v{remoteVersion}），请先升级低版本端后再同步。'**
  String lanSyncErrorSchemaMismatch(int localVersion, int remoteVersion);

  /// No description provided for @lanSyncErrorServerUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'无法连接，请确认在同一 Wi-Fi 且对方已开启服务，或重新扫码配对'**
  String get lanSyncErrorServerUnavailable;

  /// No description provided for @lanSyncErrorProtocol.
  ///
  /// In zh, this message translates to:
  /// **'同步通信异常，请重试或重新配对。'**
  String get lanSyncErrorProtocol;

  /// No description provided for @lanSyncErrorLocalNetworkUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'未检测到可用的局域网 IPv4 地址，请检查是否已连接 Wi-Fi 或局域网。'**
  String get lanSyncErrorLocalNetworkUnavailable;

  /// No description provided for @lanSyncErrorRestoreConflictGuard.
  ///
  /// In zh, this message translates to:
  /// **'检测到备份恢复，自动同步已暂停，请先处理同步冲突。'**
  String get lanSyncErrorRestoreConflictGuard;

  /// No description provided for @lanSyncRestoreGuardBannerMessage.
  ///
  /// In zh, this message translates to:
  /// **'检测到备份恢复，自动同步已暂停'**
  String get lanSyncRestoreGuardBannerMessage;

  /// No description provided for @lanSyncRestoreGuardBannerAction.
  ///
  /// In zh, this message translates to:
  /// **'立即处理'**
  String get lanSyncRestoreGuardBannerAction;

  /// No description provided for @lanSyncRestoreConflictDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'检测到备份恢复冲突'**
  String get lanSyncRestoreConflictDialogTitle;

  /// No description provided for @lanSyncRestoreConflictHostBody.
  ///
  /// In zh, this message translates to:
  /// **'已配对的电脑「{deviceName}」刚执行过备份恢复，为防止旧数据被自动同步静默覆盖，已暂停自动同步。请选择后续处理方式：'**
  String lanSyncRestoreConflictHostBody(String deviceName);

  /// No description provided for @lanSyncRestoreConflictLocalBody.
  ///
  /// In zh, this message translates to:
  /// **'本机刚执行过备份恢复，为防止手机数据与电脑静默双向合并，已暂停自动同步。请选择后续处理方式：'**
  String get lanSyncRestoreConflictLocalBody;

  /// No description provided for @lanSyncRestoreConflictMergeButton.
  ///
  /// In zh, this message translates to:
  /// **'常规双向合并（保留手机新增记录）'**
  String get lanSyncRestoreConflictMergeButton;

  /// No description provided for @lanSyncRestoreConflictOverwriteButton.
  ///
  /// In zh, this message translates to:
  /// **'以电脑数据覆盖手机'**
  String get lanSyncRestoreConflictOverwriteButton;

  /// No description provided for @lanSyncRestoreConflictManualGuideTitle.
  ///
  /// In zh, this message translates to:
  /// **'需要以电脑数据覆盖手机？'**
  String get lanSyncRestoreConflictManualGuideTitle;

  /// No description provided for @lanSyncRestoreConflictManualGuideBody.
  ///
  /// In zh, this message translates to:
  /// **'请在电脑端「设置 → 备份与恢复」导出最新 .jmbak 备份文件发送到手机，再在手机端「设置 → 备份与恢复」导入恢复。'**
  String get lanSyncRestoreConflictManualGuideBody;

  /// No description provided for @lanSyncRestoreConflictOpenBackupButton.
  ///
  /// In zh, this message translates to:
  /// **'前往备份与恢复'**
  String get lanSyncRestoreConflictOpenBackupButton;

  /// No description provided for @lanSyncRestoreConflictLaterButton.
  ///
  /// In zh, this message translates to:
  /// **'稍后处理'**
  String get lanSyncRestoreConflictLaterButton;

  /// No description provided for @lanSyncRestoreConflictMergingLabel.
  ///
  /// In zh, this message translates to:
  /// **'正在执行双向合并…'**
  String get lanSyncRestoreConflictMergingLabel;

  /// No description provided for @lanSyncRestoreConflictOverwritingLabel.
  ///
  /// In zh, this message translates to:
  /// **'正在下载并覆盖本机数据…'**
  String get lanSyncRestoreConflictOverwritingLabel;

  /// No description provided for @lanSyncRestoreConflictOverwriteSuccessSnack.
  ///
  /// In zh, this message translates to:
  /// **'已以电脑数据覆盖手机库存'**
  String get lanSyncRestoreConflictOverwriteSuccessSnack;

  /// No description provided for @lanSyncDefaultAndroidDeviceName.
  ///
  /// In zh, this message translates to:
  /// **'Android 手机'**
  String get lanSyncDefaultAndroidDeviceName;

  /// No description provided for @lanSyncDefaultIosDeviceName.
  ///
  /// In zh, this message translates to:
  /// **'iPhone'**
  String get lanSyncDefaultIosDeviceName;

  /// No description provided for @lanSyncDefaultWindowsDeviceName.
  ///
  /// In zh, this message translates to:
  /// **'Windows 电脑'**
  String get lanSyncDefaultWindowsDeviceName;

  /// No description provided for @exportDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'导出 Excel 库存明细表'**
  String get exportDialogTitle;

  /// No description provided for @exportScopeCurrentWarehouse.
  ///
  /// In zh, this message translates to:
  /// **'当前仓库（{warehouseName}）'**
  String exportScopeCurrentWarehouse(String warehouseName);

  /// No description provided for @exportScopeCurrentWarehouseSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'共 {skuCount} 条规格'**
  String exportScopeCurrentWarehouseSubtitle(int skuCount);

  /// No description provided for @exportScopeAllWarehouses.
  ///
  /// In zh, this message translates to:
  /// **'全部 {warehouseCount} 个仓库'**
  String exportScopeAllWarehouses(int warehouseCount);

  /// No description provided for @exportScopeAllWarehousesSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'按仓库分表 · 共 {skuCount} 条规格'**
  String exportScopeAllWarehousesSubtitle(int skuCount);

  /// No description provided for @exportNoDataHint.
  ///
  /// In zh, this message translates to:
  /// **'当前条件下无可导出数据'**
  String get exportNoDataHint;

  /// No description provided for @exportConfirmButton.
  ///
  /// In zh, this message translates to:
  /// **'确认导出'**
  String get exportConfirmButton;

  /// No description provided for @exportingLabel.
  ///
  /// In zh, this message translates to:
  /// **'正在导出…'**
  String get exportingLabel;

  /// No description provided for @exportSaveDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'导出库存明细表（.xlsx）'**
  String get exportSaveDialogTitle;

  /// No description provided for @exportShareSubject.
  ///
  /// In zh, this message translates to:
  /// **'久米库存明细表'**
  String get exportShareSubject;

  /// No description provided for @exportSuccessWindowsSnack.
  ///
  /// In zh, this message translates to:
  /// **'已保存：{fileName}'**
  String exportSuccessWindowsSnack(String fileName);

  /// No description provided for @exportSuccessAndroidSnack.
  ///
  /// In zh, this message translates to:
  /// **'已生成导出文件：{fileName}'**
  String exportSuccessAndroidSnack(String fileName);

  /// No description provided for @exportOpenFileAction.
  ///
  /// In zh, this message translates to:
  /// **'打开文件'**
  String get exportOpenFileAction;

  /// No description provided for @exportOpenFolderAction.
  ///
  /// In zh, this message translates to:
  /// **'打开所在文件夹'**
  String get exportOpenFolderAction;

  /// No description provided for @exportOpenLocallyAction.
  ///
  /// In zh, this message translates to:
  /// **'用本机应用打开'**
  String get exportOpenLocallyAction;

  /// No description provided for @exportErrorNoData.
  ///
  /// In zh, this message translates to:
  /// **'当前条件下无可导出数据'**
  String get exportErrorNoData;

  /// No description provided for @exportErrorWarehouseNotFound.
  ///
  /// In zh, this message translates to:
  /// **'未找到目标仓库，请刷新后重试。'**
  String get exportErrorWarehouseNotFound;

  /// No description provided for @exportErrorEncodeFailed.
  ///
  /// In zh, this message translates to:
  /// **'生成 Excel 文件失败，请重试。'**
  String get exportErrorEncodeFailed;

  /// No description provided for @exportErrorCacheDirUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'无法访问应用导出缓存目录。'**
  String get exportErrorCacheDirUnavailable;

  /// No description provided for @exportErrorOpenFileFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法使用本机应用打开该文件，请确认已安装表格查看软件。'**
  String get exportErrorOpenFileFailed;

  /// No description provided for @exportErrorOpenFolderFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法打开文件所在文件夹。'**
  String get exportErrorOpenFolderFailed;

  /// No description provided for @exportErrorShareFailed.
  ///
  /// In zh, this message translates to:
  /// **'调起系统分享失败，您仍可尝试用本机应用打开。'**
  String get exportErrorShareFailed;

  /// No description provided for @backupPageTitle.
  ///
  /// In zh, this message translates to:
  /// **'备份与恢复'**
  String get backupPageTitle;

  /// No description provided for @backupManualSectionTitle.
  ///
  /// In zh, this message translates to:
  /// **'手动备份与外部恢复'**
  String get backupManualSectionTitle;

  /// No description provided for @backupNowButton.
  ///
  /// In zh, this message translates to:
  /// **'立即导出备份 (.jmbak)'**
  String get backupNowButton;

  /// No description provided for @backupSaveToFolderButton.
  ///
  /// In zh, this message translates to:
  /// **'保存到本机文件夹'**
  String get backupSaveToFolderButton;

  /// No description provided for @backupRestoreExternalButton.
  ///
  /// In zh, this message translates to:
  /// **'从外部 .jmbak 文件恢复'**
  String get backupRestoreExternalButton;

  /// No description provided for @backupSaveDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'保存库存备份文件 (.jmbak)'**
  String get backupSaveDialogTitle;

  /// No description provided for @backupPickDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'选择要恢复的 .jmbak 备份文件'**
  String get backupPickDialogTitle;

  /// No description provided for @backupShareSubject.
  ///
  /// In zh, this message translates to:
  /// **'JiuMi库存本备份文件'**
  String get backupShareSubject;

  /// No description provided for @backupCreatingLabel.
  ///
  /// In zh, this message translates to:
  /// **'正在生成备份…'**
  String get backupCreatingLabel;

  /// No description provided for @backupValidatingLabel.
  ///
  /// In zh, this message translates to:
  /// **'正在校验备份文件…'**
  String get backupValidatingLabel;

  /// No description provided for @backupRestoringTitle.
  ///
  /// In zh, this message translates to:
  /// **'正在恢复库存数据…'**
  String get backupRestoringTitle;

  /// No description provided for @backupRestoringSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'请勿关闭应用，正在恢复数据…'**
  String get backupRestoringSubtitle;

  /// No description provided for @backupSuccessWindowsSnack.
  ///
  /// In zh, this message translates to:
  /// **'已导出备份：{fileName}'**
  String backupSuccessWindowsSnack(String fileName);

  /// No description provided for @backupSuccessAndroidSnack.
  ///
  /// In zh, this message translates to:
  /// **'已生成备份：{fileName}'**
  String backupSuccessAndroidSnack(String fileName);

  /// No description provided for @backupOpenFolderAction.
  ///
  /// In zh, this message translates to:
  /// **'打开所在文件夹'**
  String get backupOpenFolderAction;

  /// No description provided for @backupSnapshotsSectionTitle.
  ///
  /// In zh, this message translates to:
  /// **'本机快照（自动 / 恢复前保护）'**
  String get backupSnapshotsSectionTitle;

  /// No description provided for @backupSnapshotsRetentionHint.
  ///
  /// In zh, this message translates to:
  /// **'自动保留近 7 份日常快照与 3 份恢复前快照'**
  String get backupSnapshotsRetentionHint;

  /// No description provided for @backupSnapshotsEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无本机快照'**
  String get backupSnapshotsEmpty;

  /// No description provided for @backupSnapshotKindAuto.
  ///
  /// In zh, this message translates to:
  /// **'自动快照'**
  String get backupSnapshotKindAuto;

  /// No description provided for @backupSnapshotKindPreRestore.
  ///
  /// In zh, this message translates to:
  /// **'恢复前保护'**
  String get backupSnapshotKindPreRestore;

  /// No description provided for @backupSnapshotCountsSummary.
  ///
  /// In zh, this message translates to:
  /// **'{styleCount} 款式 · {skuCount} 规格 · {movementCount} 条库存变动记录'**
  String backupSnapshotCountsSummary(
    int styleCount,
    int skuCount,
    int movementCount,
  );

  /// No description provided for @backupSnapshotRestoreButton.
  ///
  /// In zh, this message translates to:
  /// **'还原'**
  String get backupSnapshotRestoreButton;

  /// No description provided for @backupSnapshotExportButton.
  ///
  /// In zh, this message translates to:
  /// **'导出'**
  String get backupSnapshotExportButton;

  /// No description provided for @backupSnapshotShareButton.
  ///
  /// In zh, this message translates to:
  /// **'分享'**
  String get backupSnapshotShareButton;

  /// No description provided for @backupCompareDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'确认覆盖恢复备份'**
  String get backupCompareDialogTitle;

  /// No description provided for @backupCompareDialogWarning.
  ///
  /// In zh, this message translates to:
  /// **'恢复将用备份覆盖本机全部仓库与库存数据。'**
  String get backupCompareDialogWarning;

  /// No description provided for @backupCompareCurrentHeading.
  ///
  /// In zh, this message translates to:
  /// **'当前本机数据'**
  String get backupCompareCurrentHeading;

  /// No description provided for @backupCompareBackupHeading.
  ///
  /// In zh, this message translates to:
  /// **'待恢复备份数据'**
  String get backupCompareBackupHeading;

  /// No description provided for @backupCompareTimeLabel.
  ///
  /// In zh, this message translates to:
  /// **'备份时间'**
  String get backupCompareTimeLabel;

  /// No description provided for @backupCompareAppVersionLabel.
  ///
  /// In zh, this message translates to:
  /// **'软件版本'**
  String get backupCompareAppVersionLabel;

  /// No description provided for @backupCompareStylesLabel.
  ///
  /// In zh, this message translates to:
  /// **'款式数'**
  String get backupCompareStylesLabel;

  /// No description provided for @backupCompareSkusLabel.
  ///
  /// In zh, this message translates to:
  /// **'规格数'**
  String get backupCompareSkusLabel;

  /// No description provided for @backupCompareMovementsLabel.
  ///
  /// In zh, this message translates to:
  /// **'库存变动记录'**
  String get backupCompareMovementsLabel;

  /// No description provided for @backupCompareConfirmCheckbox.
  ///
  /// In zh, this message translates to:
  /// **'我已核对差异，确认覆盖本机库存数据'**
  String get backupCompareConfirmCheckbox;

  /// No description provided for @backupCompareConfirmButton.
  ///
  /// In zh, this message translates to:
  /// **'确认覆盖恢复'**
  String get backupCompareConfirmButton;

  /// No description provided for @backupRestoreSuccessSnack.
  ///
  /// In zh, this message translates to:
  /// **'已恢复备份数据'**
  String get backupRestoreSuccessSnack;

  /// No description provided for @backupErrorInvalidZip.
  ///
  /// In zh, this message translates to:
  /// **'所选文件不是有效的 .jmbak 备份压缩包，请检查文件是否完整。'**
  String get backupErrorInvalidZip;

  /// No description provided for @backupErrorMissingManifest.
  ///
  /// In zh, this message translates to:
  /// **'备份文件缺少有效的 manifest.json 清单信息，无法恢复。'**
  String get backupErrorMissingManifest;

  /// No description provided for @backupErrorEncryptedUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'当前版本暂不支持恢复加密的 .jmbak 备份文件。'**
  String get backupErrorEncryptedUnsupported;

  /// No description provided for @backupErrorAppIdMismatch.
  ///
  /// In zh, this message translates to:
  /// **'该备份文件不属于「JiuMi库存本」，已拒绝恢复。'**
  String get backupErrorAppIdMismatch;

  /// No description provided for @backupErrorMissingDatabase.
  ///
  /// In zh, this message translates to:
  /// **'备份文件中缺少 database.sqlite 数据库文件，无法恢复。'**
  String get backupErrorMissingDatabase;

  /// No description provided for @backupErrorChecksumMismatch.
  ///
  /// In zh, this message translates to:
  /// **'备份文件校验失败（SHA-256 不一致），文件可能已损坏或被篡改。'**
  String get backupErrorChecksumMismatch;

  /// No description provided for @backupErrorCorruptedDatabase.
  ///
  /// In zh, this message translates to:
  /// **'备份中的 SQLite 数据库已损坏（完整性校验未通过），已中止恢复。'**
  String get backupErrorCorruptedDatabase;

  /// No description provided for @backupErrorMissingSchema.
  ///
  /// In zh, this message translates to:
  /// **'备份数据库缺少核心数据表或只增不改触发器，无法安全恢复。'**
  String get backupErrorMissingSchema;

  /// No description provided for @backupErrorNewerSchema.
  ///
  /// In zh, this message translates to:
  /// **'该备份由更高版本软件生成（数据版本 v{backupVersion}，当前软件仅支持 v{appVersion}），请先升级软件后再恢复。'**
  String backupErrorNewerSchema(int backupVersion, int appVersion);

  /// No description provided for @backupErrorPreRestoreFailed.
  ///
  /// In zh, this message translates to:
  /// **'创建恢复前保护快照失败，为保障数据安全已中止恢复。'**
  String get backupErrorPreRestoreFailed;

  /// No description provided for @backupErrorRestoreRolledBack.
  ///
  /// In zh, this message translates to:
  /// **'恢复或数据迁移失败，已自动从恢复前保护快照完整还原原数据。'**
  String get backupErrorRestoreRolledBack;

  /// No description provided for @backupErrorRestoreRollbackFailed.
  ///
  /// In zh, this message translates to:
  /// **'恢复失败且自动还原也遇到异常，请从本机 backups/pre-restore 目录手动找回快照。'**
  String get backupErrorRestoreRollbackFailed;

  /// No description provided for @backupErrorCacheDirUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'无法访问应用备份缓存目录。'**
  String get backupErrorCacheDirUnavailable;

  /// No description provided for @backupErrorCreateFailed.
  ///
  /// In zh, this message translates to:
  /// **'生成备份文件失败，请重试。'**
  String get backupErrorCreateFailed;

  /// No description provided for @backupErrorDatabaseUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'当前数据库不可用，无法执行备份或恢复。'**
  String get backupErrorDatabaseUnavailable;

  /// No description provided for @migrationDowngradeTitle.
  ///
  /// In zh, this message translates to:
  /// **'无法使用旧版本打开数据'**
  String get migrationDowngradeTitle;

  /// No description provided for @migrationDowngradeHeadline.
  ///
  /// In zh, this message translates to:
  /// **'当前本机数据库来自更新版本的JiuMi库存本'**
  String get migrationDowngradeHeadline;

  /// No description provided for @migrationDowngradeDescription.
  ///
  /// In zh, this message translates to:
  /// **'检测到本机数据库结构版本为 v{dbVersion}，而当前客户端仅支持至 v{appVersion}。为防止数据损坏，应用已停止打开数据库且未对原文件做任何修改。'**
  String migrationDowngradeDescription(int dbVersion, int appVersion);

  /// No description provided for @migrationDowngradeGuidanceTitle.
  ///
  /// In zh, this message translates to:
  /// **'如何处理'**
  String get migrationDowngradeGuidanceTitle;

  /// No description provided for @migrationDowngradeGuidanceBodyWindows.
  ///
  /// In zh, this message translates to:
  /// **'请安装更新版本的JiuMi库存本（安装包或便携包）后再启动。请勿降级覆盖或手动删除本地数据库文件。'**
  String get migrationDowngradeGuidanceBodyWindows;

  /// No description provided for @migrationDowngradeGuidanceBodyAndroid.
  ///
  /// In zh, this message translates to:
  /// **'请安装更新版本的JiuMi库存本 APK 后再启动。请勿降级覆盖或手动删除本地数据库文件。'**
  String get migrationDowngradeGuidanceBodyAndroid;

  /// No description provided for @migrationDowngradeGuidanceBodyIos.
  ///
  /// In zh, this message translates to:
  /// **'请安装更新版本的JiuMi库存本 IPA 后再启动。请勿降级覆盖或手动删除本地数据库文件。'**
  String get migrationDowngradeGuidanceBodyIos;

  /// No description provided for @migrationRecoveryTitle.
  ///
  /// In zh, this message translates to:
  /// **'数据库升级失败'**
  String get migrationRecoveryTitle;

  /// No description provided for @migrationRecoveryHeadline.
  ///
  /// In zh, this message translates to:
  /// **'升级本机数据库时发生异常，已禁止继续写入'**
  String get migrationRecoveryHeadline;

  /// No description provided for @migrationRecoveryVersionSummary.
  ///
  /// In zh, this message translates to:
  /// **'升级路径：数据库结构 v{fromVersion} → v{toVersion}'**
  String migrationRecoveryVersionSummary(int fromVersion, int toVersion);

  /// No description provided for @migrationReasonSnapshotFailed.
  ///
  /// In zh, this message translates to:
  /// **'升级前创建保护快照失败，已中止迁移，原数据库未被修改。'**
  String get migrationReasonSnapshotFailed;

  /// No description provided for @migrationReasonExecutionFailed.
  ///
  /// In zh, this message translates to:
  /// **'执行数据库结构升级时发生错误，无法完成迁移。'**
  String get migrationReasonExecutionFailed;

  /// No description provided for @migrationReasonIntegrityFailed.
  ///
  /// In zh, this message translates to:
  /// **'升级完成后数据库完整性校验未通过，已判定本次迁移不可信。'**
  String get migrationReasonIntegrityFailed;

  /// No description provided for @migrationRollbackRestoredNotice.
  ///
  /// In zh, this message translates to:
  /// **'已自动从迁移前保护快照完整还原原数据库文件，您的历史库存数据安全无损。'**
  String get migrationRollbackRestoredNotice;

  /// No description provided for @migrationRollbackFailedNotice.
  ///
  /// In zh, this message translates to:
  /// **'自动还原原数据库时遇到异常，请务必先导出下方迁移前 .jmbak 快照妥善保存，再联系排查。'**
  String get migrationRollbackFailedNotice;

  /// No description provided for @migrationSnapshotAbortedGuidanceBody.
  ///
  /// In zh, this message translates to:
  /// **'1. 请检查本机磁盘剩余空间与数据目录写入权限；\n2. 退出当前程序后可重新启动重试，或重新安装此前使用的旧版本JiuMi库存本继续使用原数据库。'**
  String get migrationSnapshotAbortedGuidanceBody;

  /// No description provided for @migrationExportSnapshotButton.
  ///
  /// In zh, this message translates to:
  /// **'一键导出迁移前快照 (.jmbak)'**
  String get migrationExportSnapshotButton;

  /// No description provided for @migrationExportSnapshotDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'导出迁移前保护快照 (.jmbak)'**
  String get migrationExportSnapshotDialogTitle;

  /// No description provided for @migrationExportSnapshotShareSubject.
  ///
  /// In zh, this message translates to:
  /// **'JiuMi库存本迁移前保护快照'**
  String get migrationExportSnapshotShareSubject;

  /// No description provided for @migrationExportSnapshotSuccessWindows.
  ///
  /// In zh, this message translates to:
  /// **'已导出迁移前快照：{fileName}'**
  String migrationExportSnapshotSuccessWindows(String fileName);

  /// No description provided for @migrationExportSnapshotSuccessAndroid.
  ///
  /// In zh, this message translates to:
  /// **'已调起分享迁移前快照：{fileName}'**
  String migrationExportSnapshotSuccessAndroid(String fileName);

  /// No description provided for @migrationExportSnapshotFailed.
  ///
  /// In zh, this message translates to:
  /// **'导出迁移前快照失败：{detail}'**
  String migrationExportSnapshotFailed(String detail);

  /// No description provided for @migrationRollbackGuidanceTitle.
  ///
  /// In zh, this message translates to:
  /// **'退回旧版本指引'**
  String get migrationRollbackGuidanceTitle;

  /// No description provided for @migrationRollbackGuidanceBody.
  ///
  /// In zh, this message translates to:
  /// **'1. 点击上方按钮导出迁移前 .jmbak 快照并妥善保存；\n2. 退出当前程序，重新安装您此前正常使用的旧版本JiuMi库存本；\n3. 启动旧版本即可继续使用已还原的原数据库（或在「设置 → 备份与恢复」中导入刚刚导出的 .jmbak 快照）。'**
  String get migrationRollbackGuidanceBody;

  /// No description provided for @migrationTechnicalDetailLabel.
  ///
  /// In zh, this message translates to:
  /// **'失败详情'**
  String get migrationTechnicalDetailLabel;

  /// No description provided for @aboutPageTitle.
  ///
  /// In zh, this message translates to:
  /// **'关于JiuMi库存本'**
  String get aboutPageTitle;

  /// No description provided for @aboutAppVersionLabel.
  ///
  /// In zh, this message translates to:
  /// **'应用版本'**
  String get aboutAppVersionLabel;

  /// No description provided for @aboutSchemaVersionLabel.
  ///
  /// In zh, this message translates to:
  /// **'数据库结构版本'**
  String get aboutSchemaVersionLabel;

  /// No description provided for @aboutSchemaVersionValue.
  ///
  /// In zh, this message translates to:
  /// **'v{version}'**
  String aboutSchemaVersionValue(int version);

  /// No description provided for @aboutDeviceIdLabel.
  ///
  /// In zh, this message translates to:
  /// **'本机设备 ID'**
  String get aboutDeviceIdLabel;

  /// No description provided for @aboutCopyDeviceIdTooltip.
  ///
  /// In zh, this message translates to:
  /// **'复制本机设备 ID'**
  String get aboutCopyDeviceIdTooltip;

  /// No description provided for @aboutCopyDeviceIdButton.
  ///
  /// In zh, this message translates to:
  /// **'复制'**
  String get aboutCopyDeviceIdButton;

  /// No description provided for @aboutDeviceIdCopiedSnack.
  ///
  /// In zh, this message translates to:
  /// **'已复制'**
  String get aboutDeviceIdCopiedSnack;

  /// No description provided for @aboutStorageModeLabel.
  ///
  /// In zh, this message translates to:
  /// **'数据存储模式'**
  String get aboutStorageModeLabel;

  /// No description provided for @aboutStorageModeWindowsInstalled.
  ///
  /// In zh, this message translates to:
  /// **'Windows 安装版'**
  String get aboutStorageModeWindowsInstalled;

  /// No description provided for @aboutStorageModeWindowsPortable.
  ///
  /// In zh, this message translates to:
  /// **'Windows 便携版'**
  String get aboutStorageModeWindowsPortable;

  /// No description provided for @aboutStorageModeAndroidPrivate.
  ///
  /// In zh, this message translates to:
  /// **'Android 私有目录'**
  String get aboutStorageModeAndroidPrivate;

  /// No description provided for @aboutStorageModeIosPrivate.
  ///
  /// In zh, this message translates to:
  /// **'iOS 私有目录'**
  String get aboutStorageModeIosPrivate;

  /// No description provided for @aboutOfflineUpgradeTitle.
  ///
  /// In zh, this message translates to:
  /// **'离线升级指引'**
  String get aboutOfflineUpgradeTitle;

  /// No description provided for @aboutOfflineUpgradeBodyWindowsInstalled.
  ///
  /// In zh, this message translates to:
  /// **'直接运行新版安装包覆盖即可，数据不会丢失；升级前建议先备份。'**
  String get aboutOfflineUpgradeBodyWindowsInstalled;

  /// No description provided for @aboutOfflineUpgradeBodyWindowsPortable.
  ///
  /// In zh, this message translates to:
  /// **'解压新版覆盖程序文件，保留同级 portable.flag 与 data 目录；升级前建议先备份。'**
  String get aboutOfflineUpgradeBodyWindowsPortable;

  /// No description provided for @aboutOfflineUpgradeBodyAndroid.
  ///
  /// In zh, this message translates to:
  /// **'直接覆盖安装新版 APK 即可保留本机数据；升级前建议先备份。'**
  String get aboutOfflineUpgradeBodyAndroid;

  /// No description provided for @aboutOfflineUpgradeBodyIos.
  ///
  /// In zh, this message translates to:
  /// **'使用同一自签工具覆盖安装新版 IPA 即可保留本机数据；升级前建议先备份。'**
  String get aboutOfflineUpgradeBodyIos;

  /// No description provided for @mobileManageModeButton.
  ///
  /// In zh, this message translates to:
  /// **'管理'**
  String get mobileManageModeButton;

  /// No description provided for @mobileManageModeDoneButton.
  ///
  /// In zh, this message translates to:
  /// **'完成'**
  String get mobileManageModeDoneButton;

  /// No description provided for @mobileDeleteStyleShortButton.
  ///
  /// In zh, this message translates to:
  /// **'删款'**
  String get mobileDeleteStyleShortButton;

  /// No description provided for @lanSyncManagementMenuLabel.
  ///
  /// In zh, this message translates to:
  /// **'局域网同步管理'**
  String get lanSyncManagementMenuLabel;

  /// No description provided for @lanSyncOpenPageAction.
  ///
  /// In zh, this message translates to:
  /// **'打开同步页'**
  String get lanSyncOpenPageAction;

  /// No description provided for @lanSyncIncomingAppliedSnack.
  ///
  /// In zh, this message translates to:
  /// **'已接收来自 {deviceName} 的同步'**
  String lanSyncIncomingAppliedSnack(String deviceName);

  /// No description provided for @lanSyncAutoSyncedSnack.
  ///
  /// In zh, this message translates to:
  /// **'已自动同步来自 {deviceName} 的更新'**
  String lanSyncAutoSyncedSnack(String deviceName);

  /// No description provided for @updateCardTitle.
  ///
  /// In zh, this message translates to:
  /// **'软件更新'**
  String get updateCardTitle;

  /// No description provided for @updateCurrentVersionSummary.
  ///
  /// In zh, this message translates to:
  /// **'当前版本：{version}'**
  String updateCurrentVersionSummary(String version);

  /// No description provided for @updateAvailableSummary.
  ///
  /// In zh, this message translates to:
  /// **'发现新版本 v{version}'**
  String updateAvailableSummary(String version);

  /// No description provided for @updateCheckButton.
  ///
  /// In zh, this message translates to:
  /// **'检查更新'**
  String get updateCheckButton;

  /// No description provided for @updateRecheckButton.
  ///
  /// In zh, this message translates to:
  /// **'重新检查更新'**
  String get updateRecheckButton;

  /// No description provided for @updateCheckingButton.
  ///
  /// In zh, this message translates to:
  /// **'正在检查更新...'**
  String get updateCheckingButton;

  /// No description provided for @updateDownloadingButton.
  ///
  /// In zh, this message translates to:
  /// **'下载中...'**
  String get updateDownloadingButton;

  /// No description provided for @updateDownloadingButtonWithPercent.
  ///
  /// In zh, this message translates to:
  /// **'下载中 {percent}%'**
  String updateDownloadingButtonWithPercent(int percent);

  /// No description provided for @updateVerifyingButton.
  ///
  /// In zh, this message translates to:
  /// **'校验中...'**
  String get updateVerifyingButton;

  /// No description provided for @updatePrimaryActionButton.
  ///
  /// In zh, this message translates to:
  /// **'立即更新'**
  String get updatePrimaryActionButton;

  /// No description provided for @updateActionButtonWithVersion.
  ///
  /// In zh, this message translates to:
  /// **'下载新版本 v{version}'**
  String updateActionButtonWithVersion(String version);

  /// No description provided for @updateOpenDownloadPageButton.
  ///
  /// In zh, this message translates to:
  /// **'前往下载页'**
  String get updateOpenDownloadPageButton;

  /// No description provided for @updateOpenDownloadPageButtonWithVersion.
  ///
  /// In zh, this message translates to:
  /// **'前往下载页 v{version}'**
  String updateOpenDownloadPageButtonWithVersion(String version);

  /// No description provided for @updateAutoCheckSwitchTitle.
  ///
  /// In zh, this message translates to:
  /// **'启动时自动检查更新'**
  String get updateAutoCheckSwitchTitle;

  /// No description provided for @updateAutoCheckSwitchSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'联网检查最新正式版，离线时静默不打扰'**
  String get updateAutoCheckSwitchSubtitle;

  /// No description provided for @updateDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'发现新版本'**
  String get updateDialogTitle;

  /// No description provided for @updateDialogVersionTransition.
  ///
  /// In zh, this message translates to:
  /// **'v{current} → v{latest}'**
  String updateDialogVersionTransition(String current, String latest);

  /// No description provided for @updateDialogPackageSize.
  ///
  /// In zh, this message translates to:
  /// **'安装包大小：{size}'**
  String updateDialogPackageSize(String size);

  /// No description provided for @updateDialogNotesLabel.
  ///
  /// In zh, this message translates to:
  /// **'更新说明'**
  String get updateDialogNotesLabel;

  /// No description provided for @updateDialogEmptyNotes.
  ///
  /// In zh, this message translates to:
  /// **'暂无更新说明'**
  String get updateDialogEmptyNotes;

  /// No description provided for @updateDialogLaterButton.
  ///
  /// In zh, this message translates to:
  /// **'稍后再说'**
  String get updateDialogLaterButton;

  /// No description provided for @updateDialogSkipButton.
  ///
  /// In zh, this message translates to:
  /// **'跳过此版本'**
  String get updateDialogSkipButton;

  /// No description provided for @updateUpToDateSnack.
  ///
  /// In zh, this message translates to:
  /// **'已是最新版本'**
  String get updateUpToDateSnack;

  /// No description provided for @updateOpenInBrowserFallbackButton.
  ///
  /// In zh, this message translates to:
  /// **'在浏览器中打开下载页'**
  String get updateOpenInBrowserFallbackButton;

  /// No description provided for @updateErrorNetwork.
  ///
  /// In zh, this message translates to:
  /// **'检查更新失败：网络连接不可用或超时，请稍后重试。'**
  String get updateErrorNetwork;

  /// No description provided for @updateErrorHttp.
  ///
  /// In zh, this message translates to:
  /// **'检查更新失败：服务器返回异常状态（HTTP {statusCode}）。'**
  String updateErrorHttp(int statusCode);

  /// No description provided for @updateErrorInvalidResponse.
  ///
  /// In zh, this message translates to:
  /// **'检查更新失败：发布信息格式异常。'**
  String get updateErrorInvalidResponse;

  /// No description provided for @updateErrorOpenBrowserFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法打开外部浏览器，请手动访问发布页下载。'**
  String get updateErrorOpenBrowserFailed;

  /// No description provided for @updateDownloadingTitle.
  ///
  /// In zh, this message translates to:
  /// **'正在下载 v{version}'**
  String updateDownloadingTitle(String version);

  /// No description provided for @updateVerifyingTitle.
  ///
  /// In zh, this message translates to:
  /// **'正在校验安装包完整性...'**
  String get updateVerifyingTitle;

  /// No description provided for @updateCancelDownloadButton.
  ///
  /// In zh, this message translates to:
  /// **'取消'**
  String get updateCancelDownloadButton;

  /// No description provided for @updateRetryDownloadButton.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get updateRetryDownloadButton;

  /// No description provided for @updateReadyDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'下载完成，是否立即替换更新'**
  String get updateReadyDialogTitle;

  /// No description provided for @updateReadyDialogBody.
  ///
  /// In zh, this message translates to:
  /// **'新版本 v{version} 已下载并通过 SHA-256 完整性校验，替换更新将保留您的本地库存数据。'**
  String updateReadyDialogBody(String version);

  /// No description provided for @updateReadyInstallNowButton.
  ///
  /// In zh, this message translates to:
  /// **'立即替换更新'**
  String get updateReadyInstallNowButton;

  /// No description provided for @updateReadyInstallLaterButton.
  ///
  /// In zh, this message translates to:
  /// **'稍后安装'**
  String get updateReadyInstallLaterButton;

  /// No description provided for @updateInstallNowButtonWithVersion.
  ///
  /// In zh, this message translates to:
  /// **'立即安装 v{version}'**
  String updateInstallNowButtonWithVersion(String version);

  /// No description provided for @updateReadySummary.
  ///
  /// In zh, this message translates to:
  /// **'安装包 v{version} 已就绪'**
  String updateReadySummary(String version);

  /// No description provided for @updateDownloadProgressDetail.
  ///
  /// In zh, this message translates to:
  /// **'{downloaded} / {total}'**
  String updateDownloadProgressDetail(String downloaded, String total);

  /// No description provided for @updateDownloadProgressPercent.
  ///
  /// In zh, this message translates to:
  /// **'{percent}%'**
  String updateDownloadProgressPercent(int percent);

  /// No description provided for @updateErrorDownloadCancelled.
  ///
  /// In zh, this message translates to:
  /// **'已取消更新下载，可随时重新下载或前往浏览器下载。'**
  String get updateErrorDownloadCancelled;

  /// No description provided for @updateErrorChecksumMissing.
  ///
  /// In zh, this message translates to:
  /// **'校验失败：发布版本缺少 SHA-256 校验信息，已阻止安装。'**
  String get updateErrorChecksumMissing;

  /// No description provided for @updateErrorChecksumMismatch.
  ///
  /// In zh, this message translates to:
  /// **'校验失败：安装包 SHA-256 不匹配，已自动删除损坏文件，请重试或前往浏览器下载。'**
  String get updateErrorChecksumMismatch;

  /// No description provided for @updateErrorStorage.
  ///
  /// In zh, this message translates to:
  /// **'下载失败：无法写入本地更新缓存目录。'**
  String get updateErrorStorage;

  /// No description provided for @updateErrorInstallFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法启动更新安装程序，请尝试在浏览器中打开下载页手动安装。'**
  String get updateErrorInstallFailed;

  /// No description provided for @updateUnknownSourcesDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'需要开启「允许安装未知应用」权限'**
  String get updateUnknownSourcesDialogTitle;

  /// No description provided for @updateUnknownSourcesDialogBody.
  ///
  /// In zh, this message translates to:
  /// **'应用内覆盖安装已校验的官方 APK 安装包需要系统「允许安装未知应用」权限。开启后返回本应用即可一键继续安装，无需重新下载，本机库存数据将完整保留。'**
  String get updateUnknownSourcesDialogBody;

  /// No description provided for @updateUnknownSourcesDialogReturnHint.
  ///
  /// In zh, this message translates to:
  /// **'已在系统设置中开启权限？点击下方「继续安装」即可直接安装 v{version}，无需重新下载。'**
  String updateUnknownSourcesDialogReturnHint(String version);

  /// No description provided for @updateUnknownSourcesPermissionReadyHint.
  ///
  /// In zh, this message translates to:
  /// **'已检测到安装权限已开启，点击「继续安装」即可开始覆盖更新 v{version}。'**
  String updateUnknownSourcesPermissionReadyHint(String version);

  /// No description provided for @updateUnknownSourcesStillDeniedHint.
  ///
  /// In zh, this message translates to:
  /// **'尚未开启「允许安装未知应用」权限，请先前往系统设置开启后再继续安装。'**
  String get updateUnknownSourcesStillDeniedHint;

  /// No description provided for @updateUnknownSourcesOpenSettingsButton.
  ///
  /// In zh, this message translates to:
  /// **'前往系统设置'**
  String get updateUnknownSourcesOpenSettingsButton;

  /// No description provided for @updateUnknownSourcesReopenSettingsButton.
  ///
  /// In zh, this message translates to:
  /// **'重新打开设置'**
  String get updateUnknownSourcesReopenSettingsButton;

  /// No description provided for @updateUnknownSourcesResumeInstallButton.
  ///
  /// In zh, this message translates to:
  /// **'继续安装'**
  String get updateUnknownSourcesResumeInstallButton;

  /// No description provided for @updateUnknownSourcesOpenSettingsFailedSnack.
  ///
  /// In zh, this message translates to:
  /// **'无法打开系统权限设置，请手动前往系统设置开启「允许安装未知应用」。'**
  String get updateUnknownSourcesOpenSettingsFailedSnack;

  /// No description provided for @reorderStyleTooltip.
  ///
  /// In zh, this message translates to:
  /// **'拖动调整货号排序'**
  String get reorderStyleTooltip;

  /// No description provided for @reorderStyleSemanticsLabel.
  ///
  /// In zh, this message translates to:
  /// **'拖动调整货号 {itemCode} 排序'**
  String reorderStyleSemanticsLabel(String itemCode);

  /// Screen-reader semantics label for an inline SKU On-Hand Quantity input
  ///
  /// In zh, this message translates to:
  /// **'{color} {size} 在库数量'**
  String skuQuantityInputSemanticsLabel(String color, String size);

  /// Concise empty-Warehouse guidance on mobile pointing to the bottom register stock primary button
  ///
  /// In zh, this message translates to:
  /// **'点击下方「登记库存」，录入本仓库的首个货号与规格'**
  String get mobileEmptyInventorySubtitle;

  /// No description provided for @closeButton.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get closeButton;

  /// No description provided for @linkedStyleSummaryCompact.
  ///
  /// In zh, this message translates to:
  /// **'已关联 {colorCount} 色 · 共 {totalQuantity} 件'**
  String linkedStyleSummaryCompact(int colorCount, int totalQuantity);

  /// No description provided for @linkedStyleSummaryFull.
  ///
  /// In zh, this message translates to:
  /// **'已关联：{colorCount} 色 · {skuCount} 规格 · 共 {totalQuantity} 件'**
  String linkedStyleSummaryFull(
    int colorCount,
    int skuCount,
    int totalQuantity,
  );

  /// No description provided for @linkedStyleNewBadge.
  ///
  /// In zh, this message translates to:
  /// **'新货号'**
  String get linkedStyleNewBadge;

  /// No description provided for @linkedStyleNewHint.
  ///
  /// In zh, this message translates to:
  /// **'新货号（将新建款式）'**
  String get linkedStyleNewHint;

  /// No description provided for @linkedColorCountLabel.
  ///
  /// In zh, this message translates to:
  /// **'{count}色'**
  String linkedColorCountLabel(int count);

  /// No description provided for @linkedSizeCountLabel.
  ///
  /// In zh, this message translates to:
  /// **'{count}码'**
  String linkedSizeCountLabel(int count);

  /// No description provided for @linkedNoRecordLabel.
  ///
  /// In zh, this message translates to:
  /// **'无记录'**
  String get linkedNoRecordLabel;

  /// No description provided for @linkedPickColorFirstLabel.
  ///
  /// In zh, this message translates to:
  /// **'先选颜色'**
  String get linkedPickColorFirstLabel;

  /// No description provided for @linkedPickColorFirstShort.
  ///
  /// In zh, this message translates to:
  /// **'选色'**
  String get linkedPickColorFirstShort;

  /// No description provided for @linkedNewColorLabel.
  ///
  /// In zh, this message translates to:
  /// **'新颜色'**
  String get linkedNewColorLabel;

  /// No description provided for @linkedNewColorShort.
  ///
  /// In zh, this message translates to:
  /// **'新色'**
  String get linkedNewColorShort;

  /// No description provided for @linkedNewStyleShort.
  ///
  /// In zh, this message translates to:
  /// **'新款'**
  String get linkedNewStyleShort;

  /// No description provided for @linkedColorPickerTitle.
  ///
  /// In zh, this message translates to:
  /// **'{itemCode} 已有颜色'**
  String linkedColorPickerTitle(String itemCode);

  /// No description provided for @linkedColorPickerNewStyleTitle.
  ///
  /// In zh, this message translates to:
  /// **'新货号 {itemCode}'**
  String linkedColorPickerNewStyleTitle(String itemCode);

  /// No description provided for @linkedColorPickerNoItemCodeTitle.
  ///
  /// In zh, this message translates to:
  /// **'未输入货号'**
  String get linkedColorPickerNoItemCodeTitle;

  /// No description provided for @linkedColorPickerEmptyNoItemCode.
  ///
  /// In zh, this message translates to:
  /// **'请先输入货号，再查看该货号在库颜色。'**
  String get linkedColorPickerEmptyNoItemCode;

  /// No description provided for @linkedColorPickerEmptyNewStyle.
  ///
  /// In zh, this message translates to:
  /// **'当前仓库暂无货号「{itemCode}」的颜色记录，请直接手动输入。'**
  String linkedColorPickerEmptyNewStyle(String itemCode);

  /// No description provided for @linkedColorSizesPreview.
  ///
  /// In zh, this message translates to:
  /// **'已有码数：{sizes}'**
  String linkedColorSizesPreview(String sizes);

  /// No description provided for @linkedOnHandBadge.
  ///
  /// In zh, this message translates to:
  /// **'在库 {count}'**
  String linkedOnHandBadge(int count);

  /// No description provided for @linkedSizePickerTitle.
  ///
  /// In zh, this message translates to:
  /// **'{itemCode} · {color} 已有码数'**
  String linkedSizePickerTitle(String itemCode, String color);

  /// No description provided for @linkedSizePickerStyleOnlyTitle.
  ///
  /// In zh, this message translates to:
  /// **'{itemCode} 已有码数'**
  String linkedSizePickerStyleOnlyTitle(String itemCode);

  /// No description provided for @linkedSizePickerNoLinkedTitle.
  ///
  /// In zh, this message translates to:
  /// **'暂无关联码数'**
  String get linkedSizePickerNoLinkedTitle;

  /// No description provided for @linkedSizePickerEmptyNoItemCode.
  ///
  /// In zh, this message translates to:
  /// **'请先输入货号与颜色，再查看当前仓库已有码数。'**
  String get linkedSizePickerEmptyNoItemCode;

  /// No description provided for @linkedSizePickerEmptyNewStyle.
  ///
  /// In zh, this message translates to:
  /// **'当前仓库暂无货号「{itemCode}」的码数记录，请直接手动输入。'**
  String linkedSizePickerEmptyNewStyle(String itemCode);

  /// No description provided for @linkedSizePickerEmptyNoColor.
  ///
  /// In zh, this message translates to:
  /// **'请先选择或输入「{itemCode}」的颜色，以查看该颜色在库码数。'**
  String linkedSizePickerEmptyNoColor(String itemCode);

  /// No description provided for @linkedSizePickerEmptyNewColor.
  ///
  /// In zh, this message translates to:
  /// **'「{itemCode} · {color}」在当前仓库暂无已有码数，请直接手动输入新码数。'**
  String linkedSizePickerEmptyNewColor(String itemCode, String color);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
