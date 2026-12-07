import 'dart:async';

/// Pause after deleting composing characters on macOS before typing replacements.
const Duration kMacOsSoftKeyPostDeleteSettle = Duration(milliseconds: 35);

/// Per-keystroke hold and settle durations when emulating macOS USB HID keys.
class MacOsSoftKeyTiming {
  final Duration shiftSettle;
  final Duration keyHold;
  final Duration postReleaseCooldown;

  const MacOsSoftKeyTiming({
    required this.shiftSettle,
    required this.keyHold,
    required this.postReleaseCooldown,
  });
}

const Set<String> _kVietnameseImeTransformLetters = {
  'a',
  'd',
  'e',
  'f',
  'j',
  'o',
  'r',
  's',
  'w',
  'x',
  'z',
};

/// Returns true for single ASCII Telex/VNI transform keys (tone, diacritic, undo)
/// where macOS Vietnamese IMEs (such as UVieMac) inject replacement keystrokes.
bool isVietnameseImeTransformChar(String char) {
  if (char.length != 1) {
    return false;
  }
  final lower = char.toLowerCase();
  final code = lower.codeUnitAt(0);
  if (code >= 48 && code <= 57) {
    return true;
  }
  return _kVietnameseImeTransformLetters.contains(lower);
}

/// Returns USB HID keystroke timing tuned for macOS Vietnamese IMEs and Electron apps.
MacOsSoftKeyTiming macOsSoftKeyTimingForChar(String char) {
  if (isVietnameseImeTransformChar(char)) {
    return const MacOsSoftKeyTiming(
      shiftSettle: Duration(milliseconds: 18),
      keyHold: Duration(milliseconds: 55),
      postReleaseCooldown: Duration(milliseconds: 25),
    );
  }
  return const MacOsSoftKeyTiming(
    shiftSettle: Duration(milliseconds: 18),
    keyHold: Duration(milliseconds: 25),
    postReleaseCooldown: Duration(milliseconds: 15),
  );
}

/// Returns USB HID Backspace timing for macOS peers.
MacOsSoftKeyTiming macOsSoftKeyTimingForBackspace() {
  return const MacOsSoftKeyTiming(
    shiftSettle: Duration.zero,
    keyHold: Duration(milliseconds: 45),
    postReleaseCooldown: Duration(milliseconds: 25),
  );
}

/// Determines whether iOS soft keyboard input should wait for an ongoing IME
/// composition instead of immediately flushing diffed keystrokes to the peer.
bool shouldDeferIosSoftKeyboardComposing({
  required bool isPeerMacOS,
  required bool isComposingRangeValid,
  required int composingLength,
  required String subOldValue,
  required String newStr,
}) {
  if (!isComposingRangeValid) {
    return false;
  }
  final isAsciiOld = subOldValue.codeUnits.every((u) => u < 128);
  final isAsciiNew = newStr.codeUnits.every((u) => u < 128);
  if (isPeerMacOS && isAsciiOld && isAsciiNew) {
    return false;
  }
  return composingLength > newStr.length;
}

/// Serializes asynchronous soft-keyboard FFI calls in strict FIFO order so
/// concurrent worker threads do not reorder down/up/backspace/Shift keystrokes.
class SoftKeySerialQueue {
  Future<void> _tail = Future<void>.value();

  Future<void> enqueue(
    Future<void> Function() action, {
    bool Function()? shouldRun,
    void Function(Object error)? onError,
  }) {
    final next = _tail.then((_) async {
      if (shouldRun != null && !shouldRun()) {
        return;
      }
      try {
        await action();
      } catch (e) {
        onError?.call(e);
      }
    });
    _tail = next;
    return next;
  }
}
