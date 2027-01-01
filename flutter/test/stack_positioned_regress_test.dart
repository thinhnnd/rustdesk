import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// A Positioned widget is only honored as a direct child of Stack. Wrapping a
// Positioned-returning builder in RepaintBoundary breaks the Stack layout and
// produces a blank screen. This test pins the correct structure.
Widget buildStack({required bool wrapInRepaintBoundary}) {
  final overlays = <Widget>[
    const Positioned.fill(child: ColoredBox(color: Colors.black26)),
    const Positioned(
      top: 10,
      left: 10,
      child: Text('toolbar-button'),
    ),
  ];
  return MaterialApp(
    home: Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: wrapInRepaintBoundary
            ? overlays.map((w) => RepaintBoundary(child: w)).toList()
            : overlays,
      ),
    ),
  );
}

void main() {
  testWidgets('Positioned overlays render as direct Stack children',
      (tester) async {
    await tester.pumpWidget(buildStack(wrapInRepaintBoundary: false));
    await tester.pumpAndSettle();
    expect(find.text('toolbar-button'), findsOneWidget);
    expect(
        tester.getTopLeft(find.text('toolbar-button')), const Offset(10, 10));
  });

  testWidgets('wrapping Positioned in RepaintBoundary breaks the layout',
      (tester) async {
    final errors = <Object>[];
    final prior = FlutterError.onError;
    FlutterError.onError = (details) => errors.add(details.exception);
    try {
      await tester.pumpWidget(buildStack(wrapInRepaintBoundary: true));
      await tester.pump();
      // The ParentDataWidget (Positioned) no longer applies because
      // RepaintBoundary is now the direct Stack child.
      expect(
          errors.whereType<FlutterError>().any((e) =>
              e.message.contains('Incorrect use of ParentDataWidget')),
          isTrue);
    } finally {
      FlutterError.onError = prior;
    }
  });
}
