import 'package:flutter/services.dart';

import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/platform_model.dart';

const String kOptionMobileRotationMode = 'mobile-rotation-mode';
const String kRotationModeAuto = 'auto';
const String kRotationModeSystem = 'system';
const String kRotationModePortrait = 'portrait';

const MethodChannel _kOrientationChannel = MethodChannel('rustdesk/orientation');

String normalizeMobileRotationMode(String? raw) {
  if (raw == kRotationModeSystem) return kRotationModeSystem;
  if (raw == kRotationModePortrait) return kRotationModePortrait;
  return kRotationModeAuto;
}

String getMobileRotationMode() {
  return normalizeMobileRotationMode(
    bind.mainGetLocalOption(key: kOptionMobileRotationMode),
  );
}

Future<void> applyMobileRotationMode(String mode) async {
  final normalized = normalizeMobileRotationMode(mode);
  if (normalized == kRotationModePortrait) {
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
  } else {
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
      DeviceOrientation.portraitDown,
    ]);
  }
  if (isIOS) {
    try {
      await _kOrientationChannel.invokeMethod<void>(
        'setRotationMode',
        normalized,
      );
    } catch (_) {}
  }
}

Future<void> setMobileRotationMode(String mode) async {
  final normalized = normalizeMobileRotationMode(mode);
  await bind.mainSetLocalOption(
    key: kOptionMobileRotationMode,
    value: normalized,
  );
  await applyMobileRotationMode(normalized);
}
