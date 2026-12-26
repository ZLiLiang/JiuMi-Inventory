import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/services/update/update_platform_installer.dart';
import 'package:path/path.dart' as p;

class _RecordedLaunch {
  const _RecordedLaunch({
    required this.executable,
    required this.arguments,
    required this.mode,
  });

  final String executable;
  final List<String> arguments;
  final ProcessStartMode mode;
}

void main() {
  group('DefaultUpdatePlatformInstaller Windows installed handoff', () {
    test('returns unsupported on non-Windows without calling hooks', () async {
      var shutdownCalled = false;
      var exited = false;
      final launches = <_RecordedLaunch>[];

      final installer = DefaultUpdatePlatformInstaller(
        isWindowsOverride: false,
        processStarter: (exe, args, {mode = ProcessStartMode.normal}) async {
          launches.add(
            _RecordedLaunch(executable: exe, arguments: args, mode: mode),
          );
        },
        exitProcess: (_) => exited = true,
      );

      final result = await installer.launchWindowsInstaller(
        installerPath: '/tmp/nonexistent-setup.exe',
        onBeforeExit: () async => shutdownCalled = true,
      );

      expect(result.kind, UpdateInstallOutcomeKind.unsupported);
      expect(shutdownCalled, isFalse);
      expect(launches, isEmpty);
      expect(exited, isFalse);
    });

    test('fails cleanly when setup.exe is missing without shutting down',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('jiumi_win_inst_');
      addTearDown(() => tempDir.delete(recursive: true));

      var shutdownCalled = false;
      var exited = false;

      final installer = DefaultUpdatePlatformInstaller(
        isWindowsOverride: true,
        tempDirResolver: () => tempDir,
        executablePathResolver: () =>
            p.join(tempDir.path, 'app', 'jiumi_inventory.exe'),
        processStarter: (exe, args, {mode = ProcessStartMode.normal}) async {},
        exitProcess: (_) => exited = true,
      );

      final result = await installer.launchWindowsInstaller(
        installerPath: p.join(tempDir.path, 'missing-setup.exe'),
        onBeforeExit: () async => shutdownCalled = true,
      );

      expect(result.kind, UpdateInstallOutcomeKind.failed);
      expect(shutdownCalled, isFalse);
      expect(exited, isFalse);
    });

    test(
      'runs onBeforeExit, writes UTF-8 BOM script in temp, launches detached PowerShell for /SILENT install, then exits',
      () async {
        final root = await Directory.systemTemp.createTemp('jiumi_win_inst_');
        addTearDown(() => root.delete(recursive: true));
        final tempDir = Directory(p.join(root.path, 'temp'))..createSync();
        final appDir = Directory(p.join(root.path, 'installed_app'))
          ..createSync();
        final appExe = p.join(appDir.path, 'jiumi_inventory.exe');
        final setupExe = p.join(
          root.path,
          'updates',
          'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe',
        );
        await File(setupExe).parent.create(recursive: true);
        await File(setupExe).writeAsBytes(const [0x4D, 0x5A]);

        final events = <String>[];
        final launches = <_RecordedLaunch>[];
        int? exitCode;

        final installer = DefaultUpdatePlatformInstaller(
          isWindowsOverride: true,
          tempDirResolver: () => tempDir,
          executablePathResolver: () => appExe,
          currentPidResolver: () => 5555,
          processStarter: (exe, args, {mode = ProcessStartMode.normal}) async {
            events.add('process_start');
            launches.add(
              _RecordedLaunch(executable: exe, arguments: args, mode: mode),
            );
          },
          exitProcess: (code) {
            events.add('exit');
            exitCode = code;
          },
        );

        final result = await installer.launchWindowsInstaller(
          installerPath: setupExe,
          onBeforeExit: () async {
            events.add('on_before_exit');
          },
        );

        expect(result.kind, UpdateInstallOutcomeKind.launched);
        expect(events, ['process_start', 'on_before_exit', 'exit']);
        expect(exitCode, 0);
        expect(launches, hasLength(1));

        final launch = launches.single;
        expect(launch.executable, 'powershell.exe');
        expect(launch.mode, ProcessStartMode.detached);
        expect(
          launch.arguments.sublist(0, 7),
          [
            '-NoProfile',
            '-NonInteractive',
            '-ExecutionPolicy',
            'Bypass',
            '-WindowStyle',
            'Hidden',
            '-File',
          ],
        );

        final scriptPath = launch.arguments[7];
        expect(p.isWithin(tempDir.path, scriptPath), isTrue);
        expect(p.isWithin(appDir.path, scriptPath), isFalse);
        expect(File(scriptPath).existsSync(), isTrue);

        final rawBytes = await File(scriptPath).readAsBytes();
        expect(rawBytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
        final scriptText = utf8.decode(rawBytes.sublist(3));
        expect(scriptText, contains('5555'));
        expect(scriptText, contains("'/SILENT'"));
        expect(scriptText, contains(setupExe));
        expect(scriptText, contains(appExe));
      },
    );

    test(
      'cleans up temp script and skips onBeforeExit and exit when Process.start fails',
      () async {
        final root = await Directory.systemTemp.createTemp('jiumi_win_err_');
        addTearDown(() => root.delete(recursive: true));
        final tempDir = Directory(p.join(root.path, 'temp'))..createSync();
        final setupExe = p.join(root.path, 'setup.exe');
        await File(setupExe).writeAsBytes(const [0x4D, 0x5A]);

        var shutdownCalled = false;
        var exited = false;
        String? createdScriptPath;

        final installer = DefaultUpdatePlatformInstaller(
          isWindowsOverride: true,
          tempDirResolver: () => tempDir,
          executablePathResolver: () =>
              p.join(root.path, 'jiumi_inventory.exe'),
          currentPidResolver: () => 1234,
          processStarter: (exe, args, {mode = ProcessStartMode.normal}) async {
            createdScriptPath = args.last;
            throw const ProcessException('powershell.exe', [], 'spawn failed');
          },
          exitProcess: (_) => exited = true,
        );

        final result = await installer.launchWindowsInstaller(
          installerPath: setupExe,
          onBeforeExit: () async => shutdownCalled = true,
        );

        expect(result.kind, UpdateInstallOutcomeKind.failed);
        expect(shutdownCalled, isFalse);
        expect(exited, isFalse);
        expect(createdScriptPath, isNotNull);
        expect(File(createdScriptPath!).existsSync(), isFalse);
      },
    );
  });

  group('DefaultUpdatePlatformInstaller Windows portable handoff', () {
    test(
      'places detached script in system temp outside portable dir, launches PowerShell, runs onBeforeExit, and exits',
      () async {
        final root = await Directory.systemTemp.createTemp('jiumi_win_port_');
        addTearDown(() => root.delete(recursive: true));
        final tempDir = Directory(p.join(root.path, 'sys_temp'))..createSync();
        final portableDir = Directory(p.join(root.path, 'portable_dir'))
          ..createSync();
        final appExe = p.join(portableDir.path, 'jiumi_inventory.exe');
        final zipPath = p.join(
          portableDir.path,
          'data',
          'updates',
          'JiuMi-Inventory-v1.3.0-windows-x64-portable.zip',
        );
        await File(zipPath).parent.create(recursive: true);
        await File(zipPath).writeAsBytes(const [0x50, 0x4B, 0x03, 0x04]);

        final events = <String>[];
        final launches = <_RecordedLaunch>[];
        int? exitCode;

        final installer = DefaultUpdatePlatformInstaller(
          isWindowsOverride: true,
          tempDirResolver: () => tempDir,
          executablePathResolver: () => appExe,
          currentPidResolver: () => 7777,
          processStarter: (exe, args, {mode = ProcessStartMode.normal}) async {
            events.add('process_start');
            launches.add(
              _RecordedLaunch(executable: exe, arguments: args, mode: mode),
            );
          },
          exitProcess: (code) {
            events.add('exit');
            exitCode = code;
          },
        );

        final result = await installer.launchWindowsPortableUpdater(
          zipPath: zipPath,
          onBeforeExit: () async {
            events.add('on_before_exit');
          },
        );

        expect(result.kind, UpdateInstallOutcomeKind.launched);
        expect(events, ['process_start', 'on_before_exit', 'exit']);
        expect(exitCode, 0);
        expect(launches, hasLength(1));

        final launch = launches.single;
        expect(launch.executable, 'powershell.exe');
        expect(launch.mode, ProcessStartMode.detached);

        final scriptPath = launch.arguments.last;
        expect(p.isWithin(tempDir.path, scriptPath), isTrue);
        expect(p.isWithin(portableDir.path, scriptPath), isFalse);

        final rawBytes = await File(scriptPath).readAsBytes();
        expect(rawBytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
        final scriptText = utf8.decode(rawBytes.sublist(3));
        expect(scriptText, contains('7777'));
        expect(scriptText, contains(zipPath));
        expect(scriptText, contains(portableDir.path));
        expect(scriptText, contains(appExe));
        expect(scriptText, contains('portable.flag'));
        expect(scriptText, contains('backups'));
        expect(scriptText, contains('.json'));
        expect(scriptText, contains('便携版自动更新失败'));
      },
    );

    test('fails cleanly when portable zip is missing without shutting down',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('jiumi_win_port_');
      addTearDown(() => tempDir.delete(recursive: true));

      var shutdownCalled = false;
      var exited = false;

      final installer = DefaultUpdatePlatformInstaller(
        isWindowsOverride: true,
        tempDirResolver: () => tempDir,
        executablePathResolver: () =>
            p.join(tempDir.path, 'portable', 'jiumi_inventory.exe'),
        processStarter: (exe, args, {mode = ProcessStartMode.normal}) async {},
        exitProcess: (_) => exited = true,
      );

      final result = await installer.launchWindowsPortableUpdater(
        zipPath: p.join(tempDir.path, 'missing-portable.zip'),
        onBeforeExit: () async => shutdownCalled = true,
      );

      expect(result.kind, UpdateInstallOutcomeKind.failed);
      expect(shutdownCalled, isFalse);
      expect(exited, isFalse);
    });
  });
}
