import 'dart:io';

import 'package:flutter/services.dart';

/// Single OS boundary seam for platform-specific update operations (opening
/// external browser URLs, and in subsequent iterations querying Android ABIs
/// and invoking Windows/Android installers).
abstract interface class UpdatePlatformInstaller {
  /// Opens [url] in the system external browser.
  ///
  /// Returns `true` if the OS accepted the launch request.
  Future<bool> openExternalUrl(Uri url);
}

class DefaultUpdatePlatformInstaller implements UpdatePlatformInstaller {
  const DefaultUpdatePlatformInstaller();

  static const MethodChannel _channel = MethodChannel(
    'com.jiumi.inventory/update_installer',
  );

  @override
  Future<bool> openExternalUrl(Uri url) async {
    final target = url.toString();
    try {
      if (Platform.isWindows) {
        await Process.start(
          'rundll32.exe',
          ['url.dll,FileProtocolHandler', target],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start(
          'open',
          [target],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
      if (Platform.isLinux) {
        await Process.start(
          'xdg-open',
          [target],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
      if (Platform.isAndroid || Platform.isIOS) {
        final result = await _channel.invokeMethod<bool>(
          'openExternalUrl',
          {'url': target},
        );
        return result ?? false;
      }
      return false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } on ProcessException {
      return false;
    }
  }
}
