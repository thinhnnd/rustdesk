import 'dart:ui';

import 'package:flutter_hbb/mobile/widgets/mobile_gesture_classifier.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TwoFingerPointerTracker', () {
    test('classifies asymmetric one-thumb-anchored pinch as zoom, not scroll', () {
      final tracker = TwoFingerPointerTracker();
      // Left thumb anchored near (150, 400), right index moves outward.
      tracker.addPointer(1, const Offset(150, 400));
      tracker.addPointer(2, const Offset(250, 400));
      tracker.updatePointer(1, const Offset(152, 400));
      tracker.updatePointer(2, const Offset(290, 400));

      expect(
        tracker.classify(isAtMinScale: false, scale: 1.5),
        TwoFingerIntent.zoom,
      );
    });

    test('classifies parallel vertical two-finger swipe as scroll', () {
      final tracker = TwoFingerPointerTracker();
      tracker.addPointer(1, const Offset(150, 400));
      tracker.addPointer(2, const Offset(250, 400));
      tracker.updatePointer(1, const Offset(152, 440));
      tracker.updatePointer(2, const Offset(248, 438));

      expect(
        tracker.classify(isAtMinScale: true, scale: 1.0),
        TwoFingerIntent.scroll,
      );
    });

    test('blocks inward pinch at min scale as minZoomBlocked', () {
      final tracker = TwoFingerPointerTracker();
      tracker.addPointer(1, const Offset(140, 400));
      tracker.addPointer(2, const Offset(260, 400));
      tracker.updatePointer(1, const Offset(160, 400));
      tracker.updatePointer(2, const Offset(240, 400));

      expect(
        tracker.classify(isAtMinScale: true, scale: 1.0),
        TwoFingerIntent.minZoomBlocked,
      );
    });

    test('stays undecided inside dead-zone', () {
      final tracker = TwoFingerPointerTracker();
      tracker.addPointer(1, const Offset(150, 400));
      tracker.addPointer(2, const Offset(250, 400));
      tracker.updatePointer(1, const Offset(153, 402));
      tracker.updatePointer(2, const Offset(253, 401));

      expect(
        tracker.classify(isAtMinScale: true, scale: 1.0),
        TwoFingerIntent.undecided,
      );
    });

    test('upgrades early scroll lock to zoom when fingers clearly spread', () {
      final tracker = TwoFingerPointerTracker();
      tracker.addPointer(1, const Offset(150, 400));
      tracker.addPointer(2, const Offset(250, 400));
      // Initial parallel move already happened; now fingers alternate oppositely.
      tracker.updatePointer(1, const Offset(128, 400));
      tracker.updatePointer(2, const Offset(300, 400));

      expect(
        tracker.shouldUpgradeScrollToZoom(
          isAtMinScale: false,
          elapsedSinceScrollStartMs: 90.0,
        ),
        isTrue,
      );
      expect(
        tracker.shouldUpgradeScrollToZoom(
          isAtMinScale: false,
          elapsedSinceScrollStartMs: 250.0,
        ),
        isFalse,
      );
    });
  });

  group('AdaptiveScrollAccumulator', () {
    test('locks vertical axis on dominant vertical swipe and preserves remainder', () {
      final acc = AdaptiveScrollAccumulator();
      var totalY = 0;
      var totalX = 0;
      for (var i = 0; i < 10; i++) {
        final (dx, dy) = acc.addFrame(
          delta: const Offset(2.0, 18.0),
          dtMs: 16.0,
        );
        totalX += dx;
        totalY += dy;
      }
      expect(acc.axisLock, ScrollAxisLock.vertical);
      expect(totalX, 0);
      expect(totalY, greaterThan(6));
    });

    test('locks horizontal axis and emits x steps', () {
      final acc = AdaptiveScrollAccumulator();
      var totalY = 0;
      var totalX = 0;
      for (var i = 0; i < 8; i++) {
        final (dx, dy) = acc.addFrame(
          delta: const Offset(-18.0, 2.0),
          dtMs: 16.0,
        );
        totalX += dx;
        totalY += dy;
      }
      expect(acc.axisLock, ScrollAxisLock.horizontal);
      expect(totalY, 0);
      expect(totalX, lessThan(-4));
    });

    test('naturalDirection inverts emitted scroll steps', () {
      final normal = AdaptiveScrollAccumulator();
      final natural = AdaptiveScrollAccumulator();
      var normalY = 0;
      var naturalY = 0;
      for (var i = 0; i < 6; i++) {
        final (_, ny) = normal.addFrame(
          delta: const Offset(0.0, 20.0),
          dtMs: 16.0,
          naturalDirection: false,
        );
        final (_, ry) = natural.addFrame(
          delta: const Offset(0.0, 20.0),
          dtMs: 16.0,
          naturalDirection: true,
        );
        normalY += ny;
        naturalY += ry;
      }
      expect(normalY, greaterThan(0));
      expect(naturalY, -normalY);
    });

    test('accelerates gain on faster swipe frames', () {
      final slow = AdaptiveScrollAccumulator();
      final fast = AdaptiveScrollAccumulator();
      var slowY = 0;
      var fastY = 0;
      for (var i = 0; i < 5; i++) {
        final (_, sy) = slow.addFrame(
          delta: const Offset(0.0, 6.0),
          dtMs: 32.0,
        );
        final (_, fy) = fast.addFrame(
          delta: const Offset(0.0, 36.0),
          dtMs: 8.0,
        );
        slowY += sy;
        fastY += fy;
      }
      expect(fastY, greaterThan(slowY * 2));
    });
  });
}
