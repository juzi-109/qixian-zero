import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'package:cy_shine_music/features/settings/widgets/settings_sheet.dart';
import 'package:cy_shine_music/theme/app_theme.dart';

import 'helpers/prism_test_environment.dart';

void main() {
  Future<void> pumpHost(
    WidgetTester tester, {
    required WidgetBuilder body,
  }) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: buildPrismTestEnvironment,
        theme: AppTheme.light(),
        home: Scaffold(body: Builder(builder: body)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('menu dismisses when dragging the blank area', (tester) async {
    var picked = false;
    await pumpHost(
      tester,
      body: (context) => Center(
        child: prism.PopupAnchor(
          targetBuilder: (open) =>
              prism.TextButton(onPressed: open, child: const Text('打开菜单')),
          popupBuilder: (_) => prism.PopupMenu(
            items: [
              prism.PopupMenuItem(
                label: '菜单项',
                executeImmediately: true,
                onPressed: () => picked = true,
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开菜单'));
    await tester.pumpAndSettle();
    expect(find.byType(prism.PopupMenu), findsOneWidget);

    // Press and drag across the blank area without lifting; a tap-only barrier
    // would cancel and leave the menu open.
    final drag = await tester.startGesture(const Offset(24, 24));
    await drag.moveBy(const Offset(0, 160));
    await drag.up();
    await tester.pumpAndSettle();

    expect(find.byType(prism.PopupMenu), findsNothing);
    expect(picked, isFalse);

    // Pressing the menu itself still picks its item.
    await tester.tap(find.text('打开菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('菜单项'));
    await tester.pumpAndSettle();
    expect(picked, isTrue);
    expect(find.byType(prism.PopupMenu), findsNothing);
  });

  testWidgets('sheet dismisses when dragging outside it', (tester) async {
    await pumpHost(
      tester,
      body: (context) => Center(
        child: TextButton(
          onPressed: () => showSettingsSheet<void>(
            context: context,
            builder: (_) => const Center(child: Text('设置弹层内容')),
          ),
          child: const Text('打开弹层'),
        ),
      ),
    );

    await tester.tap(find.text('打开弹层'));
    await tester.pumpAndSettle();
    expect(find.text('设置弹层内容'), findsOneWidget);

    // Pressing inside the sheet itself keeps it open.
    await tester.tap(find.text('设置弹层内容'));
    await tester.pumpAndSettle();
    expect(find.text('设置弹层内容'), findsOneWidget);

    // The blank scrim above the sheet: drag there instead of tapping it.
    final drag = await tester.startGesture(const Offset(200, 80));
    await drag.moveBy(const Offset(0, 140));
    await drag.up();
    await tester.pumpAndSettle();

    expect(find.text('设置弹层内容'), findsNothing);
  });

  testWidgets('dialog dismisses when dragging outside it', (tester) async {
    await pumpHost(
      tester,
      body: (context) => Center(
        child: TextButton(
          onPressed: () => showSettingsDialog<void>(
            context: context,
            builder: (_) => const prism.AlertDialog(title: '设置对话框'),
          ),
          child: const Text('打开对话框'),
        ),
      ),
    );

    await tester.tap(find.text('打开对话框'));
    await tester.pumpAndSettle();
    expect(find.text('设置对话框'), findsOneWidget);

    // Pressing the dialog body does not dismiss it.
    await tester.tap(find.text('设置对话框'));
    await tester.pumpAndSettle();
    expect(find.text('设置对话框'), findsOneWidget);

    final drag = await tester.startGesture(const Offset(24, 24));
    await drag.moveBy(const Offset(0, 120));
    await drag.up();
    await tester.pumpAndSettle();

    expect(find.text('设置对话框'), findsNothing);
  });
}
