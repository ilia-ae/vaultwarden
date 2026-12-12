import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/debug/duo_probe.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/widgets/glass_top_bar.dart';

const _duo = MethodChannel(DuoGeometryService.channelName);
const _codec = StandardMethodCodec();

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

Future<void> _native(String method, Object? arguments) =>
    _messenger.handlePlatformMessage(
      DuoGeometryService.channelName,
      _codec.encodeMethodCall(MethodCall(method, arguments)),
      (_) {},
    );

Map<String, Object?> _report(int seq, String hinge) => {
      'seq': seq,
      'hinge': hinge,
      'division': [
        {
          'x': 455.5,
          'y': 0.0,
          'width': 40.0,
          'height': 669.0,
          'active': hinge == 'partiallyOpen',
        },
      ],
      'occlusion': const [],
      'verticalBarEdge': 'trailing',
      'layoutDirection': 'ltr',
      'reduceTransparency': false,
      'window': [951.0, 669.0],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('no DUO_PROBE define: the probe is compiled out', () {
    expect(kDuoProbe, isFalse);
    DuoProbe.toggle();
    expect(DuoProbe.visible.value, isFalse);
  }, skip: kDuoProbe);

  testWidgets('no DUO_PROBE define: the top bar title has no long-press',
      (tester) async {
    final controller = TabController(length: 2, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        appBar: GlassTopBar(
          title: 'Vault',
          controller: controller,
          tabs: const ['Vault', 'PIN'],
        ),
      ),
    ));
    final detectors = find.ancestor(
      of: find.text('Vault').first,
      matching: find.byType(GestureDetector),
    );
    for (final element in detectors.evaluate()) {
      expect((element.widget as GestureDetector).onLongPress, isNull);
    }
  }, skip: kDuoProbe);

  testWidgets('DUO_PROBE build: a long press on the top bar title toggles',
      (tester) async {
    final controller = TabController(length: 2, vsync: const TestVSync());
    addTearDown(controller.dispose);
    addTearDown(() => DuoProbe.visible.value = false);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        appBar: GlassTopBar(
          title: 'Vault',
          controller: controller,
          tabs: const ['Vault', 'PIN'],
        ),
      ),
    ));
    expect(DuoProbe.visible.value, isFalse);
    await tester.longPress(find.text('Vault').first);
    expect(DuoProbe.visible.value, isTrue);
  }, skip: !kDuoProbe);

  group('DuoProbeLog', () {
    test('a ring buffer of the newest records', () async {
      var t = DateTime(2026, 12, 12, 9, 5, 7, 42);
      final log = DuoProbeLog(capacity: 3, echo: false, clock: () => t);
      var notified = 0;
      log.addListener(() => notified++);
      for (var i = 0; i < 5; i++) {
        log.add('test', 'record $i');
        t = t.add(const Duration(milliseconds: 1));
      }
      expect(log.entries.map((e) => e.message),
          ['record 2', 'record 3', 'record 4']);
      expect(log.dropped, 2);
      expect(log.entries.first.format(), '09:05:07.044 [test] record 2');
      expect(log.dump().split('\n').first, '… 2 older records dropped');
      // Listeners hear about a burst once, after it.
      expect(notified, 0);
      await Future<void>.delayed(Duration.zero);
      expect(notified, 1);

      log.clear();
      expect(log.entries, isEmpty);
      expect(log.dump(), isEmpty);
      log.dispose();
    });
  });

  group('DuoProbeHost', () {
    late List<String?> clipboard;

    Future<(DuoProbeLog, ValueNotifier<bool>, DuoGeometryService)> pumpProbe(
      WidgetTester tester, {
      Size size = const Size(951, 669),
      TextDirection direction = TextDirection.ltr,
      double textScale = 1,
      Widget home = const Scaffold(body: SizedBox.expand()),
    }) async {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      tester.view.padding = const FakeViewPadding(top: 24 * 3, right: 84 * 3);
      tester.view.viewPadding =
          const FakeViewPadding(top: 24 * 3, right: 84 * 3);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      clipboard = [];
      _messenger.setMockMethodCallHandler(SystemChannels.platform,
          (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String?);
        }
        return null;
      });
      addTearDown(() =>
          _messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      _messenger.setMockMethodCallHandler(
          _duo,
          (call) async =>
              call.method == 'start' ? _report(1, 'fullyOpen') : null);
      addTearDown(() => _messenger.setMockMethodCallHandler(_duo, null));

      final log = DuoProbeLog(echo: false);
      final visible = ValueNotifier<bool>(false);
      final service = DuoGeometryService(supported: true, sceneEvents: true);
      addTearDown(service.dispose);
      addTearDown(visible.dispose);
      await tester.runAsync(service.start);

      await tester.pumpWidget(MaterialApp(
        theme: appTheme(Brightness.dark),
        builder: (context, child) => Directionality(
          textDirection: direction,
          child: AppFrame(
            duoGeometry: service.geometry,
            child: DuoProbeHost(
              service: service,
              log: log,
              visible: visible,
              child: child!,
            ),
          ),
        ),
        home: home,
      ));
      await tester.pump();
      return (log, visible, service);
    }

    List<String> lines(DuoProbeLog log) =>
        log.entries.map((e) => '[${e.category}] ${e.message}').toList();

    testWidgets('records metrics, lifecycle, scene events and bridge reports',
        (tester) async {
      final (log, _, _) = await pumpProbe(tester);
      expect(lines(log), contains(startsWith('[probe] started')));
      expect(lines(log), contains('[metrics] size 951×669'));
      expect(lines(log), contains('[metrics] padding L0 T24 R84 B0'));
      expect(lines(log), contains('[metrics] viewInsets L0 T0 R0 B0'));
      // The app's routes see the bridge's fold; the engine reports none.
      expect(
          lines(log),
          contains(
              '[metrics] appDisplayFeatures fold/postureFlat 455.5,0 40×669'));
      expect(lines(log), contains('[metrics] engineDisplayFeatures none'));
      expect(lines(log), contains('[duo] hinge fullyOpen'));
      expect(lines(log), contains('[duo] division 455.5,0 40×669 inactive'));
      expect(
          lines(log), contains('[duo] verticalBarEdge trailing (system ltr)'));

      // Unfold: the window grows.
      log.clear();
      tester.view.physicalSize = const Size(669, 951) * 3;
      await tester.pump();
      expect(lines(log), contains('[metrics] size 951×669 → 669×951'));
      expect(lines(log).where((l) => l.contains('padding')), isEmpty,
          reason: 'only changed values are recorded');

      // The keyboard.
      tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
      await tester.pump();
      expect(lines(log),
          contains('[metrics] viewInsets L0 T0 R0 B0 → L0 T0 R0 B300'));

      // Lifecycle, with the time since the previous state.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(
          lines(log),
          contains(
              matches(RegExp(r'^\[lifecycle\] \w+ → inactive \(\+\d+ ms\)$'))));

      // A native scene callback.
      final at = DateTime.now().millisecondsSinceEpoch.toDouble();
      await _native('scene', {
        'event': 'willResignActive',
        'time': at,
        'state': 'foregroundActive',
      });
      await tester.pump();
      expect(
          lines(log),
          contains(startsWith(
              '[scene] willResignActive, state foregroundActive, native ')));

      // The hinge moves.
      await _native('state', _report(2, 'partiallyOpen'));
      await tester.pump();
      expect(lines(log), contains('[duo] hinge fullyOpen → partiallyOpen'));
      expect(
          lines(log),
          contains(
              '[duo] division 455.5,0 40×669 inactive → 455.5,0 40×669 active'));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    });

    testWidgets(
        'a native scene callback is recorded before the lifecycle change '
        'it causes', (tester) async {
      final (log, _, _) = await pumpProbe(tester);
      log.clear();
      // SceneDelegate forwards the callback, then calls super, which sends
      // Flutter's own lifecycle message: both within one native turn.
      final at = DateTime.now().millisecondsSinceEpoch.toDouble();
      final sent = _native('scene', {
        'event': 'willResignActive',
        'time': at,
        'state': 'foregroundActive',
      });
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await sent;
      await tester.pump();
      expect(
          log.entries.map((e) => e.category).toList(), ['scene', 'lifecycle']);
      final scene = log.entries.first;
      expect(scene.time.isAfter(log.entries.last.time), isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    });

    testWidgets('three fingers toggle the overlay and never reach the app',
        (tester) async {
      var pressed = 0;
      final (log, visible, _) = await pumpProbe(
        tester,
        home: Scaffold(
          body: SizedBox.expand(
            child: TextButton(
              onPressed: () => pressed++,
              child: const Text('Approve'),
            ),
          ),
        ),
      );

      Future<void> threeFingers() async {
        // All three on the button.
        final fingers = [
          for (final dx in [-20.0, 0.0, 20.0])
            await tester.startGesture(
                tester.getCenter(find.text('Approve')) + Offset(dx, 0)),
        ];
        await tester.pump();
        for (final f in fingers) {
          await f.up();
        }
        await tester.pump();
      }

      expect(visible.value, isFalse);
      await threeFingers();
      expect(visible.value, isTrue);
      expect(find.text('Copy'), findsOneWidget);
      expect(pressed, 0, reason: 'the app never sees the gesture');
      expect(lines(log), contains('[probe] overlay shown'));

      await threeFingers();
      expect(visible.value, isFalse);
      expect(pressed, 0);

      // One finger still works as usual.
      await tester.tap(find.text('Approve'));
      expect(pressed, 1);
    });

    testWidgets('records taps in the safe-area insets only', (tester) async {
      final (log, _, _) = await pumpProbe(tester);
      log.clear();
      await tester.tapAt(const Offset(400, 300));
      await tester.pump();
      expect(lines(log).where((l) => l.startsWith('[tap]')), isEmpty);
      // In the 84 pt strip on the right.
      await tester.tapAt(const Offset(930, 300));
      await tester.pump();
      expect(lines(log),
          contains('[tap] in insets at 930,300 (safe 0,24 867×645)'));
    });

    testWidgets('overlay: opaque, shows values and log, Copy and Close',
        (tester) async {
      final (log, visible, _) = await pumpProbe(tester);
      expect(find.text('Copy'), findsNothing);

      visible.value = true;
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Duo probe'), findsOneWidget);
      expect(find.text('hinge: fullyOpen'), findsOneWidget);
      expect(
          find.textContaining(
              'layout: splitVertical, seam 455.5,0 40×669 (measured), '
              'rail right '),
          findsOneWidget);
      // Content layer: an opaque Material, never the accent colour.
      final material = tester.widget<Material>(find
          .ancestor(of: find.text('Copy'), matching: find.byType(Material))
          .last);
      expect(material.color!.a, 1.0);

      await tester.tap(find.text('Copy'));
      await tester.pump();
      expect(clipboard.single, contains('# Duo probe snapshot'));
      expect(clipboard.single, contains('hinge: fullyOpen'));
      expect(clipboard.single, contains('[duo] hinge fullyOpen'));

      await tester.tap(find.text('Close'));
      await tester.pump();
      expect(visible.value, isFalse);
      expect(find.text('Copy'), findsNothing);
      expect(log.entries.last.message, startsWith('copied'));
    });

    for (final (name, direction, scale) in [
      ('RTL', TextDirection.rtl, 1.0),
      ('text scale 2.0 on the outer display', TextDirection.ltr, 2.0),
    ]) {
      testWidgets('overlay lays out without overflow ($name)', (tester) async {
        final (_, visible, _) = await pumpProbe(tester,
            size: const Size(466, 678), direction: direction, textScale: scale);
        visible.value = true;
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        final panel = tester.getRect(find.byWidgetPredicate((w) =>
            w is Semantics && w.properties.identifier == 'duo_probe_panel'));
        expect(panel.right, lessThanOrEqualTo(466 - 84 + 0.01));
        expect(panel.height, lessThanOrEqualTo(678 * 0.45 + 0.01));
      });
    }
  });
}
