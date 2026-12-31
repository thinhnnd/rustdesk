import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/mobile/widgets/deskin_sheets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mobile FPS presets map to optimal relay-safe quality values', () {
    expect(mobileOptimalQualityForFps(kMobileFps30), kMobileBitrateQuality30Fps);
    expect(kMobileBitrateQuality30Fps, 65);
    expect(mobileOptimalQualityForFps(kMobileFps60), kMobileBitrateQuality60Fps);
    expect(kMobileBitrateQuality60Fps, 90);
    expect(kMobileBitrateQuality30Fps, inInclusiveRange(kMinQuality, kMaxQuality));
    expect(kMobileBitrateQuality60Fps, inInclusiveRange(kMinQuality, kMaxQuality));
  });
}
