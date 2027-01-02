import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/features/shared/sku_step_queue.dart';

const _kNow = 1700000000000;
const _kDeviceId = 'test-device-queue';

SkusData _sku(String id) => SkusData(
      id: id,
      styleId: 'style-1',
      color: '黑色',
      colorNorm: '黑色',
      size: 'L',
      sizeNorm: 'l',
      createdAt: _kNow,
      updatedAt: _kNow,
      updatedByDeviceId: _kDeviceId,
    );

SkuWithQuantity _entry(int quantity, {String id = 'sku-1'}) =>
    SkuWithQuantity(sku: _sku(id), onHandQuantity: quantity);

void main() {
  group('SkuStepQueue', () {
    test(
      'reconciles to refreshed persisted quantity on clean drain when parent sync arrived during final step (e.g. concurrent LAN sync)',
      () async {
        final displayed = <int>[];
        late SkuStepQueue queue;
        queue = SkuStepQueue(
          initialEntry: _entry(10),
          onDisplayChanged: displayed.add,
          onError: (error, _) => fail('Unexpected error: $error'),
        );

        final step1Completer = Completer<void>();
        final step2Completer = Completer<void>();
        var callCount = 0;

        Future<void> onStep(SkuWithQuantity entry, int step) {
          callCount++;
          if (callCount == 1) return step1Completer.future;
          return step2Completer.future;
        }

        // Queue two +1 steps: 10 -> 11 -> 12.
        queue.enqueueStep(1, onStep);
        queue.enqueueStep(1, onStep);
        expect(queue.displayedQuantity, 12);

        // Mid-queue parent refresh during step 1 (persisted = 11) must NOT
        // overwrite optimistic display 12.
        expect(queue.syncFromWidget(_entry(11)), isFalse);
        expect(queue.displayedQuantity, 12);
        step1Completer.complete();
        await Future<void>.delayed(Duration.zero);

        // During the final step, a concurrent LAN sync adds +5 so persisted = 17.
        // Mid-queue display stays 12 until the queue drains cleanly.
        expect(queue.syncFromWidget(_entry(17)), isFalse);
        expect(queue.displayedQuantity, 12);

        step2Completer.complete();
        await queue.waitForIdle();

        // Once drained cleanly, queue reconciles to the refreshed persisted value 17.
        expect(queue.confirmedQuantity, 17);
        expect(queue.displayedQuantity, 17);
        expect(displayed.last, 17);
      },
    );

    test(
      'preserves locally confirmed quantity on clean drain when no parent refresh arrived during final step',
      () async {
        final displayed = <int>[];
        final queue = SkuStepQueue(
          initialEntry: _entry(10),
          onDisplayChanged: displayed.add,
          onError: (error, _) => fail('Unexpected error: $error'),
        );

        final stepCompleter = Completer<void>();
        queue.enqueueStep(1, (_, _) => stepCompleter.future);
        expect(queue.displayedQuantity, 11);

        // Complete step without any parent syncFromWidget call (static prop).
        stepCompleter.complete();
        await queue.waitForIdle();

        expect(queue.confirmedQuantity, 11);
        expect(queue.displayedQuantity, 11);
        expect(displayed.last, 11);
      },
    );

    test(
      'waitForAllPending awaits all active draining queues (including disposed ones) and clears cleanly',
      () async {
        final completedSteps = <String>[];
        final c1 = Completer<void>();
        final c2 = Completer<void>();
        final c3 = Completer<void>();

        final queueA = SkuStepQueue(
          initialEntry: _entry(5, id: 'sku-a'),
          onDisplayChanged: (_) {},
          onError: (_, _) {},
        );
        final queueB = SkuStepQueue(
          initialEntry: _entry(8, id: 'sku-b'),
          onDisplayChanged: (_) {},
          onError: (_, _) {},
        );

        var aCalls = 0;
        queueA.enqueueStep(1, (entry, step) async {
          aCalls++;
          if (aCalls == 1) {
            await c1.future;
          } else {
            await c2.future;
          }
          completedSteps.add('${entry.sku.id}:$step');
        });
        queueA.enqueueStep(1, (entry, step) async {
          aCalls++;
          await c2.future;
          completedSteps.add('${entry.sku.id}:$step');
        });
        queueB.enqueueStep(-1, (entry, step) async {
          await c3.future;
          completedSteps.add('${entry.sku.id}:$step');
        });

        // Dispose queueA mid-drain to simulate widget unmount before DB close.
        queueA.dispose();

        var allDone = false;
        final waitFuture = SkuStepQueue.waitForAllPending().then((_) {
          allDone = true;
        });

        await Future<void>.delayed(Duration.zero);
        expect(allDone, isFalse);

        c1.complete();
        await Future<void>.delayed(Duration.zero);
        expect(allDone, isFalse);

        c3.complete();
        await Future<void>.delayed(Duration.zero);
        expect(allDone, isFalse);

        c2.complete();
        await waitFuture;

        expect(allDone, isTrue);
        expect(completedSteps, containsAll(['sku-a:1', 'sku-b:-1']));
        expect(completedSteps.where((e) => e == 'sku-a:1').length, 2);

        // Subsequent call returns immediately when no queues are active.
        await SkuStepQueue.waitForAllPending();
      },
    );
  });
}
