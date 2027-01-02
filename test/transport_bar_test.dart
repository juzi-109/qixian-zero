import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cy_shine_music/core/models/enums.dart';
import 'package:cy_shine_music/core/models/music_info.dart';
import 'package:cy_shine_music/core/storage/settings_store.dart';
import 'package:cy_shine_music/features/downloads/download_history_entry.dart';
import 'package:cy_shine_music/features/player/player_audio_handler.dart';
import 'package:cy_shine_music/features/player/player_controller.dart';
import 'package:cy_shine_music/features/player/zero_quick_mode.dart';
import 'package:cy_shine_music/features/player/widgets/player_control_color.dart';
import 'package:cy_shine_music/features/player/widgets/player_palette.dart';
import 'package:cy_shine_music/features/player/widgets/player_slider_thumb_shape.dart';
import 'package:cy_shine_music/features/player/widgets/transport_bar.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('slider thumb reserves a stable layout size', () {
    const shape = PlayerSliderThumbShape(disableAnimations: false);
    for (final enabled in [true, false]) {
      for (final discrete in [true, false]) {
        expect(
          shape.getPreferredSize(enabled, discrete),
          const Size.square(14),
        );
      }
    }
  });

  testWidgets('thumb animates without waiting for seek', (tester) async {
    final controller = await _pumpTransport(tester);
    final sliderFinder = find.byType(Slider);
    final originalSize = tester.getSize(sliderFinder);
    expect(
      tester.renderObject(sliderFinder),
      _paintsThumbRadius((radius) => radius == 2.5),
    );

    final gesture = await tester.startGesture(tester.getCenter(sliderFinder));
    await gesture.moveBy(const Offset(24, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      tester.renderObject(sliderFinder),
      _paintsThumbRadius((radius) => radius > 2.5 && radius < 7),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      tester.renderObject(sliderFinder),
      _paintsThumbRadius((radius) => radius == 7),
    );
    expect(tester.getSize(sliderFinder), originalSize);
    expect(controller.requests, isEmpty);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(controller.requests, hasLength(1));
    expect(controller.requests.single.completion.isCompleted, isFalse);
    expect(
      _slider(tester).value,
      closeTo(controller.requests.single.position.inMilliseconds, 1),
    );
    expect(
      tester.renderObject(sliderFinder),
      _paintsThumbRadius((radius) => radius == 2.5),
    );
    expect(tester.getSize(sliderFinder), originalSize);

    controller.completeSeek(0);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion changes thumb size immediately', (tester) async {
    final controller = await _pumpTransport(tester, disableAnimations: true);
    final sliderFinder = find.byType(Slider);
    final gesture = await tester.startGesture(tester.getCenter(sliderFinder));
    await gesture.moveBy(const Offset(24, 0));
    await tester.pump();
    expect(
      tester.renderObject(sliderFinder),
      _paintsThumbRadius((radius) => radius == 7),
    );

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 1));
    expect(
      tester.renderObject(sliderFinder),
      _paintsThumbRadius((radius) => radius == 2.5),
    );
    controller.completeSeek(0);
    await tester.pumpAndSettle();
  });

  testWidgets('old seek completion preserves a new drag', (tester) async {
    final controller = await _pumpTransport(tester);
    _startDrag(tester, 45000);
    final firstSeek = _releaseDrag(tester, 45000);
    await tester.pump();

    _startDrag(tester, 90000);
    await tester.pump();
    controller.completeSeek(0);
    await firstSeek;
    await tester.pump();
    expect(_slider(tester).value, 90000);
    expect(controller.requests, hasLength(1));

    final secondSeek = _releaseDrag(tester, 90000);
    controller.completeSeek(1);
    await secondSeek;
    await tester.pump();
    expect(_slider(tester).value, 90000);
  });

  testWidgets('failed seeks allow subsequent drags', (tester) async {
    final controller = await _pumpTransport(tester);
    _startDrag(tester, 45000);
    final seek = _releaseDrag(tester, 45000);
    await tester.pump();
    expect(_slider(tester).value, 45000);

    final assertion = expectLater(seek, throwsStateError);
    controller.requests.single.completion.completeError(
      StateError('Seek failed'),
    );
    await assertion;
    await tester.pump();
    expect(_slider(tester).value, 20000);

    _startDrag(tester, 60000);
    final retry = _releaseDrag(tester, 60000);
    controller.completeSeek(1);
    await retry;
    await tester.pump();
    expect(_slider(tester).value, 60000);
  });

  testWidgets('track changes clear previous interactions', (tester) async {
    final controller = await _pumpTransport(tester);
    final originalKey = _slider(tester).key;
    _startDrag(tester, 45000);
    final seek = _releaseDrag(tester, 45000);
    await tester.pump();

    controller.seedTrack('second', position: const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(_slider(tester).value, 2000);
    expect(_slider(tester).key, isNot(originalKey));

    _startDrag(tester, 30000);
    await tester.pump();
    controller.completeSeek(0);
    await seek;
    await tester.pump();
    expect(_slider(tester).value, 30000);

    final newSeek = _releaseDrag(tester, 30000);
    controller.completeSeek(1);
    await newSeek;
    await tester.pump();
    expect(_slider(tester).value, 30000);
  });

  testWidgets('seek completion after disposal is safe', (tester) async {
    final controller = await _pumpTransport(tester);
    _startDrag(tester, 45000);
    final seek = _releaseDrag(tester, 45000);
    await tester.pumpWidget(const SizedBox());
    controller.completeSeek(0);
    await seek;
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps drag time labels and accessibility', (tester) async {
    await _pumpTransport(tester);
    _startDrag(tester, 65000);
    await tester.pump();
    final slider = _slider(tester);
    expect(slider.label, '01:05');
    expect(slider.semanticFormatterCallback!(65000), '01:05');
    expect(
      tester
          .widget<SliderTheme>(find.byType(SliderTheme))
          .data
          .showValueIndicator,
      ShowValueIndicator.onDrag,
    );
  });

  testWidgets('quick entries report through the progress hint', (tester) async {
    final controller = await _pumpTransport(tester);
    controller.seedQueueTrack('first');
    await tester.pumpAndSettle();

    // The slot itself carries the word; the hint pill is the second one.
    expect(find.text('封面'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('player-quick-entry-封面')));
    await tester.pump();
    expect(find.text('封面'), findsNWidgets(2));

    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pumpAndSettle();
    expect(find.text('封面'), findsOneWidget);
  });

  testWidgets('quick mode swaps times for cover/lyrics entries', (tester) async {
    final controller = await _pumpTransport(tester);
    controller.seedQueueTrack('first');
    await tester.pumpAndSettle();

    // The two time labels are replaced by entry pills, not decorated.
    expect(find.text('00:20'), findsNothing);
    expect(find.text('03:00'), findsNothing);
    expect(find.text('封面'), findsOneWidget);
    expect(find.text('歌词'), findsOneWidget);

    expect(find.byTooltip('添加到歌单'), findsOneWidget);
    expect(find.byTooltip('从播放列表移除'), findsOneWidget);
    expect(find.byTooltip('切换音质'), findsOneWidget);
    expect(find.byTooltip('下载'), findsOneWidget);

    final cover = tester.getTopLeft(find.text('封面'));
    final add = tester.getTopLeft(find.byTooltip('添加到歌单'));
    final zero = tester.getTopLeft(find.text('zero'));
    final remove = tester.getTopLeft(find.byTooltip('从播放列表移除'));
    final lyrics = tester.getTopLeft(find.text('歌词'));

    expect(cover.dx < add.dx, isTrue);
    expect(add.dx < zero.dx, isTrue);
    expect(zero.dx < remove.dx, isTrue);
    expect(remove.dx < lyrics.dx, isTrue);
  });
}

PaintPattern _paintsThumbRadius(bool Function(double) matchesRadius) =>
    paints..something((method, args) {
      if (method != #drawCircle) return false;
      final color = (args[2] as Paint).color;
      return color.toARGB32() == kPlayerInk.toARGB32() &&
          matchesRadius(args[1] as double);
    });

Slider _slider(WidgetTester tester) =>
    tester.widget<Slider>(find.byType(Slider));

void _startDrag(WidgetTester tester, double target) {
  final slider = _slider(tester);
  slider.onChangeStart!(slider.value);
  slider.onChanged!(target);
}

Future<void> _releaseDrag(WidgetTester tester, double target) {
  // Preserve the future so tests can observe errors and final cleanup.
  return Function.apply(_slider(tester).onChangeEnd!, [target]) as Future<void>;
}

Future<_TestPlayerController> _pumpTransport(
  WidgetTester tester, {
  bool disableAnimations = false,
}) async {
  final preferences = await SharedPreferences.getInstance();
  final audioHandler = PlayerAudioHandler();
  addTearDown(() => unawaited(audioHandler.disposeHandler()));
  late _TestPlayerController controller;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        playerAudioHandlerProvider.overrideWithValue(audioHandler),
        playerControllerProvider.overrideWith(
          (ref) => controller = _TestPlayerController(ref),
        ),
        playerArtworkProvider.overrideWithValue(null),
        zeroQuickModeProvider.overrideWith((ref) => true),
      ],
      child: MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        ),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: disableAnimations),
          child: const Scaffold(
            body: Center(child: SizedBox(width: 360, child: TransportBar())),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  controller.seedTrack('first');
  await tester.pumpAndSettle();
  return controller;
}

class _TestPlayerController extends PlayerController {
  _TestPlayerController(super.ref);

  final requests =
      <({String? trackId, Duration position, Completer<void> completion})>[];

  void seedTrack(String id, {Duration position = const Duration(seconds: 20)}) {
    final track = PlayerTrack(
      id: id,
      kind: PlayerTrackKind.localFile,
      title: 'Test song',
      artist: 'Test artist',
      album: 'Test album',
      sourceLabel: 'Local',
      qualityLabel: 'FLAC',
      localPath: '$id.flac',
    );
    state = PlayerState(
      track: track,
      queue: [
        DownloadHistoryEntry(
          id: id,
          musicId: id,
          name: 'Test song',
          singer: 'Test artist',
          albumName: 'Test album',
          sourceCode: 'local',
          qualityCode: 'flac',
          status: DownloadHistoryStatus.completed,
          createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        ),
      ],
      queueIndex: 0,
      position: position,
      duration: const Duration(minutes: 3),
    );
  }

  void setCurrentMusicForTest(MusicInfo music) {
    currentMusicForTest = music;
  }

  MusicInfo? currentMusicForTest;

  @override
  MusicInfo? get currentMusic => currentMusicForTest;

  void seedQueueTrack(String id) {
    final music = MusicInfo(
      id: id,
      name: 'Test song',
      singer: 'Test artist',
      source: MusicSource.all,
      interval: null,
      meta: const MusicMeta(
        songId: 'first',
        albumName: 'Test album',
        qualitys: [],
        raw: {},
      ),
      raw: const {},
    );
    final track = PlayerTrack(
      id: id,
      kind: PlayerTrackKind.localFile,
      title: 'Test song',
      artist: 'Test artist',
      album: 'Test album',
      sourceLabel: 'Local',
      qualityLabel: 'FLAC',
      localPath: '$id.flac',
    );
    setCurrentMusicForTest(music);
    state = PlayerState(
      track: track,
      queue: [
        DownloadHistoryEntry(
          id: id,
          musicId: id,
          name: 'Test song',
          singer: 'Test artist',
          albumName: 'Test album',
          sourceCode: MusicSource.all.code,
          qualityCode: 'flac',
          status: DownloadHistoryStatus.completed,
          createdAt: DateTime.fromMillisecondsSinceEpoch(0),
          musicJson: music.toJson(),
        ),
      ],
      queueIndex: 0,
      position: const Duration(seconds: 20),
      duration: const Duration(minutes: 3),
    );
  }

  @override
  Future<void> seek(Duration position) {
    final completion = Completer<void>();
    requests.add((
      trackId: state.track?.id,
      position: position,
      completion: completion,
    ));
    return completion.future;
  }

  void completeSeek(int index) {
    final request = requests[index];
    if (mounted && state.track?.id == request.trackId) {
      state = state.copyWith(position: request.position);
    }
    request.completion.complete();
  }
}
