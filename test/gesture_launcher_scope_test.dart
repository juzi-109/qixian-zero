import 'package:cy_shine_music/core/ui/widgets/prism_environment.dart';
import 'package:cy_shine_music/features/shell/gesture_launcher_scope.dart';
import 'package:cy_shine_music/theme/liquid_glass_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

Future<void> _pinch(
  WidgetTester tester, {
  required double startLeft,
  required double startRight,
  required double endLeft,
  required double endRight,
  double y = 350,
}) async {
  final left = await tester.startGesture(Offset(startLeft, y), pointer: 11);
  final right = await tester.startGesture(Offset(startRight, y), pointer: 12);
  await tester.pump();
  await left.moveTo(Offset(endLeft, y));
  await right.moveTo(Offset(endRight, y));
  await tester.pump(const Duration(milliseconds: 16));
  final extra = endLeft < startLeft ? -12.0 : 12.0;
  await left.moveTo(Offset(endLeft + extra, y));
  await right.moveTo(Offset(endRight - extra, y));
  await tester.pump(const Duration(milliseconds: 16));
  await left.up();
  await right.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('pinch opens, blank tap closes, inward pinch also closes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: GestureLauncherScope(child: SizedBox.expand())),
        ),
      ),
    );

    await _pinch(
      tester,
      startLeft: 130,
      startRight: 270,
      endLeft: 80,
      endRight: 320,
    );
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsOneWidget,
    );

    await tester.tapAt(const Offset(12, 740));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsNothing,
    );

    await _pinch(
      tester,
      startLeft: 130,
      startRight: 270,
      endLeft: 80,
      endRight: 320,
    );
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsOneWidget,
    );

    await _pinch(
      tester,
      startLeft: 70,
      startRight: 330,
      endLeft: 150,
      endRight: 250,
    );
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'small pinch wins over a scrollable and one finger still scrolls',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: GestureLauncherScope(
                child: ListView.builder(
                  controller: controller,
                  itemExtent: 100,
                  itemCount: 30,
                  itemBuilder: (_, index) =>
                      SizedBox(height: 100, child: Text('row $index')),
                ),
              ),
            ),
          ),
        ),
      );
      expect(controller.offset, 0);
      await tester.dragFrom(const Offset(200, 600), const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(0));

      await _pinch(
        tester,
        startLeft: 130,
        startRight: 270,
        endLeft: 118,
        endRight: 282,
      );
      expect(
        find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('second finger still opens after the first starts a scroll', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: GestureLauncherScope(
              child: ListView.builder(
                controller: controller,
                itemExtent: 100,
                itemCount: 30,
                itemBuilder: (_, index) =>
                    SizedBox(height: 100, child: Text('row $index')),
              ),
            ),
          ),
        ),
      ),
    );
    final first = await tester.startGesture(
      const Offset(150, 600),
      pointer: 21,
    );
    await first.moveBy(const Offset(0, -35));
    await tester.pump(const Duration(milliseconds: 16));
    final second = await tester.startGesture(
      const Offset(250, 600),
      pointer: 22,
    );
    await tester.pump();
    await first.moveTo(const Offset(120, 600));
    await second.moveTo(const Offset(280, 600));
    await tester.pump(const Duration(milliseconds: 16));
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'short travel opens in either direction from wide and narrow grips',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: GestureLauncherScope(child: SizedBox.expand()),
            ),
          ),
        ),
      );

      for (final grip in [(40.0, 360.0), (100.0, 180.0)]) {
        for (final outward in [true, false]) {
          final direction = outward ? -1.0 : 1.0;
          final left = await tester.startGesture(
            Offset(grip.$1, 350),
            pointer: 31,
          );
          final right = await tester.startGesture(
            Offset(grip.$2, 350),
            pointer: 32,
          );
          await tester.pump();
          await left.moveTo(Offset(grip.$1 + direction * 6, 350));
          await right.moveTo(Offset(grip.$2 - direction * 6, 350));
          await tester.pump(const Duration(milliseconds: 16));
          await left.up();
          await right.up();
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
            findsOneWidget,
            reason:
                'grip $grip should open with only 12px ${outward ? 'outward' : 'inward'} travel',
          );
          await tester.tapAt(const Offset(12, 740));
          await tester.pumpAndSettle();
        }
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('all nine cards dispatch their intended action', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final dispatched = <LauncherAction>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: GestureLauncherScope(
              onAction: dispatched.add,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );

    for (final action in LauncherAction.values) {
      await _pinch(
        tester,
        startLeft: 130,
        startRight: 270,
        endLeft: 80,
        endRight: 320,
      );
      final card = find.byKey(ValueKey('launcher-card-${action.name}'));
      expect(card.hitTestable(), findsOneWidget);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(dispatched.last, action);
      expect(
        find.byKey(ValueKey('launcher-card-${action.name}')).hitTestable(),
        findsNothing,
      );
    }
    expect(dispatched, LauncherAction.values);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pinch scales the launcher with the fingers and snaps back', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: GestureLauncherScope(child: SizedBox.expand())),
        ),
      ),
    );

    Finder launcherFade() => find
        .descendant(
          of: find.byType(GestureLauncherScope),
          matching: find.byType(FadeTransition),
        )
        .first;

    // Slight spread: the overlay becomes partially visible while held, but is
    // not interactive until the release commits it.
    final left = await tester.startGesture(const Offset(130, 350), pointer: 41);
    final right = await tester.startGesture(
      const Offset(270, 350),
      pointer: 42,
    );
    await tester.pump();
    await left.moveBy(const Offset(-3, 0));
    await right.moveBy(const Offset(3, 0));
    await tester.pump(const Duration(milliseconds: 16));
    final partial = tester.widget<FadeTransition>(launcherFade()).opacity.value;
    expect(partial, greaterThan(0));
    expect(partial, lessThan(1));
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsNothing,
    );
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsNothing,
    );

    // A larger pinch follows further and commits open on release.
    final l2 = await tester.startGesture(const Offset(130, 350), pointer: 43);
    final r2 = await tester.startGesture(const Offset(270, 350), pointer: 44);
    await tester.pump();
    await l2.moveBy(const Offset(-10, 0));
    await r2.moveBy(const Offset(10, 0));
    await tester.pump(const Duration(milliseconds: 16));
    final mid = tester.widget<FadeTransition>(launcherFade()).opacity.value;
    expect(mid, greaterThan(partial));
    expect(mid, lessThan(1));
    await l2.moveBy(const Offset(-25, 0));
    await r2.moveBy(const Offset(25, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.widget<FadeTransition>(launcherFade()).opacity.value, 1);
    await l2.up();
    await r2.up();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('system back and blank touch dismiss the launcher', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: GestureLauncherScope(child: SizedBox.expand())),
        ),
      ),
    );

    await _pinch(
      tester,
      startLeft: 130,
      startRight: 270,
      endLeft: 80,
      endRight: 320,
    );
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsOneWidget,
    );
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsNothing,
    );

    await _pinch(
      tester,
      startLeft: 130,
      startRight: 270,
      endLeft: 80,
      endRight: 320,
    );
    // Blank space dismisses on touch down instead of waiting for a full tap.
    final blank = await tester.startGesture(const Offset(12, 740));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsNothing,
    );
    await blank.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('inward pinch on the blank scrim closes instead of reopening', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: GestureLauncherScope(child: SizedBox.expand())),
        ),
      ),
    );
    await _pinch(
      tester,
      startLeft: 130,
      startRight: 270,
      endLeft: 80,
      endRight: 320,
    );
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsOneWidget,
    );

    // Start below the grid, where the scrim's press-to-dismiss listener sees
    // the first finger before the pinch recognizer sees the second.
    await _pinch(
      tester,
      startLeft: 130,
      startRight: 270,
      endLeft: 170,
      endRight: 230,
      y: 740,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('launcher tiles use live glass when liquid glass is enabled', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PrismEnvironment(
              mode: LiquidGlassMode.standard,
              child: GestureLauncherScope(
                onAction: (_) {},
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
    await _pinch(
      tester,
      startLeft: 130,
      startRight: 270,
      endLeft: 80,
      endRight: 320,
    );
    expect(find.byType(prism.LiquidGlass), findsNWidgets(9));
    expect(find.byType(prism.LiquidGlassFade), findsOneWidget);
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
