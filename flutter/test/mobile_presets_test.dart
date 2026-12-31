import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/gold_theme.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/mobile/orientation_helper.dart';
import 'package:flutter_hbb/mobile/widgets/deskin_sheets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mobile FPS presets map to optimal relay-safe quality values', () {
    expect(mobileOptimalQualityForFps(kMobileFps30), kMobileBitrateQuality30Fps);
    expect(kMobileBitrateQuality30Fps, 65);
    expect(mobileOptimalQualityForFps(kMobileFps60), kMobileBitrateQuality60Fps);
    expect(kMobileBitrateQuality60Fps, 90);
    expect(
        kMobileBitrateQuality30Fps, inInclusiveRange(kMinQuality, kMaxQuality));
    expect(
        kMobileBitrateQuality60Fps, inInclusiveRange(kMinQuality, kMaxQuality));
  });

  test('normalizeMobileRotationMode supports auto, system, and portrait', () {
    expect(normalizeMobileRotationMode(kRotationModeAuto), kRotationModeAuto);
    expect(
        normalizeMobileRotationMode(kRotationModeSystem), kRotationModeSystem);
    expect(normalizeMobileRotationMode(kRotationModePortrait),
        kRotationModePortrait);
    expect(normalizeMobileRotationMode(''), kRotationModeAuto);
    expect(normalizeMobileRotationMode(null), kRotationModeAuto);
    expect(normalizeMobileRotationMode('invalid'), kRotationModeAuto);
  });

  testWidgets('Listener-wrapped Gold controls deliver taps without scrim leak',
      (tester) async {
    bool scrimTapped = false;
    bool switchValue = false;
    int actionTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => scrimTapped = true,
                child: const ColoredBox(color: Colors.black26),
              ),
              Center(
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) {},
                  child: Material(
                    color: Colors.white,
                    child: SizedBox(
                      width: 300,
                      child: GoldSectionCard(
                        title: 'Test',
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GoldSwitchRow(
                              title: 'Toggle Option',
                              value: switchValue,
                              onChanged: (v) => switchValue = v,
                            ),
                            GoldActionTile(
                              icon: Icons.touch_app_rounded,
                              label: 'Run Action',
                              onTap: () => actionTaps++,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('Toggle Option'));
    await tester.pump();
    expect(switchValue, isTrue);
    expect(scrimTapped, isFalse);

    await tester.tap(find.text('Run Action'));
    await tester.pump();
    expect(actionTaps, 1);
    expect(scrimTapped, isFalse);
  });
}
