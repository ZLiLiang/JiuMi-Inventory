import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/testing/test_error_collector.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('TestErrorCollector', () {
    test('attaches, captures FlutterError and RenderFlex overflow, and restores handlers on detach', () {
      final previousFlutterHandler = FlutterError.onError;
      final previousPlatformHandler = PlatformDispatcher.instance.onError;

      final collector = TestErrorCollector();
      expect(collector.isAttached, isFalse);
      expect(collector.hasErrors, isFalse);

      collector.attach(forwardToPreviousHandlers: false);
      expect(collector.isAttached, isTrue);

      try {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: StateError('boom in widget'),
            library: 'widgets library',
            context: ErrorDescription('during build'),
          ),
        );
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: FlutterError(
              'A RenderFlex overflowed by 42 pixels on the right.',
            ),
            library: 'rendering library',
          ),
        );

        expect(collector.hasErrors, isTrue);
        expect(collector.errors, hasLength(2));
        expect(collector.errors[0].kind, CapturedErrorKind.flutterError);
        expect(collector.errors[0].message, contains('boom in widget'));
        expect(collector.errors[1].kind, CapturedErrorKind.renderFlexOverflow);
        expect(collector.hasOverflowErrors, isTrue);
        expect(collector.overflowErrors, hasLength(1));

        final summary = collector.toSummaryJson(runName: 'unit_test');
        expect(summary['runName'], 'unit_test');
        expect(summary['totalErrors'], 2);
        expect(summary['overflowCount'], 1);
        expect(summary['p0Passed'], isFalse);

        expect(
          () => collector.assertNoP0Errors(context: 'unit_test'),
          throwsA(isA<StateError>()),
        );

        collector.reset();
        expect(collector.hasErrors, isFalse);
        expect(collector.hasOverflowErrors, isFalse);
        expect(() => collector.assertNoP0Errors(), returnsNormally);
      } finally {
        collector.detach();
      }

      expect(collector.isAttached, isFalse);
      expect(FlutterError.onError, same(previousFlutterHandler));
      expect(PlatformDispatcher.instance.onError, same(previousPlatformHandler));
    });

    test('captures uncaught PlatformDispatcher async errors', () {
      final collector = TestErrorCollector();
      collector.attach(forwardToPreviousHandlers: false);
      try {
        final handled = PlatformDispatcher.instance.onError!(
          ArgumentError('async failure'),
          StackTrace.current,
        );
        expect(handled, isTrue);
        expect(collector.errors, hasLength(1));
        expect(collector.errors.single.kind, CapturedErrorKind.platformAsyncError);
        expect(collector.errors.single.message, contains('async failure'));
        expect(collector.formatSummaryText(runName: 'async'), contains('async failure'));
      } finally {
        collector.detach();
      }
    });

    testWidgets('detects real RenderFlex overflowed from widget layout', (
      tester,
    ) async {
      final collector = TestErrorCollector();
      collector.attach(forwardToPreviousHandlers: false);
      try {
        await tester.pumpWidget(
          const Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: SizedBox(
                width: 40,
                child: Row(
                  children: [
                    SizedBox(width: 100, height: 20),
                  ],
                ),
              ),
            ),
          ),
        );
      } finally {
        collector.detach();
      }

      expect(collector.hasOverflowErrors, isTrue);
      expect(collector.overflowErrors, isNotEmpty);
      expect(
        collector.overflowErrors.first.message,
        contains('RenderFlex overflowed'),
      );
    });
  });
}
