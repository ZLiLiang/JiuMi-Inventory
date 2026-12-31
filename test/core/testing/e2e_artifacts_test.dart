import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/testing/test_error_collector.dart';
import 'package:material_ui/material_ui.dart';

import '../../../integration_test/support/e2e_artifacts.dart';

void main() {
  group('E2eArtifactWriter', () {
    testWidgets(
      'captures valid PNG screenshot from RepaintBoundary and writes error_summary JSON/TXT',
      (tester) async {
        final tempDir = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_e2e_artifacts_test_'),
        ))!;
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: RepaintBoundary(
              key: boundaryKey,
              child: const ColoredBox(
                color: Color(0xFF1E88E5),
                child: SizedBox(width: 200, height: 120),
              ),
            ),
          ),
        );
        await tester.pump();

        final writer = (await tester.runAsync(
          () => E2eArtifactWriter.create(
            runName: 'journey_1_test',
            platformTag: 'windows',
            explicitBaseDir: tempDir.path,
          ),
        ))!;

        final shot = (await tester.runAsync(
          () => writer.captureRepaintBoundaryPng(
            boundaryKey: boundaryKey,
            stepName: 'After Create Style',
          ),
        ))!;

        expect(shot.fileName, '01_windows_after_create_style.png');
        final pngFile = File(shot.filePath);
        expect(await tester.runAsync(pngFile.exists), isTrue);
        final pngBytes = (await tester.runAsync(pngFile.readAsBytes))!;
        // PNG magic signature: 89 50 4E 47 0D 0A 1A 0A
        expect(
          pngBytes.sublist(0, 8),
          equals(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
        );

        final collector = TestErrorCollector();
        final report = (await tester.runAsync(
          () => writer.writeErrorSummary(
            collector,
            metadata: const {'journey': 'journey_1'},
          ),
        ))!;

        final jsonFile = File(report.errorSummaryJsonPath);
        final txtFile = File(report.errorSummaryTextPath);
        expect(await tester.runAsync(jsonFile.exists), isTrue);
        expect(await tester.runAsync(txtFile.exists), isTrue);

        final decoded =
            jsonDecode((await tester.runAsync(jsonFile.readAsString))!)
                as Map<String, Object?>;
        expect(decoded['p0Passed'], isTrue);
        expect(decoded['totalErrors'], 0);
        expect(decoded['overflowCount'], 0);
        expect(
          (decoded['screenshots'] as List<Object?>),
          hasLength(1),
        );
      },
    );
  });
}
