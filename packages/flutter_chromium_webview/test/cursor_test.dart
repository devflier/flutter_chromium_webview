import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_chromium_webview/flutter_chromium_webview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_chromium_webview');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    var id = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'createBrowser') {
        id++;
        return {
          'browserId': id,
          'textureId': id + 100,
          'popupTextureId': id + 200,
        };
      }
      return null;
    });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
    ChromiumWebViewController.resetTestingState();
  });

  Future<void> emit(WidgetTester tester, int id, Object? args) async {
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('onBrowserEvent', {
          'browserId': id,
          'event': 'cursorChanged',
          'args': args,
        }),
      ),
      (_) {},
    );
    await tester.pump();
  }

  List<Map<dynamic, dynamic>> moves() => calls
      .where((call) => call.method == 'sendPointerEvent')
      .map((call) => call.arguments as Map)
      .where((args) => args['type'] == PointerInputType.move.index)
      .toList();

  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.linux,
    TargetPlatform.macOS,
  ]) {
    testWidgets('normal entry forwards one move on $platform', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      final controller = ChromiumWebViewController();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery.fromView(
            view: tester.view,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 200,
                height: 200,
                child: ChromiumWebView(controller: controller),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(300, 100));
      calls.clear();
      await mouse.moveTo(const Offset(50, 60));
      await tester.pump();
      expect(moves(), hasLength(1));
      expect(moves().single, containsPair('x', 50));
      expect(moves().single, containsPair('y', 60));
      expect(moves().single, containsPair('browserId', controller.browserId));
      calls.clear();
      await mouse.moveTo(const Offset(70, 80));
      await tester.pump();
      expect(moves(), hasLength(1));
      // A captured drag retains Listener's original hit test path even when
      // MouseTracker exits and re-enters the region using fresh hit tests.
      await mouse.down(const Offset(70, 80));
      await mouse.moveTo(const Offset(300, 100));
      await tester.pump();
      calls.clear();
      await mouse.moveTo(const Offset(90, 100));
      await tester.pump();
      expect(moves(), hasLength(1));
      await mouse.up();
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets(
    'stationary pointer initializes on creation and layout entry only',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final creation = Completer<Map<String, int>>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'createBrowser') return creation.future;
        return null;
      });
      final controller = ChromiumWebViewController();
      Widget view(double left) => Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery.fromView(
          view: tester.view,
          child: Stack(
            children: [
              Positioned(
                left: left,
                top: 0,
                width: 200,
                height: 200,
                child: ChromiumWebView(controller: controller),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(view(0));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(50, 60));
      await mouse.moveTo(const Offset(60, 70));
      await tester.pump();
      expect(moves(), isEmpty); // No browser texture yet.
      calls.clear();
      creation.complete({
        'browserId': 1,
        'textureId': 101,
        'popupTextureId': 201,
      });
      await tester.pumpAndSettle();
      expect(moves(), hasLength(1));
      expect(moves().single, containsPair('x', 60));
      expect(moves().single, containsPair('y', 70));
      expect(moves().single, containsPair('browserId', 1));
      calls.clear();
      await tester.pumpWidget(view(0));
      await tester.pumpAndSettle();
      expect(moves(), isEmpty); // Same annotation: no repeated initialization.
      await tester.pumpWidget(view(300));
      await tester.pumpAndSettle();
      expect(moves(), isEmpty);
      calls.clear();
      await tester.pumpWidget(view(20));
      await tester.pumpAndSettle();
      expect(moves(), hasLength(1));
      expect(moves().single, containsPair('x', 40));
      expect(moves().single, containsPair('y', 70));
      calls.clear();
      await mouse.moveTo(const Offset(70, 80));
      await tester.pump();
      expect(
        moves(),
        hasLength(1),
      ); // Subsequent hover is still forwarded once.
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;
    },
  );

  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.linux,
    TargetPlatform.macOS,
  ]) {
    testWidgets('cursor routing and pointer boundaries on $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      final first = ChromiumWebViewController();
      final second = ChromiumWebViewController();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery.fromView(
            view: tester.view,
            child: MouseRegion(
              cursor: SystemMouseCursors.help,
              child: Row(
                children: [
                  SizedBox(
                    width: 200,
                    height: 200,
                    child: ChromiumWebView(controller: first),
                  ),
                  SizedBox(
                    width: 200,
                    height: 200,
                    child: ChromiumWebView(controller: second),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(700, 300));
      await mouse.moveTo(tester.getCenter(find.byType(Texture).first));
      await tester.pump();
      final windows = platform == TargetPlatform.windows;
      MouseCursor current() =>
          RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1)!;
      expect(
        current(),
        windows ? SystemMouseCursors.basic : SystemMouseCursors.help,
      );
      await emit(tester, first.browserId!, {'kind': 'click'});
      expect(
        current(),
        windows ? SystemMouseCursors.click : SystemMouseCursors.help,
      );
      await emit(tester, second.browserId!, {'kind': 'text'});
      expect(
        current(),
        windows ? SystemMouseCursors.click : SystemMouseCursors.help,
      );
      await mouse.moveTo(tester.getCenter(find.byType(Texture).last));
      await tester.pump();
      expect(
        current(),
        windows ? SystemMouseCursors.text : SystemMouseCursors.help,
      );
      await mouse.moveTo(const Offset(700, 300));
      await tester.pump();
      expect(current(), SystemMouseCursors.help);
      await mouse.moveTo(tester.getCenter(find.byType(Texture).first));
      await tester.pump();
      expect(
        current(),
        windows ? SystemMouseCursors.click : SystemMouseCursors.help,
      );
      for (final args in [
        {},
        {'kind': 3},
        null,
      ]) {
        await emit(tester, first.browserId!, args);
        expect(
          current(),
          windows ? SystemMouseCursors.click : SystemMouseCursors.help,
        );
      }
      for (final kind in [
        'text',
        'none',
        'resizeLeftRight',
        'basic',
        'custom',
        'future',
      ]) {
        await emit(tester, first.browserId!, {'kind': kind});
        final expected =
            {
              'text': SystemMouseCursors.text,
              'none': SystemMouseCursors.none,
              'resizeLeftRight': SystemMouseCursors.resizeLeftRight,
            }[kind] ??
            SystemMouseCursors.basic;
        expect(current(), windows ? expected : SystemMouseCursors.help);
      }
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
