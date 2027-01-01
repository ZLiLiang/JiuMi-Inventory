import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:jiumi_inventory/core/testing/ai_test_bridge_server.dart';
import 'package:jiumi_inventory/core/testing/ai_test_display_controller.dart';
import 'package:jiumi_inventory/core/testing/isolated_test_bootstrap.dart';
import 'package:jiumi_inventory/core/testing/test_error_collector.dart';
import 'package:jiumi_inventory/core/testing/test_mode_config.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';

class _RealHttpOverrides extends HttpOverrides {}

Future<({int statusCode, Map<String, String> headers, List<int> bodyBytes})>
    _sendHttp({
  required String method,
  required int port,
  required String path,
  Map<String, Object?>? jsonBody,
}) async {
  return HttpOverrides.runWithHttpOverrides(() async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:$port$path');
      final request = await client.openUrl(method, uri);
      if (jsonBody != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(jsonBody));
      }
      final response = await request.close();
      final bytes = await response.fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
      final headers = <String, String>{};
      response.headers.forEach((name, values) {
        headers[name.toLowerCase()] = values.join(', ');
      });
      return (
        statusCode: response.statusCode,
        headers: headers,
        bodyBytes: bytes,
      );
    } finally {
      client.close(force: true);
    }
  }, _RealHttpOverrides());
}

Map<String, Object?> _decodeJson(List<int> bytes) =>
    jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;

void main() {
  group('AiTestBridgeServer contract (HTTP + Gate + DB)', () {
    test('refuses to start when TestModeConfig.enabled is false', () async {
      final server = AiTestBridgeServer(
        config: const TestModeConfig(enabled: false, bridgePort: 0),
        errorCollector: TestErrorCollector(),
        displayController: AiTestDisplayController(),
        screenshotBoundaryKey: GlobalKey(),
      );

      await expectLater(server.start(), throwsStateError);
      expect(server.isRunning, isFalse);
      expect(server.boundPort, isNull);
    });

    test(
      'binds strictly to 127.0.0.1 and serves /health, /display, /errors, /errors/reset, and /db/summary against real on-disk SQLite',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'jiumi_bridge_db_test_',
        );
        final session = await bootstrapIsolatedTestSession(
          rootDir: tempDir.path,
          targetOs: TargetOs.windows,
        );
        final inventoryService = InventoryService(
          db: session.database,
          deviceId: session.deviceId,
        );
        final collector = TestErrorCollector();
        final displayController = AiTestDisplayController();
        final server = AiTestBridgeServer(
          config: TestModeConfig(
            enabled: true,
            dataDir: tempDir.path,
            targetPlatformOverride: TargetPlatform.windows,
            bridgePort: 0,
          ),
          errorCollector: collector,
          displayController: displayController,
          screenshotBoundaryKey: GlobalKey(),
          databaseProvider: () => session.database,
        );

        addTearDown(() async {
          await server.stop();
          await session.database.close();
          displayController.dispose();
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        await server.start();
        expect(server.isRunning, isTrue);
        expect(server.host, InternetAddress.loopbackIPv4.address);
        expect(server.host, '127.0.0.1');
        expect(server.boundPort, isNotNull);
        expect(server.boundPort!, greaterThan(0));
        final port = server.boundPort!;

        // 1. GET /health
        final healthResp = await _sendHttp(
          method: 'GET',
          port: port,
          path: '/health',
        );
        expect(healthResp.statusCode, 200);
        final health = _decodeJson(healthResp.bodyBytes);
        expect(health['status'], 'ok');
        expect(health['host'], '127.0.0.1');
        expect(health['port'], port);
        final testMode = health['testMode']! as Map<String, Object?>;
        expect(testMode['enabled'], isTrue);
        expect(testMode['dataDir'], tempDir.path);
        expect(testMode['themeMode'], 'system');
        expect(testMode['textScaleFactor'], 1.0);

        // 2. POST /display
        final displayResp = await _sendHttp(
          method: 'POST',
          port: port,
          path: '/display',
          jsonBody: {'themeMode': 'dark', 'textScaleFactor': 1.3},
        );
        expect(displayResp.statusCode, 200);
        final displayJson = _decodeJson(displayResp.bodyBytes);
        expect(displayJson['ok'], isTrue);
        expect(displayJson['themeMode'], 'dark');
        expect(displayJson['textScaleFactor'], 1.3);
        expect(displayController.themeMode, ThemeMode.dark);
        expect(displayController.textScaleFactor, 1.3);

        final badDisplayResp = await _sendHttp(
          method: 'POST',
          port: port,
          path: '/display',
          jsonBody: {'textScaleFactor': 9.9},
        );
        expect(badDisplayResp.statusCode, 400);

        // 3. GET /errors & POST /errors/reset
        collector.recordFlutterError(
          FlutterErrorDetails(
            exception: FlutterError('A RenderFlex overflowed by 42 pixels on the right.'),
            library: 'rendering library',
          ),
        );
        collector.recordPlatformError(
          StateError('Simulated async failure'),
          StackTrace.current,
        );
        final errorsResp = await _sendHttp(
          method: 'GET',
          port: port,
          path: '/errors',
        );
        expect(errorsResp.statusCode, 200);
        final errorsJson = _decodeJson(errorsResp.bodyBytes);
        expect(errorsJson['p0Passed'], isFalse);
        expect(errorsJson['totalErrors'], 2);
        expect(errorsJson['overflowCount'], 1);
        expect((errorsJson['overflows']! as List<Object?>), hasLength(1));

        final resetResp = await _sendHttp(
          method: 'POST',
          port: port,
          path: '/errors/reset',
        );
        expect(resetResp.statusCode, 200);
        final errorsAfterReset = _decodeJson(
          (await _sendHttp(method: 'GET', port: port, path: '/errors'))
              .bodyBytes,
        );
        expect(errorsAfterReset['p0Passed'], isTrue);
        expect(errorsAfterReset['totalErrors'], 0);
        expect(errorsAfterReset['overflowCount'], 0);

        // 4. GET /db/summary against real on-disk SQLite DB
        final created = await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'JM-BRIDGE-01',
          color: '黑色',
          size: 'L',
          quantity: 12,
          note: '桥接测试款',
        );
        await inventoryService.stepSkuQuantity(skuId: created.skuId, step: 3);

        final dbResp = await _sendHttp(
          method: 'GET',
          port: port,
          path: '/db/summary',
        );
        expect(dbResp.statusCode, 200);
        final dbJson = _decodeJson(dbResp.bodyBytes);
        expect(dbJson['schemaVersion'], session.database.schemaVersion);
        final counts = dbJson['counts']! as Map<String, Object?>;
        expect(counts['activeWarehouses'], 2);
        expect(counts['activeStyles'], 1);
        expect(counts['activeSkus'], 1);
        expect(counts['stockMovements'], 2);
        expect(counts['totalOnHandQuantity'], 15);

        final skus = dbJson['skus']! as List<Object?>;
        expect(skus, hasLength(1));
        final firstSku = skus.first! as Map<String, Object?>;
        expect(firstSku['itemCode'], 'JM-BRIDGE-01');
        expect(firstSku['color'], '黑色');
        expect(firstSku['size'], 'L');
        expect(firstSku['onHandQuantity'], 15);

        final movements = dbJson['recentStockMovements']! as List<Object?>;
        expect(movements, hasLength(2));
      },
    );
  });

  group('AiTestBridgeServer contract (Live Widget Tree, Screenshot & Actions)', () {
    testWidgets(
      'serves /tree, /screenshot PNG, /action (tap, enter_text, scroll, back), and live /display overrides',
      (tester) async {
        final boundaryKey = GlobalKey();
        final navigatorKey = GlobalKey<NavigatorState>();
        final displayController = AiTestDisplayController(
          initialThemeMode: ThemeMode.light,
        );
        final collector = TestErrorCollector();
        final server = AiTestBridgeServer(
          config: const TestModeConfig(enabled: true, bridgePort: 0),
          errorCollector: collector,
          displayController: displayController,
          screenshotBoundaryKey: boundaryKey,
          navigatorKey: navigatorKey,
        );

        await tester.runAsync(server.start);
        final port = server.boundPort!;

        var tapCount = 0;
        var lastEntered = '';
        final scrollController = ScrollController();

        try {

        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: ListenableBuilder(
              listenable: displayController,
              builder: (context, _) {
                return MaterialApp(
                  navigatorKey: navigatorKey,
                  theme: ThemeData.light(),
                  darkTheme: ThemeData.dark(),
                  themeMode: displayController.themeMode,
                  builder: (context, child) {
                    final mq = MediaQuery.of(context);
                    return MediaQuery(
                      data: mq.copyWith(
                        textScaler: TextScaler.linear(
                          displayController.textScaleFactor,
                        ),
                      ),
                      child: child ?? const SizedBox.shrink(),
                    );
                  },
                  home: Builder(
                    builder: (context) => Scaffold(
                      body: Column(
                        children: [
                          Text(
                            'Brightness:${Theme.of(context).brightness.name}',
                            key: const ValueKey('brightness_label'),
                          ),
                          Text(
                            'Scale:${MediaQuery.textScalerOf(context).scale(10).round()}',
                            key: const ValueKey('scale_label'),
                          ),
                          FilledButton(
                            key: const ValueKey('bridge_tap_btn'),
                            onPressed: () => tapCount++,
                            child: const Text('Tap Target'),
                          ),
                          TextField(
                            key: const ValueKey('bridge_input_field'),
                            onChanged: (v) => lastEntered = v,
                            decoration: const InputDecoration(
                              hintText: '输入测试货号',
                            ),
                          ),
                          FilledButton(
                            key: const ValueKey('bridge_push_route_btn'),
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const Scaffold(
                                    body: Center(
                                      child: Text(
                                        'Second Page',
                                        key: ValueKey('second_page_label'),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                            child: const Text('Open Second'),
                          ),
                          Expanded(
                            child: ListView.builder(
                              key: const ValueKey('bridge_scroll_list'),
                              controller: scrollController,
                              itemCount: 40,
                              itemBuilder: (_, i) => SizedBox(
                                height: 50,
                                child: Text('Row $i'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. GET /tree (including live Flutter semantics enabled by the bridge)
        final treeResp = (await tester.runAsync(
          () => _sendHttp(method: 'GET', port: port, path: '/tree'),
        ))!;
        expect(treeResp.statusCode, 200);
        final treeJson = _decodeJson(treeResp.bodyBytes);
        final nodes = (treeJson['nodes']! as List<Object?>)
            .cast<Map<String, Object?>>();
        expect(
          nodes.any((n) => n['key'] == 'bridge_tap_btn' && n['role'] == 'button'),
          isTrue,
        );
        expect(
          nodes.any(
            (n) => n['key'] == 'bridge_input_field' && n['role'] == 'text_field',
          ),
          isTrue,
        );
        final semantics = (treeJson['semantics']! as List<Object?>)
            .cast<Map<String, Object?>>();
        expect(treeJson['semanticsNodeCount'], greaterThan(0));
        expect(semantics, isNotEmpty);
        expect(
          semantics.any(
            (s) => s['label'] == 'Tap Target' && s['isButton'] == true,
          ),
          isTrue,
        );

        // 2. GET /screenshot
        final shotResp = (await tester.runAsync(
          () => _sendHttp(method: 'GET', port: port, path: '/screenshot'),
        ))!;
        expect(shotResp.statusCode, 200);
        expect(shotResp.headers['content-type'], contains('image/png'));
        expect(
          shotResp.bodyBytes.sublist(0, 8),
          equals(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
        );

        // 3. POST /action: tap by key & by text
        final tapByKeyResp = (await tester.runAsync(
          () => _sendHttp(
            method: 'POST',
            port: port,
            path: '/action',
            jsonBody: {'type': 'tap', 'key': 'bridge_tap_btn'},
          ),
        ))!;
        expect(tapByKeyResp.statusCode, 200);
        await tester.pump();
        expect(tapCount, 1);

        final tapByTextResp = (await tester.runAsync(
          () => _sendHttp(
            method: 'POST',
            port: port,
            path: '/action',
            jsonBody: {'type': 'tap', 'text': 'Tap Target'},
          ),
        ))!;
        expect(tapByTextResp.statusCode, 200);
        await tester.pump();
        expect(tapCount, 2);

        final tapNode = nodes.firstWhere((n) => n['key'] == 'bridge_tap_btn');
        final tapBounds = tapNode['bounds']! as Map<String, Object?>;
        final tapByCoordsResp = (await tester.runAsync(
          () => _sendHttp(
            method: 'POST',
            port: port,
            path: '/action',
            jsonBody: {
              'type': 'tap',
              'x': tapBounds['centerX'],
              'y': tapBounds['centerY'],
            },
          ),
        ))!;
        expect(tapByCoordsResp.statusCode, 200);
        await tester.pump();
        expect(tapCount, 3);

        // 4. POST /action: enter_text
        final enterTextResp = (await tester.runAsync(
          () => _sendHttp(
            method: 'POST',
            port: port,
            path: '/action',
            jsonBody: {
              'type': 'enter_text',
              'key': 'bridge_input_field',
              'value': 'JM-9001',
            },
          ),
        ))!;
        expect(enterTextResp.statusCode, 200);
        await tester.pump();
        expect(lastEntered, 'JM-9001');

        // 5. POST /action: scroll
        expect(scrollController.offset, 0.0);
        final scrollResp = (await tester.runAsync(
          () => _sendHttp(
            method: 'POST',
            port: port,
            path: '/action',
            jsonBody: {
              'type': 'scroll',
              'key': 'bridge_scroll_list',
              'dy': -240,
            },
          ),
        ))!;
        expect(scrollResp.statusCode, 200);
        await tester.pumpAndSettle();
        expect(scrollController.offset, greaterThan(0.0));

        // 6. POST /action: push route + back
        await tester.runAsync(
          () => _sendHttp(
            method: 'POST',
            port: port,
            path: '/action',
            jsonBody: {'type': 'tap', 'key': 'bridge_push_route_btn'},
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('second_page_label')), findsOneWidget);

        final backResp = (await tester.runAsync(
          () => _sendHttp(
            method: 'POST',
            port: port,
            path: '/action',
            jsonBody: {'type': 'back'},
          ),
        ))!;
        expect(backResp.statusCode, 200);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('second_page_label')), findsNothing);

        // 7. POST /display: dark mode + 1.3x textScaleFactor reflected live
        await tester.runAsync(
          () => _sendHttp(
            method: 'POST',
            port: port,
            path: '/display',
            jsonBody: {'themeMode': 'dark', 'textScaleFactor': 1.3},
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Brightness:dark'), findsOneWidget);
        expect(find.text('Scale:13'), findsOneWidget);
        } finally {
          await tester.runAsync(server.stop);
          scrollController.dispose();
          displayController.dispose();
        }
      },
    );

    testWidgets(
      'wires JiuMiInventoryApp root with screenshotBoundaryKey, displayController, and onActiveDatabaseChanged',
      (tester) async {
        final tempDir = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_bridge_root_app_'),
        ))!;
        final session = (await tester.runAsync(
          () => bootstrapIsolatedTestSession(
            rootDir: tempDir.path,
            targetOs: TargetOs.windows,
            disableBackgroundLanSyncHost: true,
          ),
        ))!;
        final boundaryKey = GlobalKey();
        final displayController = AiTestDisplayController(
          initialThemeMode: ThemeMode.light,
        );
        Object? observedDb;

        addTearDown(() async {
          await tester.runAsync(session.database.close);
          displayController.dispose();
          if (await tester.runAsync(tempDir.exists) == true) {
            await tester.runAsync(() => tempDir.delete(recursive: true));
          }
        });

        await tester.pumpWidget(
          JiuMiInventoryApp(
            sessionFuture: Future.value(session),
            targetPlatformOverride: TargetPlatform.windows,
            screenshotBoundaryKey: boundaryKey,
            displayController: displayController,
            onActiveDatabaseChanged: (db) => observedDb = db,
          ),
        );
        // Allow background SQLite isolate queries to resolve before settling UI.
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          if (observedDb != null &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty) {
            break;
          }
        }
        await tester.pump(const Duration(milliseconds: 100));

        expect(observedDb, same(session.database));
        expect(boundaryKey.currentContext, isNotNull);

        displayController.update(themeMode: ThemeMode.dark, textScaleFactor: 1.3);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final ctx = tester.element(find.byType(Scaffold).first);
        expect(Theme.of(ctx).brightness, Brightness.dark);
        expect(MediaQuery.textScalerOf(ctx).scale(10), closeTo(13.0, 0.01));
      },
    );
  });
}
