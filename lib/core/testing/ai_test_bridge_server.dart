import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:jiumi_inventory/core/testing/ai_test_db_summary.dart';
import 'package:jiumi_inventory/core/testing/ai_test_display_controller.dart';
import 'package:jiumi_inventory/core/testing/ai_test_ui_inspector.dart';
import 'package:jiumi_inventory/core/testing/test_error_collector.dart';
import 'package:jiumi_inventory/core/testing/test_mode_config.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

typedef AiTestDatabaseProvider = AppDatabase? Function();

/// Compile-time gated loopback-only (`127.0.0.1`) HTTP control bridge enabling
/// AI exploratory testing without taking over host mouse/keyboard input.
///
/// Refuses to start whenever [TestModeConfig.enabled] is `false`. In default
/// release builds (`kAiTestModeEnabled == false`), this server is never
/// referenced or instantiated and is stripped by tree-shaking.
class AiTestBridgeServer {
  AiTestBridgeServer({
    required this.config,
    required this.errorCollector,
    required this.displayController,
    required this.screenshotBoundaryKey,
    this.navigatorKey,
    this.databaseProvider,
    AiTestUiInspector? uiInspector,
  }) : _uiInspector = uiInspector ?? AiTestUiInspector();

  final TestModeConfig config;
  final TestErrorCollector errorCollector;
  final AiTestDisplayController displayController;
  final GlobalKey screenshotBoundaryKey;
  final GlobalKey<NavigatorState>? navigatorKey;
  final AiTestDatabaseProvider? databaseProvider;
  final AiTestUiInspector _uiInspector;

  HttpServer? _server;
  SemanticsHandle? _semanticsHandle;

  bool get isRunning => _server != null;
  String get host => InternetAddress.loopbackIPv4.address;
  int? get boundPort => _server?.port;

  Future<void> start() async {
    if (!config.enabled) {
      throw StateError(
        'AiTestBridgeServer cannot start when TestModeConfig.enabled is false.',
      );
    }
    if (_server != null) return;

    _server = await shelf_io.serve(
      _handleRequest,
      InternetAddress.loopbackIPv4,
      config.bridgePort,
    );
    _ensureSemanticsEnabled();
  }

  Future<void> stop() async {
    _semanticsHandle?.dispose();
    _semanticsHandle = null;
    final server = _server;
    _server = null;
    if (server != null) {
      await server.close(force: true);
    }
  }

  void _ensureSemanticsEnabled() {
    if (_semanticsHandle != null) return;
    try {
      _semanticsHandle = SemanticsBinding.instance.ensureSemantics();
    } catch (_) {
      // Non-widget unit tests may run without an initialized Flutter binding.
    }
  }

  Future<Response> _handleRequest(Request request) async {
    if (!config.enabled) {
      return _jsonResponse(403, {'ok': false, 'error': 'Test mode disabled.'});
    }

    final path = request.url.path;
    final method = request.method.toUpperCase();

    try {
      if (method == 'GET' && path == 'health') {
        return _handleHealth();
      }
      if (method == 'GET' && path == 'tree') {
        return _jsonResponse(200, _uiInspector.inspectTree());
      }
      if (method == 'GET' && path == 'screenshot') {
        return await _handleScreenshot(request);
      }
      if (method == 'POST' && path == 'action') {
        return await _handleAction(request);
      }
      if (method == 'POST' && path == 'display') {
        return await _handleDisplay(request);
      }
      if (method == 'GET' && path == 'errors') {
        return _handleGetErrors();
      }
      if (method == 'POST' && path == 'errors/reset') {
        return _handleResetErrors();
      }
      if (method == 'GET' && path == 'db/summary') {
        return await _handleDbSummary();
      }

      return _jsonResponse(404, {
        'ok': false,
        'error': 'Unknown endpoint: $method /$path',
      });
    } on AiTestActionException catch (e) {
      return _jsonResponse(e.statusCode, {
        'ok': false,
        'error': e.message,
      });
    } on FormatException catch (e) {
      return _jsonResponse(400, {
        'ok': false,
        'error': 'Invalid JSON payload: ${e.message}',
      });
    } catch (e) {
      return _jsonResponse(500, {
        'ok': false,
        'error': e.toString(),
      });
    }
  }

  Response _handleHealth() {
    final resolvedPlatform =
        config.targetPlatformOverride ?? defaultTargetPlatform;
    return _jsonResponse(200, {
      'status': 'ok',
      'platform': resolvedPlatform.name,
      'host': host,
      'port': boundPort ?? config.bridgePort,
      'testMode': {
        'enabled': config.enabled,
        'dataDir': config.dataDir,
        'targetPlatformOverride': config.targetPlatformOverride?.name,
        'themeMode': displayController.themeMode.name,
        'textScaleFactor': displayController.textScaleFactor,
        'bridgePort': boundPort ?? config.bridgePort,
      },
    });
  }

  Future<Response> _handleScreenshot(Request request) async {
    final rawRatio = request.url.queryParameters['pixelRatio'];
    final pixelRatio = rawRatio == null
        ? 1.0
        : (double.tryParse(rawRatio) ?? 1.0).clamp(0.5, 4.0);
    final pngBytes = await _uiInspector.captureScreenshotPng(
      screenshotBoundaryKey,
      pixelRatio: pixelRatio,
    );
    if (pngBytes == null) {
      return _jsonResponse(503, {
        'ok': false,
        'error': 'Screenshot RepaintBoundary is not mounted yet.',
      });
    }
    return Response.ok(
      pngBytes,
      headers: const {
        'content-type': 'image/png',
        'cache-control': 'no-store',
      },
    );
  }

  Future<Response> _handleAction(Request request) async {
    final body = await _readJsonObject(request);
    final result = await _uiInspector.dispatchAction(
      body,
      navigatorKey: navigatorKey,
    );
    return _jsonResponse(200, result);
  }

  Future<Response> _handleDisplay(Request request) async {
    final body = await _readJsonObject(request);
    if (body['reset'] == true) {
      displayController.reset();
      return _jsonResponse(200, {
        'ok': true,
        ...displayController.toJson(),
      });
    }

    ThemeMode? nextThemeMode;
    if (body.containsKey('themeMode') && body['themeMode'] != null) {
      final rawTheme = body['themeMode'];
      if (rawTheme is! String) {
        return _jsonResponse(400, {
          'ok': false,
          'error': 'Field "themeMode" must be "light", "dark", or "system".',
        });
      }
      nextThemeMode = TestModeConfig.parseThemeMode(rawTheme);
      if (nextThemeMode == null) {
        return _jsonResponse(400, {
          'ok': false,
          'error': 'Invalid themeMode "$rawTheme". Expected light, dark, or system.',
        });
      }
    }

    double? nextTextScale;
    if (body.containsKey('textScaleFactor') && body['textScaleFactor'] != null) {
      final rawScale = body['textScaleFactor'];
      if (rawScale is num) {
        nextTextScale = rawScale.toDouble();
      } else {
        return _jsonResponse(400, {
          'ok': false,
          'error': 'Field "textScaleFactor" must be a number.',
        });
      }
    }

    try {
      displayController.update(
        themeMode: nextThemeMode,
        textScaleFactor: nextTextScale,
      );
    } on ArgumentError catch (e) {
      return _jsonResponse(400, {
        'ok': false,
        'error': e.message?.toString() ?? e.toString(),
      });
    }

    return _jsonResponse(200, {
      'ok': true,
      ...displayController.toJson(),
    });
  }

  Response _handleGetErrors() {
    final summary = errorCollector.toSummaryJson();
    summary['overflows'] =
        errorCollector.overflowErrors.map((e) => e.toJson()).toList();
    return _jsonResponse(200, summary);
  }

  Response _handleResetErrors() {
    errorCollector.reset();
    return _jsonResponse(200, {
      'ok': true,
      'totalErrors': 0,
      'overflowCount': 0,
    });
  }

  Future<Response> _handleDbSummary() async {
    final db = databaseProvider?.call();
    if (db == null) {
      return _jsonResponse(503, {
        'ok': false,
        'error': 'Database is not initialized yet.',
      });
    }
    final summary = await buildReadOnlyDatabaseSummary(db);
    return _jsonResponse(200, summary);
  }

  Future<Map<String, Object?>> _readJsonObject(Request request) async {
    final raw = await request.readAsString();
    if (raw.trim().isEmpty) {
      return const <String, Object?>{};
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('Expected a JSON object.');
    }
    return decoded;
  }

  Response _jsonResponse(int statusCode, Map<String, Object?> body) {
    return Response(
      statusCode,
      body: jsonEncode(body),
      headers: const {
        'content-type': 'application/json; charset=utf-8',
        'cache-control': 'no-store',
      },
    );
  }
}
