import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

void main() {
  testWidgets('glass fading in an opacity layer captures the scene behind', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    prism.LiquidGlassHost.debugLastCapture = null;

    await tester.pumpWidget(
      MaterialApp(
        home: prism.LiquidGlassScope(
          enabled: true,
          child: prism.LiquidGlassHost(
            enabled: true,
            child: Stack(
              children: [
                const Positioned.fill(child: ColoredBox(color: Colors.teal)),
                Positioned(
                  left: 40,
                  top: 40,
                  width: 120,
                  height: 48,
                  child: prism.LiquidGlassFade(
                    opacity: const AlwaysStoppedAnimation(0.5),
                    child: prism.LiquidGlass(
                      style: const prism.LiquidGlassStyle(
                        tint: Colors.transparent,
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final capture = prism.LiquidGlassHost.debugLastCapture;
    expect(capture, isNotNull);
    expect(capture!.panes, hasLength(1));
    final pane = capture.panes.first;
    final bytes = await tester.runAsync(
      () => pane.atlas.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    expect(bytes, isNotNull);
    final x = (pane.place.center.dx).round();
    final y = (pane.place.center.dy).round();
    final offset = (y * pane.atlas.width + x) * 4;
    // The capture reads the teal page below the fading layer, not the empty
    // transparent texture of the opacity layer itself.
    expect(bytes!.getUint8(offset + 3), greaterThan(200));
    expect(bytes.getUint8(offset + 1), greaterThan(100));
    expect(bytes.getUint8(offset), lessThan(80));
    expect(tester.takeException(), isNull);
  });
}
