import 'dart:async';

import 'package:flutter_hbb/mobile/widgets/ios_soft_keyboard_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('shouldDeferIosSoftKeyboardComposing', () {
    test('does not defer ASCII typing on macOS peer during valid composing', () {
      expect(
        shouldDeferIosSoftKeyboardComposing(
          isPeerMacOS: true,
          isComposingRangeValid: true,
          composingLength: 3,
          subOldValue: 'to',
          newStr: 'i',
        ),
        isFalse,
      );
    });

    test('does not defer Backspace on macOS peer during valid ASCII composing',
        () {
      expect(
        shouldDeferIosSoftKeyboardComposing(
          isPeerMacOS: true,
          isComposingRangeValid: true,
          composingLength: 3,
          subOldValue: 'toi',
          newStr: '',
        ),
        isFalse,
      );
    });

    test('defers non-ASCII composing when composingLength > newStr.length on macOS',
        () {
      expect(
        shouldDeferIosSoftKeyboardComposing(
          isPeerMacOS: true,
          isComposingRangeValid: true,
          composingLength: 3,
          subOldValue: 'tôi',
          newStr: 'ô',
        ),
        isTrue,
      );
    });

    test('defers ASCII typing and Backspace on non-macOS peers during composing',
        () {
      expect(
        shouldDeferIosSoftKeyboardComposing(
          isPeerMacOS: false,
          isComposingRangeValid: true,
          composingLength: 3,
          subOldValue: 'to',
          newStr: 'i',
        ),
        isTrue,
      );
      expect(
        shouldDeferIosSoftKeyboardComposing(
          isPeerMacOS: false,
          isComposingRangeValid: true,
          composingLength: 3,
          subOldValue: 'toi',
          newStr: '',
        ),
        isTrue,
      );
    });

    test('never defers when composing range is invalid', () {
      expect(
        shouldDeferIosSoftKeyboardComposing(
          isPeerMacOS: false,
          isComposingRangeValid: false,
          composingLength: 4,
          subOldValue: 'tôi',
          newStr: '',
        ),
        isFalse,
      );
    });
  });

  group('SoftKeySerialQueue', () {
    test('strictly preserves FIFO order across slow and fast async actions',
        () async {
      final queue = SoftKeySerialQueue();
      final log = <String>[];
      final firstGate = Completer<void>();

      final f1 = queue.enqueue(() async {
        log.add('start-1');
        await firstGate.future;
        log.add('end-1');
      });
      final f2 = queue.enqueue(() async {
        log.add('run-2');
      });
      final f3 = queue.enqueue(() async {
        log.add('run-3');
      });

      await Future<void>.delayed(Duration.zero);
      expect(log, ['start-1']);

      firstGate.complete();
      await Future.wait([f1, f2, f3]);
      expect(log, ['start-1', 'end-1', 'run-2', 'run-3']);
    });

    test('continues processing subsequent actions after an error', () async {
      final queue = SoftKeySerialQueue();
      final log = <String>[];
      final errors = <Object>[];

      final f1 = queue.enqueue(
        () async {
          log.add('fail-1');
          throw StateError('boom');
        },
        onError: errors.add,
      );
      final f2 = queue.enqueue(() async {
        log.add('ok-2');
      });

      await Future.wait([f1, f2]);
      expect(log, ['fail-1', 'ok-2']);
      expect(errors, hasLength(1));
      expect(errors.single, isA<StateError>());
    });

    test('skips execution when shouldRun returns false', () async {
      final queue = SoftKeySerialQueue();
      var alive = true;
      final log = <String>[];
      final gate = Completer<void>();

      final f1 = queue.enqueue(() async {
        log.add('run-1');
        await gate.future;
      });
      final f2 = queue.enqueue(
        () async {
          log.add('run-2');
        },
        shouldRun: () => alive,
      );

      await Future<void>.delayed(Duration.zero);
      alive = false;
      gate.complete();
      await Future.wait([f1, f2]);
      expect(log, ['run-1']);
    });
  });

  group('macOS USB HID soft key timing', () {
    test('detects Telex and VNI Vietnamese transform characters', () {
      for (final ch in [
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
        'S',
        'W',
        '0',
        '1',
        '9',
      ]) {
        expect(
          isVietnameseImeTransformChar(ch),
          isTrue,
          reason: 'Expected $ch to be detected as transform char',
        );
      }

      for (final ch in ['', 't', 'h', 'i', 'n', ' ', '.', '!', 'to']) {
        expect(
          isVietnameseImeTransformChar(ch),
          isFalse,
          reason: 'Expected "$ch" not to be detected as transform char',
        );
      }
    });

    test('gives longer hold and cooldown for Vietnamese IME transform keys', () {
      final transform = macOsSoftKeyTimingForChar('s');
      final normal = macOsSoftKeyTimingForChar('t');

      expect(transform.keyHold.inMilliseconds, greaterThanOrEqualTo(50));
      expect(
        transform.postReleaseCooldown.inMilliseconds,
        greaterThanOrEqualTo(20),
      );
      expect(transform.shiftSettle.inMilliseconds, greaterThan(0));

      expect(normal.keyHold, lessThan(transform.keyHold));
      expect(normal.postReleaseCooldown, lessThan(transform.postReleaseCooldown));
      expect(normal.shiftSettle.inMilliseconds, greaterThan(0));
    });

    test('configures backspace and post-delete settle timings', () {
      final backspace = macOsSoftKeyTimingForBackspace();
      expect(backspace.shiftSettle, Duration.zero);
      expect(backspace.keyHold.inMilliseconds, greaterThanOrEqualTo(40));
      expect(
        backspace.postReleaseCooldown.inMilliseconds,
        greaterThanOrEqualTo(20),
      );
      expect(
        kMacOsSoftKeyPostDeleteSettle.inMilliseconds,
        greaterThanOrEqualTo(30),
      );
    });
  });
}
