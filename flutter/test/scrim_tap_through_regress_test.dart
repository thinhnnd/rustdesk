import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Reproduces the iPad tap-through bug: the tap that opens the panel builds a
// full-screen scrim under the pointer. With a GestureDetector scrim, the
// pointer-up of that same tap fires onTap and closes the panel immediately.
// A Listener scrim that ignores the opening pointer keeps the panel open,
// independent of how slow the tap is.
class Host extends StatefulWidget {
  const Host();

  @override
  State<Host> createState() => _HostState();
}

class _HostState extends State<Host> {
  String panel = '';
  int? openingPointerId;

  void _toggle() {
    setState(() => panel = 'action');
  }

  void _onScrimPointerDown(PointerDownEvent event) {
    if (openingPointerId == event.pointer) return;
    setState(() => panel = '');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (panel.isNotEmpty)
            Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _onScrimPointerDown,
              child: const ColoredBox(color: Colors.black26),
            ),
          Positioned(
            top: 10,
            left: 10,
            child: Listener(
              onPointerDown: (e) => openingPointerId = e.pointer,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggle,
                child: const Text('TOOLBAR-BTN'),
              ),
            ),
          ),
          if (panel.isNotEmpty) const Center(child: Text('PANEL')),
        ],
      ),
    );
  }
}

void main() {
  testWidgets(
      'the opening tap must not close the panel via the scrim, even when slow',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Host()));
    final btnCenter = tester.getCenter(find.text('TOOLBAR-BTN'));

    // Press and hold well past any time-based guard, then release.
    final gesture = await tester.startGesture(btnCenter);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('PANEL'), findsOneWidget);
  });

  testWidgets('a new tap on the scrim closes the panel', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Host()));
    await tester.tap(find.text('TOOLBAR-BTN'));
    await tester.pumpAndSettle();
    expect(find.text('PANEL'), findsOneWidget);

    // A distinct pointer going down on the scrim closes the panel.
    await tester.tapAt(const Offset(300, 500));
    await tester.pumpAndSettle();
    expect(find.text('PANEL'), findsNothing);
  });
}
