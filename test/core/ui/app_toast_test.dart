import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/theme/app_theme.dart';
import 'package:jiumi_inventory/core/ui/app_toast.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('AppToast mobile top-pill reduced motion', () {
    testWidgets(
      'skips SlideTransition and FadeTransition when disableAnimations is true',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        late BuildContext capturedContext;
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              disableAnimations: true,
            ),
            child: MaterialApp(
              theme: AppTheme.light(platform: TargetPlatform.android),
              home: Scaffold(
                body: Builder(
                  builder: (context) {
                    capturedContext = context;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );

        showAppToast(capturedContext, '已保存库存');
        await tester.pump();

        final textFinder = find.text('已保存库存');
        expect(textFinder, findsOneWidget);
        expect(
          find.ancestor(of: textFinder, matching: find.byType(SlideTransition)),
          findsNothing,
        );
        expect(
          find.ancestor(of: textFinder, matching: find.byType(FadeTransition)),
          findsNothing,
        );

        await tester.pump(kToastInfoDuration + const Duration(milliseconds: 50));
        expect(find.text('已保存库存'), findsNothing);
      },
    );

    testWidgets(
      'uses SlideTransition and FadeTransition when disableAnimations is false',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        late BuildContext capturedContext;
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              disableAnimations: false,
            ),
            child: MaterialApp(
              theme: AppTheme.light(platform: TargetPlatform.android),
              home: Scaffold(
                body: Builder(
                  builder: (context) {
                    capturedContext = context;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );

        showAppToast(capturedContext, '已更新');
        await tester.pump();

        final textFinder = find.text('已更新');
        expect(textFinder, findsOneWidget);
        expect(
          find.ancestor(of: textFinder, matching: find.byType(SlideTransition)),
          findsOneWidget,
        );
        expect(
          find.ancestor(of: textFinder, matching: find.byType(FadeTransition)),
          findsOneWidget,
        );

        await tester.pump(kToastInfoDuration + const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(find.text('已更新'), findsNothing);
      },
    );
  });

  group('AppToast mobile top-pill idempotent dismissal', () {
    testWidgets(
      'replacing an active toast as its dismiss animation completes does not throw OverlayEntry assertion',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        late BuildContext capturedContext;
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              disableAnimations: false,
            ),
            child: MaterialApp(
              theme: AppTheme.light(platform: TargetPlatform.android),
              home: Scaffold(
                body: Builder(
                  builder: (context) {
                    capturedContext = context;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );

        showAppToast(
          capturedContext,
          'Toast A',
          duration: const Duration(milliseconds: 50),
        );
        await tester.pump();
        expect(find.text('Toast A'), findsOneWidget);

        // Replace Toast A before its OverlayEntry unmounts; Toast A's
        // OverlayEntry is marked removed, then the dismiss timer fires and
        // completes the reverse animation before the next frame unmounts it.
        showAppToast(
          capturedContext,
          'Toast B',
          duration: const Duration(milliseconds: 200),
        );
        await tester.pump(const Duration(milliseconds: 60));

        expect(tester.takeException(), isNull);
        expect(find.text('Toast B'), findsOneWidget);
        expect(find.text('Toast A'), findsNothing);

        // Allow Toast B to dismiss cleanly as well.
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Toast B'), findsNothing);
      },
    );

    testWidgets(
      'rapid consecutive same-frame toasts replace cleanly without leaking entries or throwing',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        late BuildContext capturedContext;
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              disableAnimations: true,
            ),
            child: MaterialApp(
              theme: AppTheme.light(platform: TargetPlatform.android),
              home: Scaffold(
                body: Builder(
                  builder: (context) {
                    capturedContext = context;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );

        // Fire two toasts in the same frame before the first entry mounts.
        showAppToast(
          capturedContext,
          'Toast 1',
          duration: const Duration(milliseconds: 50),
        );
        showAppToast(
          capturedContext,
          'Toast 2',
          duration: const Duration(milliseconds: 50),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.text('Toast 1'), findsNothing);
        expect(find.text('Toast 2'), findsOneWidget);

        // Replace Toast 2 right before its reduced-motion timer fires.
        showAppToast(
          capturedContext,
          'Toast 3',
          duration: const Duration(milliseconds: 120),
        );
        await tester.pump(const Duration(milliseconds: 60));

        expect(tester.takeException(), isNull);
        expect(find.text('Toast 2'), findsNothing);
        expect(find.text('Toast 3'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.takeException(), isNull);
        expect(find.text('Toast 3'), findsNothing);
      },
    );
  });

  group('AppToast desktop SnackBar error styling', () {
    testWidgets(
      'distinguishes isError: true with destructive tint, foreground, and error icon in light mode',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        late BuildContext capturedContext;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(platform: TargetPlatform.windows),
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  capturedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );

        showAppToast(capturedContext, '常规提示');
        await tester.pumpAndSettle();

        final infoSnackBar = tester.widget<SnackBar>(find.byType(SnackBar));
        expect(infoSnackBar.backgroundColor, isNot(AppTokens.light.destructiveTint));
        expect(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.byIcon(Icons.error_outline),
          ),
          findsNothing,
        );

        showAppToast(capturedContext, '保存失败：库存不足', isError: true);
        await tester.pumpAndSettle();

        final errorSnackBar = tester.widget<SnackBar>(find.byType(SnackBar));
        expect(errorSnackBar.backgroundColor, AppTokens.light.destructiveTint);
        expect(errorSnackBar.backgroundColor, isNot(infoSnackBar.backgroundColor));

        final errorIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.byIcon(Icons.error_outline),
          ),
        );
        expect(errorIcon.color, AppTokens.light.onDestructiveTint);

        final errorText = tester.widget<Text>(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.text('保存失败：库存不足'),
          ),
        );
        expect(errorText.style?.color, AppTokens.light.onDestructiveTint);
      },
    );

    testWidgets(
      'distinguishes isError: true with dark destructive tokens and error icon in dark mode',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        late BuildContext capturedContext;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(platform: TargetPlatform.windows),
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  capturedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );

        showAppToast(capturedContext, '同步失败', isError: true);
        await tester.pumpAndSettle();

        final errorSnackBar = tester.widget<SnackBar>(find.byType(SnackBar));
        expect(errorSnackBar.backgroundColor, AppTokens.dark.destructiveTint);

        final errorIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.byIcon(Icons.error_outline),
          ),
        );
        expect(errorIcon.color, AppTokens.dark.onDestructiveTint);

        final errorText = tester.widget<Text>(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.text('同步失败'),
          ),
        );
        expect(errorText.style?.color, AppTokens.dark.onDestructiveTint);
      },
    );

    for (final brightness in Brightness.values) {
      testWidgets(
        'styles error SnackBarAction with onDestructiveTint for WCAG >= 4.5:1 contrast in ${brightness.name} mode',
        (tester) async {
          tester.view.physicalSize = const Size(1280, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final expectedTokens = brightness == Brightness.dark
              ? AppTokens.dark
              : AppTokens.light;
          final theme = brightness == Brightness.dark
              ? AppTheme.dark(platform: TargetPlatform.windows)
              : AppTheme.light(platform: TargetPlatform.windows);

          late BuildContext capturedContext;
          var actionTapped = false;
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Builder(
                  builder: (context) {
                    capturedContext = context;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          );

          showAppToast(
            capturedContext,
            '导出失败',
            isError: true,
            action: SnackBarAction(
              key: const Key('error_retry_action'),
              label: '重试',
              onPressed: () => actionTapped = true,
            ),
          );
          await tester.pumpAndSettle();

          final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
          expect(snackBar.backgroundColor, expectedTokens.destructiveTint);
          expect(snackBar.action, isNotNull);
          expect(snackBar.action!.key, const Key('error_retry_action'));
          expect(snackBar.action!.label, '重试');
          expect(snackBar.action!.textColor, expectedTokens.onDestructiveTint);

          // Verify WCAG AA (>= 4.5:1) contrast ratio between action text and error background.
          final fgLum = snackBar.action!.textColor!.computeLuminance();
          final bgLum = snackBar.backgroundColor!.computeLuminance();
          final lighter = fgLum > bgLum ? fgLum : bgLum;
          final darker = fgLum > bgLum ? bgLum : fgLum;
          final contrastRatio = (lighter + 0.05) / (darker + 0.05);
          expect(contrastRatio, greaterThanOrEqualTo(4.5));

          await tester.tap(find.byKey(const Key('error_retry_action')));
          await tester.pumpAndSettle();
          expect(actionTapped, isTrue);
        },
      );
    }
  });
}
