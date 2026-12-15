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
  String get defaultWarehouseAName => '仓库 A';

  @override
  String get defaultWarehouseBName => '仓库 B';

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
}
