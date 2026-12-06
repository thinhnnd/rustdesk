import 'dart:async';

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
