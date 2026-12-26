import 'package:jiumi_inventory/services/update/update_platform_installer.dart';

class FakeUpdatePlatformInstaller implements UpdatePlatformInstaller {
  FakeUpdatePlatformInstaller({this.openExternalUrlResult = true});

  bool openExternalUrlResult;
  final List<Uri> openedUrls = <Uri>[];

  @override
  Future<bool> openExternalUrl(Uri url) async {
    openedUrls.add(url);
    return openExternalUrlResult;
  }
}
