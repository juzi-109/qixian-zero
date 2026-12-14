import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cy_shine_music/core/ui/drag_follow_page.dart';

void main() {
  testWidgets('back drag steers the page transition and pops past the reach', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () {
                  Navigator.of(context).push(
                    DragFollowPage<Object?>(
                      builder: (_) => const Scaffold(
                        body: Center(child: Text('detail-page')),
                      ),
                      transitionBuilder: (_, animation, _, child) =>
                          FadeTransition(opacity: animation, child: child),
                      transitionDuration: const Duration(milliseconds: 300),
                      reverseTransitionDuration: const Duration(
                        milliseconds: 300,
                      ),
                    ).createRoute(context),
                  );
                },
                child: const Text('open-detail'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open-detail'));
    await tester.pumpAndSettle();
    expect(find.text('detail-page'), findsOneWidget);

    // Part of the way across: the route follows the finger and stays open.
    final partial = await tester.startGesture(
      const Offset(120, 400),
      pointer: 41,
    );
    for (var i = 0; i < 10; i++) {
      await partial.moveBy(const Offset(12, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('detail-page'), findsOneWidget);
    // Mid-drag the transition is partway through its reverse (not settled
    // back to the start page yet).
    expect(
      tester
          .widget<FadeTransition>(
            find
                .ancestor(
                  of: find.text('detail-page'),
                  matching: find.byType(FadeTransition),
                )
                .first,
          )
          .opacity
          .value,
      lessThan(1),
    );
    await partial.up();
    await tester.pumpAndSettle();
    expect(find.text('detail-page'), findsOneWidget);

    // A drag past the dismiss reach pops the route.
    final full = await tester.startGesture(const Offset(40, 400), pointer: 42);
    for (var i = 0; i < 22; i++) {
      await full.moveBy(const Offset(14, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await full.up();
    await tester.pumpAndSettle();
    expect(find.text('detail-page'), findsNothing);
    expect(find.text('open-detail'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
