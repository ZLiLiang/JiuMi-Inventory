import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/core/testing/ai_test_display_controller.dart';
import 'package:jiumi_inventory/core/testing/isolated_test_bootstrap.dart';
import 'package:jiumi_inventory/core/testing/test_error_collector.dart';
import 'package:jiumi_inventory/core/testing/test_fixture_seeder.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/features/shared/sku_step_queue.dart';
import 'package:material_ui/material_ui.dart';

import 'e2e_artifacts.dart';

const bool kForceAllPlatforms = bool.fromEnvironment(
  'AI_E2E_ALL_PLATFORMS',
  defaultValue: false,
);

const String _kRawMobilePlatformDefine = String.fromEnvironment(
  'AI_E2E_MOBILE_PLATFORM',
  defaultValue: '',
);

/// Verifies that an E2E journey produced the expected number of screenshots and
/// a passing P0 `error_summary.json` (`p0Passed == true`, zero errors/overflows).
Future<void> expectP0SummaryPassed(
  WidgetTester tester,
  E2eArtifactReport? report, {
  required int expectedScreenshotCount,
}) async {
  expect(report, isNotNull);
  expect(report!.screenshots, hasLength(expectedScreenshotCount));
  final summaryJson =
      jsonDecode(
            (await tester.runAsync(
              () => File(report.errorSummaryJsonPath).readAsString(),
            ))!,
          )
          as Map<String, Object?>;
  expect(summaryJson['p0Passed'], isTrue);
  expect(summaryJson['totalErrors'], 0);
  expect(summaryJson['overflowCount'], 0);
}

/// Resolves the mobile [TargetPlatform] for shared mobile E2E journeys.
///
/// Priority:
/// 1. Explicit [platformOverride] / `--dart-define=AI_E2E_MOBILE_PLATFORM=ios|android`
/// 2. Runtime host detection (`Platform.isIOS` -> [TargetPlatform.iOS],
///    otherwise [TargetPlatform.android]).
TargetPlatform resolveMobileE2eTargetPlatform({
  String? platformOverride,
  bool? isIosHost,
}) {
  final raw = (platformOverride ?? _kRawMobilePlatformDefine)
      .trim()
      .toLowerCase();
  if (raw == 'ios') {
    return TargetPlatform.iOS;
  }
  if (raw == 'android') {
    return TargetPlatform.android;
  }
  final runningOnIos = isIosHost ?? Platform.isIOS;
  return runningOnIos ? TargetPlatform.iOS : TargetPlatform.android;
}

String platformTagForTarget(TargetPlatform platform) {
  switch (platform) {
    case TargetPlatform.windows:
      return 'windows';
    case TargetPlatform.android:
      return 'android';
    case TargetPlatform.iOS:
      return 'ios';
    case TargetPlatform.linux:
      return 'linux';
    case TargetPlatform.macOS:
      return 'macos';
    case TargetPlatform.fuchsia:
      return 'fuchsia';
  }
}

Size defaultViewportForPlatform(TargetPlatform platform) {
  switch (platform) {
    case TargetPlatform.android:
    case TargetPlatform.iOS:
      return const Size(412, 915);
    case TargetPlatform.windows:
    case TargetPlatform.linux:
    case TargetPlatform.macOS:
    case TargetPlatform.fuchsia:
      return const Size(1280, 800);
  }
}

/// Shared E2E harness for `integration_test/` journeys:
/// - Real on-disk SQLite isolated temp directory (never in-memory)
/// - Automatic [TestErrorCollector] attachment with P0 zero-error/overflow gate
/// - Runtime [ThemeMode], `textScaleFactor`, viewport, and [TestFixturePreset] switching
/// - Real app restart against the exact same on-disk SQLite directory
/// - Cross-platform PNG screenshot capture via [RenderRepaintBoundary.toImage]
class E2eAppHarness {
  E2eAppHarness({
    required this.runName,
    required this.targetPlatform,
    this.viewportSize,
    this.themeMode = ThemeMode.light,
    this.textScaleFactor,
    this.initialPreset,
    this.explicitOutputBaseDir,
    this.platformIO = const DartPlatformIO(),
    this.platformIOBuilder,
    this.disableBackgroundLanSyncHost = true,
    this.lanSyncQrScannerOverride,
  }) : displayController = AiTestDisplayController(
          initialThemeMode: themeMode,
          initialTextScaleFactor: textScaleFactor ?? 1.0,
        );

  final String runName;
  final TargetPlatform targetPlatform;
  final Size? viewportSize;
  final ThemeMode themeMode;
  final double? textScaleFactor;
  final TestFixturePreset? initialPreset;
  final String? explicitOutputBaseDir;
  final PlatformIO platformIO;
  final PlatformIO Function(Directory rootDir)? platformIOBuilder;
  final bool disableBackgroundLanSyncHost;
  final Future<String?> Function(BuildContext context)? lanSyncQrScannerOverride;

  final TestErrorCollector errorCollector = TestErrorCollector();
  final AiTestDisplayController displayController;
  final GlobalKey repaintBoundaryKey = GlobalKey();

  final List<Directory> _ownedTempDirs = <Directory>[];
  Directory? _rootDir;
  PlatformIO? _resolvedPlatformIO;
  E2eArtifactWriter? _artifacts;
  AppSession? _activeSession;
  AppDatabase? _latestDatabase;
  bool _viewportOverridden = false;
  int _restartCount = 0;

  String get platformTag => platformTagForTarget(targetPlatform);
  Directory get rootDir => _rootDir!;
  PlatformIO get activePlatformIO => _resolvedPlatformIO ?? platformIO;
  E2eArtifactWriter get artifacts => _artifacts!;
  AppSession get activeSession => _activeSession!;
  AppDatabase get activeDatabase => _latestDatabase ?? _activeSession!.database;
  int get restartCount => _restartCount;

  Future<AppSession> launch(WidgetTester tester) async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      final size = viewportSize ?? defaultViewportForPlatform(targetPlatform);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      _viewportOverridden = true;
    }

    _rootDir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('jiumi_e2e_${platformTag}_'),
    ))!;
    _ownedTempDirs.add(_rootDir!);
    _resolvedPlatformIO =
        platformIOBuilder != null ? platformIOBuilder!(_rootDir!) : platformIO;
    _artifacts = (await tester.runAsync(
      () => E2eArtifactWriter.create(
        runName: runName,
        platformTag: platformTag,
        explicitBaseDir: explicitOutputBaseDir,
      ),
    ))!;

    errorCollector.attach(forwardToPreviousHandlers: false);
    return _bootAndPump(tester, seedPreset: initialPreset);
  }

  /// Switches runtime [ThemeMode] and/or [textScaleFactor] via
  /// [AiTestDisplayController] and waits past Flutter's default
  /// [kThemeAnimationDuration] (`200ms`) until theme and layout animations
  /// have completely settled.
  Future<void> setDisplayOverrides(
    WidgetTester tester, {
    ThemeMode? themeMode,
    double? textScaleFactor,
    bool clearTextScaleFactor = false,
  }) async {
    displayController.update(
      themeMode: themeMode,
      textScaleFactor: clearTextScaleFactor ? 1.0 : textScaleFactor,
    );
    await settleAnimations(
      tester,
      minDuration: const Duration(milliseconds: 300),
    );
  }

  /// Updates the test surface viewport size on non-mobile hosts and settles.
  Future<void> setViewportSize(WidgetTester tester, Size size) async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      _viewportOverridden = true;
    }
    await settleAnimations(
      tester,
      minDuration: const Duration(milliseconds: 150),
    );
  }

  Future<void> _pumpStep(WidgetTester tester, Duration step) async {
    if (tester.binding is LiveTestWidgetsFlutterBinding) {
      await tester.runAsync(() => Future<void>.delayed(step));
      await tester.pump();
    } else {
      await tester.pump(step);
    }
  }

  /// Pumps frames in bounded [step] increments until active animations (such as
  /// `AnimatedTheme`, dialogs, bottom sheets, and page route transitions) have
  /// finished settling.
  ///
  /// Guarantees at least [minDuration] of animation time elapses before
  /// returning, then continues pumping while frames remain scheduled up to
  /// [timeout] so repeating animations never hang.
  Future<void> settleAnimations(
    WidgetTester tester, {
    Duration minDuration = const Duration(milliseconds: 300),
    Duration step = const Duration(milliseconds: 50),
    Duration timeout = const Duration(seconds: 3),
  }) async {
    assert(step > Duration.zero);
    await tester.pump();

    var elapsed = Duration.zero;
    while (elapsed < minDuration) {
      final remaining = minDuration - elapsed;
      final chunk = remaining < step ? remaining : step;
      await _pumpStep(tester, chunk);
      elapsed += chunk;
    }

    while (elapsed < timeout && tester.binding.hasScheduledFrame) {
      await _pumpStep(tester, step);
      elapsed += step;
    }

    await tester.pump();
  }

  Future<void> _teardownActiveApp(WidgetTester tester) async {
    final previousDb = _latestDatabase ?? _activeSession?.database;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.runAsync(SkuStepQueue.waitForAllPending);
    if (previousDb != null) {
      await tester.runAsync(previousDb.close);
    }
    _latestDatabase = null;
    _activeSession = null;
  }

  /// Unmounts the app, closes the active SQLite database, creates a fresh
  /// isolated on-disk SQLite directory seeded with [preset], and mounts a fresh
  /// [JiuMiInventoryApp] while retaining the active artifact writer and error
  /// collector.
  Future<AppSession> resetWithPreset(
    WidgetTester tester,
    TestFixturePreset preset,
  ) async {
    await _teardownActiveApp(tester);

    _rootDir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp(
        'jiumi_e2e_${platformTag}_${preset.name}_',
      ),
    ))!;
    _ownedTempDirs.add(_rootDir!);
    _resolvedPlatformIO =
        platformIOBuilder != null ? platformIOBuilder!(_rootDir!) : platformIO;
    _restartCount += 1;
    return _bootAndPump(tester, seedPreset: preset);
  }

  /// Performs a real app restart: unmounts the widget tree, closes the SQLite
  /// database connection, re-runs [StorageBootstrap] + [MigrationGuard] against
  /// the exact same on-disk [rootDir], and mounts a fresh [JiuMiInventoryApp].
  Future<AppSession> restart(WidgetTester tester) async {
    final previousSession = _activeSession;
    final previousDeviceId = previousSession?.deviceId;
    final previousDbPath = previousSession?.storageLayout?.databasePath;

    await _teardownActiveApp(tester);

    _restartCount += 1;
    final nextSession = await _bootAndPump(tester);

    if (previousDeviceId != null && nextSession.deviceId != previousDeviceId) {
      throw StateError(
        'Device ID changed across restart: '
        'expected $previousDeviceId, got ${nextSession.deviceId}',
      );
    }
    if (previousDbPath != null &&
        nextSession.storageLayout?.databasePath != previousDbPath) {
      throw StateError(
        'Database path changed across restart: '
        'expected $previousDbPath, got ${nextSession.storageLayout?.databasePath}',
      );
    }
    return nextSession;
  }

  Future<AppSession> _bootAndPump(
    WidgetTester tester, {
    TestFixturePreset? seedPreset,
  }) async {
    final session = (await tester.runAsync(
      () => bootstrapIsolatedTestSession(
        rootDir: rootDir.path,
        targetOs: targetOsForPlatform(targetPlatform),
        platformIO: activePlatformIO,
        disableAutoUpdateCheck: true,
        disableBackgroundLanSyncHost: disableBackgroundLanSyncHost,
        lanSyncQrScannerOverride: lanSyncQrScannerOverride,
      ),
    ))!;
    if (seedPreset != null && seedPreset != TestFixturePreset.empty) {
      await tester.runAsync(
        () => TestFixtureSeeder.seedPreset(
          db: session.database,
          deviceId: session.deviceId,
          preset: seedPreset,
          clock: session.clock,
        ),
      );
    }
    _activeSession = session;
    _latestDatabase = session.database;

    await tester.pumpWidget(
      RepaintBoundary(
        key: repaintBoundaryKey,
        child: JiuMiInventoryApp(
          key: ValueKey<String>('e2e_app_${platformTag}_$_restartCount'),
          targetPlatformOverride: targetPlatform,
          themeMode: themeMode,
          displayController: displayController,
          platformIO: activePlatformIO,
          onActiveDatabaseChanged: (db) => _latestDatabase = db,
          sessionFuture: Future<AppSession>.value(session),
        ),
      ),
    );
    await waitForFinder(
      tester,
      find.text('仓库 A'),
      reason: 'Timed out waiting for initial warehouse "仓库 A" to load.',
    );
    await settleAnimations(
      tester,
      minDuration: const Duration(milliseconds: 200),
    );
    return session;
  }

  Future<CapturedScreenshot> captureScreenshot(
    WidgetTester tester,
    String stepName, {
    double pixelRatio = 1.0,
  }) async {
    await tester.pump();
    final shot = (await tester.runAsync(
      () => artifacts.captureRepaintBoundaryPng(
        boundaryKey: repaintBoundaryKey,
        stepName: stepName,
        pixelRatio: pixelRatio,
      ),
    ))!;
    return shot;
  }

  Future<void> pumpFor(WidgetTester tester, Duration duration) async {
    await tester.runAsync(() => Future<void>.delayed(duration));
    await tester.pump();
  }

  Future<void> waitUntil(
    WidgetTester tester,
    bool Function() predicate, {
    Duration timeout = const Duration(seconds: 10),
    String? reason,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (!predicate()) {
      if (DateTime.now().isAfter(deadline)) {
        throw TimeoutException(
          reason ?? 'Condition not satisfied within ${timeout.inMilliseconds}ms.',
        );
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
  }

  Future<void> waitForFinder(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 10),
    String? reason,
  }) {
    return waitUntil(
      tester,
      () => finder.evaluate().isNotEmpty,
      timeout: timeout,
      reason: reason ?? 'Finder $finder did not match within $timeout.',
    );
  }

  Future<void> waitUntilGone(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 10),
    String? reason,
  }) {
    return waitUntil(
      tester,
      () => finder.evaluate().isEmpty,
      timeout: timeout,
      reason: reason ?? 'Finder $finder remained present after $timeout.',
    );
  }

  Future<E2eArtifactReport?> finalize(
    WidgetTester tester, {
    bool assertZeroErrors = true,
    bool cleanupDataDir = true,
    Map<String, Object?>? extraMetadata,
  }) async {
    E2eArtifactReport? report;
    final session = _activeSession;
    try {
      if (_artifacts != null) {
        report = await tester.runAsync(
          () => _artifacts!.writeErrorSummary(
            errorCollector,
            metadata: <String, Object?>{
              'targetPlatform': platformTag,
              'storageMode': session?.storageMode.name,
              'deviceId': session?.deviceId,
              'databasePath': session?.storageLayout?.databasePath,
              'restartCount': _restartCount,
              ...?extraMetadata,
            },
          ),
        );
      }
    } finally {
      await _teardownActiveApp(tester);
      errorCollector.detach();
      displayController.dispose();
      if (_viewportOverridden) {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        _viewportOverridden = false;
      }
      final dirsToClean = List<Directory>.of(_ownedTempDirs);
      _ownedTempDirs.clear();
      _rootDir = null;
      if (cleanupDataDir && dirsToClean.isNotEmpty) {
        await tester.runAsync(() async {
          for (final dir in dirsToClean) {
            if (await dir.exists()) {
              try {
                await dir.delete(recursive: true);
              } catch (_) {
                // Best-effort cleanup of temp directory.
              }
            }
          }
        });
      }
    }

    if (assertZeroErrors) {
      errorCollector.assertNoP0Errors(context: '$runName/$platformTag');
    }
    return report;
  }
}
