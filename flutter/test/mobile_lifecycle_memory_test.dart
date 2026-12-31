import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/gold_theme.dart';
import 'package:flutter_hbb/mobile/widgets/mobile_gesture_classifier.dart';
import 'package:flutter_hbb/mobile/widgets/precision_loupe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Widget lifecycle & memory safety', () {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets('GoldTheme widgets mount, toggle, and unmount cleanly ($brightness)',
          (tester) async {
        var toggled = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              body: Column(
                children: [
                  GoldSheetHeader(
                    title: 'Display & Quality',
                    subtitle: 'macOS - Display 1/2',
                    onClose: () {},
                  ),
                  GoldSectionCard(
                    title: 'Audio',
                    child: Column(
                      children: [
                        GoldSwitchRow(
                          title: 'Mute',
                          value: false,
                          onChanged: (v) => toggled = v,
                        ),
                        GoldActionTile(
                          icon: Icons.chat_bubble_outline_rounded,
                          label: 'Chat',
                          showBadge: true,
                          onTap: () {},
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        expect(find.text('Display & Quality'), findsOneWidget);
        await tester.tap(find.byType(Switch));
        expect(toggled, isTrue);

        // Rapid unmount should leave zero pending timers or exceptions.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('PrecisionLoupeOverlay handles null image and rapid lifecycle cleanly',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                PrecisionLoupeOverlay(
                  touchLocalPosition: Offset(180, 300),
                  remoteImage: null,
                  remoteRect: null,
                  canvasScale: 1.0,
                  canvasOffset: Offset.zero,
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });

    test('TwoFingerPointerTracker and AdaptiveScrollAccumulator reset cleanly', () {
      final tracker = TwoFingerPointerTracker();
      tracker.addPointer(1, const Offset(100, 100));
      tracker.addPointer(2, const Offset(200, 100));
      tracker.removePointer(1);
      expect(tracker.activeCount, 1);
      tracker.clear();
      expect(tracker.activeCount, 0);
      expect(tracker.focalDelta, Offset.zero);

      final acc = AdaptiveScrollAccumulator();
      acc.addFrame(delta: const Offset(0, 40), dtMs: 16);
      acc.reset();
      expect(acc.axisLock, ScrollAxisLock.free);
    });
  });
}
