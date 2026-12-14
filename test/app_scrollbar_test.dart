import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cy_shine_music/core/ui/app_scrollbar.dart';

Future<void> _revealScrollbar(WidgetTester tester) async {
  final gesture = await tester.startGesture(
    const Offset(250, 500),
    pointer: 11,
  );
  for (var i = 0; i < 5; i++) {
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await tester.pump(const Duration(milliseconds: 50));
}

int _thumbHitSpan() {
  var span = 0;
  for (var y = 0.0; y < 800; y += 1) {
    if (isPointerOverAppScrollbarThumb(
      Offset(488, y),
      PointerDeviceKind.touch,
    )) {
      span++;
    }
  }
  return span;
}

void main() {
  testWidgets('scrollbar thumb stays compact when content barely overflows', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppScrollbar(
            controller: controller,
            child: ListView.builder(
              controller: controller,
              itemExtent: 90,
              itemCount: 12,
              itemBuilder: (_, index) =>
                  SizedBox(height: 90, child: Text('行 $index')),
            ),
          ),
        ),
      ),
    );

    await _revealScrollbar(tester);
    expect(controller.offset, greaterThan(0));
    // Content is 1080px in an 800px viewport; the thumb is now a fixed 56px
    // long (+ 48px interactive padding on both ends), independent of overflow.
    final span = _thumbHitSpan();
    expect(span, greaterThanOrEqualTo(56));
    expect(span, lessThanOrEqualTo(56 + 48 + 2));

    // The compact thumb still drags the list.
    final before = controller.offset;
    final thumbY = _firstThumbHitY();
    final thumbGesture = await tester.startGesture(
      Offset(488, thumbY + 20),
      pointer: 12,
    );
    for (var i = 0; i < 5; i++) {
      await thumbGesture.moveBy(const Offset(0, 4));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await thumbGesture.up();
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.offset, greaterThan(before));
  });

  testWidgets('scrollbar hides again after scrolling stops', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppScrollbar(
            controller: controller,
            child: ListView.builder(
              controller: controller,
              itemExtent: 90,
              itemCount: 40,
              itemBuilder: (_, index) =>
                  SizedBox(height: 90, child: Text('行 $index')),
            ),
          ),
        ),
      ),
    );
    await _revealScrollbar(tester);
    expect(_thumbHitSpan(), greaterThan(0));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(_thumbHitSpan(), 0);
  });
}

double _firstThumbHitY() {
  for (var y = 0.0; y < 800; y += 1) {
    if (isPointerOverAppScrollbarThumb(
      Offset(488, y),
      PointerDeviceKind.touch,
    )) {
      return y;
    }
  }
  return 0;
}
