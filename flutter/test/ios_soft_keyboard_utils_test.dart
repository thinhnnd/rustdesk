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

    test('defers non-Latin CJK composing when composingLength > newStr.length on macOS',
        () {
      expect(
        shouldDeferIosSoftKeyboardComposing(
          isPeerMacOS: true,
          isComposingRangeValid: true,
          composingLength: 3,
          subOldValue: '你好',
          newStr: '你',
        ),
        isTrue,
      );
    });

    test('never defers Latin or Vietnamese diacritics during composing', () {
      expect(
        shouldDeferIosSoftKeyboardComposing(
          isPeerMacOS: true,
          isComposingRangeValid: true,
          composingLength: 3,
          subOldValue: 'tôi',
          newStr: 'ô',
        ),
        isFalse,
      );
      expect(
        shouldDeferIosSoftKeyboardComposing(
          isPeerMacOS: false,
          isComposingRangeValid: true,
          composingLength: 3,
          subOldValue: 'tiếng',
          newStr: 'ế',
        ),
        isFalse,
      );
    });

    test('defers non-Latin composing on non-macOS peers during composing',
        () {
      expect(
        shouldDeferIosSoftKeyboardComposing(
          isPeerMacOS: false,
          isComposingRangeValid: true,
          composingLength: 3,
          subOldValue: 'こんにちは',
          newStr: 'こ',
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

      expect(transform.keyHold.inMilliseconds, greaterThanOrEqualTo(25));
      expect(
        transform.postReleaseCooldown.inMilliseconds,
        greaterThanOrEqualTo(30),
      );
      expect(transform.shiftSettle.inMilliseconds, greaterThan(0));

      expect(normal.keyHold, lessThan(transform.keyHold));
      expect(normal.postReleaseCooldown, lessThan(transform.postReleaseCooldown));
      expect(normal.shiftSettle.inMilliseconds, greaterThan(0));
    });

    test('gives word-boundary cooldown for macOS Vietnamese IME commits', () {
      final boundary = macOsSoftKeyTimingForChar(' ');
      final normal = macOsSoftKeyTimingForChar('t');
      expect(isVietnameseImeBoundaryChar(' '), isTrue);
      expect(isVietnameseImeBoundaryChar('.'), isTrue);
      expect(isVietnameseImeBoundaryChar('t'), isFalse);
      expect(
        boundary.postReleaseCooldown.inMilliseconds,
        greaterThanOrEqualTo(30),
      );
      expect(
        boundary.postReleaseCooldown.inMilliseconds,
        greaterThan(normal.postReleaseCooldown.inMilliseconds),
      );
    });

    test('configures backspace and post-delete settle timings', () {
      final backspace = macOsSoftKeyTimingForBackspace();
      expect(backspace.shiftSettle, Duration.zero);
      expect(backspace.keyHold.inMilliseconds, greaterThanOrEqualTo(25));
      expect(
        backspace.postReleaseCooldown.inMilliseconds,
        greaterThanOrEqualTo(30),
      );
      expect(
        kMacOsSoftKeyPostDeleteSettle.inMilliseconds,
        greaterThanOrEqualTo(35),
      );
    });
  });

  group('SoftKeyboardTextDiff', () {
    test('handles typing VNI transform digit 1 without sentinel collision', () {
      final base = '1' * 16;
      var cur = base;
      final emitted = <String>[];
      for (final ch in 'tieeng1'.split('')) {
        final next = '$cur$ch';
        final diff = diffSoftKeyboardText(cur, next);
        expect(diff.deleteCount, 0);
        emitted.add(diff.insertedText);
        cur = next;
      }
      expect(emitted.join(), 'tieeng1');
    });

    test('handles replacement and backspace across digit 1', () {
      final oldV = '111tieng1';
      final newV = '111tiếng';
      final rep = diffSoftKeyboardText(oldV, newV);
      expect(rep.deleteCount, 'eng1'.length);
      expect(rep.insertedText, 'ếng');

      final del = diffSoftKeyboardText(newV, '111tiến');
      expect(del.deleteCount, 1);
      expect(del.insertedText, '');
    });

    test('classifies Latin and Vietnamese vs CJK text', () {
      expect(isLatinOrVietnameseText('tiếng Việt 123'), isTrue);
      expect(isLatinOrVietnameseText('你好'), isFalse);
      expect(isLatinOrVietnameseText('こんにちは'), isFalse);
    });

    test('uses whitespace sentinel and clamps runaway delete counts', () {
      expect(kIosSoftKeyboardSentinel.trim(), isEmpty);
      expect(kIosSoftKeyboardSentinel.length, 32);

      const small = SoftKeyboardTextDiff(deleteCount: 4, insertedText: 'ế');
      expect(clampSoftKeyboardDiff(small).deleteCount, 4);
      expect(clampSoftKeyboardDiff(small).insertedText, 'ế');

      const runaway =
          SoftKeyboardTextDiff(deleteCount: 42, insertedText: 'abc');
      final clamped = clampSoftKeyboardDiff(runaway);
      expect(clamped.deleteCount, 0);
      expect(clamped.insertedText, 'abc');
    });
  });
}
