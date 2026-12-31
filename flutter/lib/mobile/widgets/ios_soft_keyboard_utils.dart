import 'dart:async';

/// Local option key controlling UVieMac/Electron keystroke pacing on macOS peers.
const String kOptionMacOsImePacing = 'macos-ime-pacing';

/// Clean whitespace sentinel for iOS soft keyboard input buffering.
/// Spaces provide a natural word boundary for Vietnamese Telex/VNI keyboards
/// without gluing digits onto the first typed word.
const String kIosSoftKeyboardSentinel = '                                ';

/// Pause after deleting composing characters on macOS before typing replacements.
const Duration kMacOsSoftKeyPostDeleteSettle = Duration(milliseconds: 40);

/// Pure diff result for soft keyboard text changes.
class SoftKeyboardTextDiff {
  final int deleteCount;
  final String insertedText;

  const SoftKeyboardTextDiff({
    required this.deleteCount,
    required this.insertedText,
  });
}

/// Guards against rogue selection jumps in the hidden iOS text buffer replaying
/// dozens of stale backspaces into remote address bars or editors.
SoftKeyboardTextDiff clampSoftKeyboardDiff(
  SoftKeyboardTextDiff diff, {
  int maxDelete = 16,
}) {
  if (diff.deleteCount <= maxDelete) {
    return diff;
  }
  return SoftKeyboardTextDiff(
    deleteCount: 0,
    insertedText: diff.insertedText,
  );
}

/// Computes the prefix diff between [oldValue] and [newValue] without relying
/// on any sentinel character such as `'1'`.
SoftKeyboardTextDiff diffSoftKeyboardText(String oldValue, String newValue) {
  if (oldValue == newValue) {
    return const SoftKeyboardTextDiff(deleteCount: 0, insertedText: '');
  }
  var common = 0;
  final minLen = oldValue.length < newValue.length
      ? oldValue.length
      : newValue.length;
  while (common < minLen && oldValue.codeUnitAt(common) == newValue.codeUnitAt(common)) {
    common++;
  }
  final deleteCount = oldValue.length - common;
  final insertedText = newValue.substring(common);
  return SoftKeyboardTextDiff(
    deleteCount: deleteCount,
    insertedText: insertedText,
  );
}

/// Returns true when [text] contains only ASCII, Latin Extended, or Vietnamese
/// characters (including whitespace/punctuation at the boundary).
bool isLatinOrVietnameseText(String text) {
  for (final rune in text.runes) {
    if (rune <= 0x024F) continue;
    if (rune >= 0x1E00 && rune <= 0x1EFF) continue;
    if (rune == 0x2013 || rune == 0x2014 || rune == 0x2018 || rune == 0x2019 ||
        rune == 0x201C || rune == 0x201D || rune == 0x2026) {
      continue;
    }
    return false;
  }
  return true;
}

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

/// Returns true for single ASCII boundary characters where macOS Vietnamese IMEs
/// commit and potentially rewrite the composing word.
bool isVietnameseImeBoundaryChar(String char) {
  if (char.length != 1) {
    return false;
  }
  switch (char) {
    case ' ':
    case '\n':
    case '\t':
    case '.':
    case ',':
    case '!':
    case '?':
    case ';':
    case ':':
    case ')':
    case ']':
    case '}':
      return true;
    default:
      return false;
  }
}

/// Returns whether macOS Vietnamese IME pacing should be enabled.
bool shouldUseMacOsImePacing({
  required bool isPeerMacOS,
  String optionValue = 'Y',
}) {
  return isPeerMacOS && optionValue != 'N';
}

/// Returns USB HID keystroke timing tuned for macOS Vietnamese IMEs and Electron apps.
MacOsSoftKeyTiming macOsSoftKeyTimingForChar(String char) {
  if (isVietnameseImeTransformChar(char)) {
    return const MacOsSoftKeyTiming(
      shiftSettle: Duration(milliseconds: 16),
      keyHold: Duration(milliseconds: 28),
      postReleaseCooldown: Duration(milliseconds: 38),
    );
  }
  if (isVietnameseImeBoundaryChar(char)) {
    return const MacOsSoftKeyTiming(
      shiftSettle: Duration(milliseconds: 14),
      keyHold: Duration(milliseconds: 24),
      postReleaseCooldown: Duration(milliseconds: 36),
    );
  }
  return const MacOsSoftKeyTiming(
    shiftSettle: Duration(milliseconds: 14),
    keyHold: Duration(milliseconds: 18),
    postReleaseCooldown: Duration(milliseconds: 16),
  );
}

/// Returns USB HID Backspace timing for macOS peers.
MacOsSoftKeyTiming macOsSoftKeyTimingForBackspace() {
  return const MacOsSoftKeyTiming(
    shiftSettle: Duration.zero,
    keyHold: Duration(milliseconds: 30),
    postReleaseCooldown: Duration(milliseconds: 34),
  );
}

/// Determines whether iOS soft keyboard input should wait for an ongoing IME
/// composition instead of immediately flushing diffed keystrokes to the peer.
/// Only delegates non-Latin composing scripts (e.g. CJK); Latin/Latin-Extended
/// and Vietnamese text is always flushed immediately so diacritics never drop.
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
  if (isLatinOrVietnameseText(subOldValue) && isLatinOrVietnameseText(newStr)) {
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
