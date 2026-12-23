import 'dart:async';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/ui/frame.dart';

const _duo = MethodChannel(DuoGeometryService.channelName);
const _codec = StandardMethodCodec();

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

/// The fold of the Duo's inner display in landscape (951 × 669 pt), 40 pt
/// wide [R]: the shape the native side reports.
const _foldLandscape = <String, Object?>{
  'x': 455.5,
  'y': 0.0,
  'width': 40.0,
  'height': 669.0,
  'active': false,
  'margins': [0.0, 8.0, 0.0, 8.0],
};

/// A native report as `DuoChannel` builds it.
Map<String, Object?> _report({
  int seq = 1,
  String hinge = 'fullyOpen',
  List<Object?> division = const [_foldLandscape],
  List<Object?> occlusion = const [],
  String verticalBarEdge = 'unspecified',
  String layoutDirection = 'ltr',
  bool reduceTransparency = false,
  List<double> window = const [951, 669],
}) =>
    {
      'seq': seq,
      'hinge': hinge,
      'division': division,
      'occlusion': occlusion,
      'verticalBarEdge': verticalBarEdge,
      'layoutDirection': layoutDirection,
      'reduceTransparency': reduceTransparency,
      'window': window,
      'screen': {
        'width': 669.0,
        'height': 951.0,
        'scale': 3.0,
        'nativeWidth': 2007.0,
        'nativeHeight': 2853.0,
        'id': '0x600000001',
      },
      'sizeClass': ['regular', 'regular'],
      'orientation': 'landscapeRight',
    };

/// Answers `start` with [startReply] (or throws it) and records the calls.
List<MethodCall> _mockNative(Object? Function() startReply) {
  final calls = <MethodCall>[];
  _messenger.setMockMethodCallHandler(_duo, (call) async {
    calls.add(call);
    return switch (call.method) {
      'start' => startReply(),
      _ => null,
    };
  });
  return calls;
}

/// The native side calls [method] on the Dart side.
Future<void> _native(String method, Object? arguments) async {
  await _messenger.handlePlatformMessage(
    DuoGeometryService.channelName,
    _codec.encodeMethodCall(MethodCall(method, arguments)),
    (_) {},
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => _messenger.setMockMethodCallHandler(_duo, null));

  group('DuoState.fromMap', () {
    test('anything but a map is "no report" (iOS < 27.1 answers null)', () {
      expect(DuoState.fromMap(null), isNull);
      expect(DuoState.fromMap('fullyOpen'), isNull);
      expect(DuoState.fromMap(const [1, 2]), isNull);
    });

    test('every UIHinge.Status, and no hinge at all', () {
      HingeStatus hingeOf(Object? name) =>
          DuoState.fromMap({'hinge': name})!.hinge;
      bool hasHinge(Object? name) =>
          DuoState.fromMap({'hinge': name})!.hasHinge;

      expect(hingeOf('unknown'), HingeStatus.unknown);
      expect(hingeOf('closed'), HingeStatus.closed);
      expect(hingeOf('partiallyOpen'), HingeStatus.halfOpen);
      expect(hingeOf('fullyOpen'), HingeStatus.flat);
      for (final name in ['unknown', 'closed', 'partiallyOpen', 'fullyOpen']) {
        expect(hasHinge(name), isTrue, reason: name);
      }
      // `UIHingeInteraction.Update.hinge == nil`: no hinge in this hierarchy.
      expect(hingeOf('none'), HingeStatus.unknown);
      expect(hasHinge('none'), isFalse);
      // A missing or unexpected value reads as unknown, never as a posture.
      expect(hingeOf(null), HingeStatus.unknown);
      expect(hasHinge(null), isFalse);
      expect(hingeOf('ajar'), HingeStatus.unknown);
      expect(hingeOf(2), HingeStatus.unknown);
    });

    test('verticalBarEdge unspecified / leading / trailing', () {
      DuoState parse(Object? edge, [String dir = 'ltr']) =>
          DuoState.fromMap({'verticalBarEdge': edge, 'layoutDirection': dir})!;

      expect(parse('unspecified').verticalBarEdge, VerticalBarEdge.unspecified);
      expect(parse('leading').verticalBarEdge, VerticalBarEdge.leading);
      expect(parse('trailing').verticalBarEdge, VerticalBarEdge.trailing);
      expect(parse(null).verticalBarEdge, VerticalBarEdge.unspecified);
      expect(parse('top').verticalBarEdge, VerticalBarEdge.unspecified);

      // The physical rail edge follows the SYSTEM direction it is relative
      // to.
      expect(parse('unspecified').geometry.railEdge, RailEdge.none);
      expect(parse('leading').geometry.railEdge, RailEdge.left);
      expect(parse('trailing').geometry.railEdge, RailEdge.right);
      expect(parse('leading', 'rtl').geometry.railEdge, RailEdge.right);
      expect(parse('trailing', 'rtl').geometry.railEdge, RailEdge.left);
      expect(parse('leading', 'rtl').systemDirection, TextDirection.rtl);
    });

    test('a full report', () {
      final state = DuoState.fromMap(_report(
        hinge: 'partiallyOpen',
        division: [
          {..._foldLandscape, 'active': true},
        ],
        occlusion: [
          {'x': 420.0, 'y': 0.0, 'width': 60.0, 'height': 30.0, 'active': true},
        ],
        verticalBarEdge: 'trailing',
        reduceTransparency: true,
      ))!;
      expect(state.hinge, HingeStatus.halfOpen);
      expect(state.division, [
        const DuoRegion(
          frame: Rect.fromLTWH(455.5, 0, 40, 669),
          margins: EdgeInsets.symmetric(horizontal: 8),
          active: true,
        ),
      ]);
      expect(state.division.single.reserved,
          const Rect.fromLTWH(463.5, 0, 24, 669));
      expect(state.occlusion.single.frame, const Rect.fromLTWH(420, 0, 60, 30));
      expect(state.reduceTransparency, isTrue);
      expect(state.window, const Size(951, 669));
      expect(state.screen!.display, DuoDisplay.inner);
      expect(state.screen!.id, '0x600000001');
      expect(state.horizontalSizeClass, 'regular');
      expect(state.orientation, 'landscapeRight');
      expect(state.seq, 1);
      expect(
        state.geometry,
        const DuoGeometry(
          fold: Rect.fromLTWH(455.5, 0, 40, 669),
          hinge: HingeStatus.halfOpen,
          verticalBarEdge: VerticalBarEdge.trailing,
          // The camera, for the side rail to stay below (DUO-31).
          occlusion: [Rect.fromLTWH(420, 0, 60, 30)],
          reduceTransparency: true,
        ),
      );
    });

    test('empty regions: no fold, no display feature, the estimated seam', () {
      final state = DuoState.fromMap(_report(division: const []))!;
      expect(state.division, isEmpty);
      expect(state.occlusion, isEmpty);
      expect(state.foldRegion, isNull);
      expect(state.geometry.fold, isNull);
      expect(duoDisplayFeatures(state.geometry, const Size(951, 669)), isEmpty);
      final layout =
          computeLayout(const Size(951, 669), EdgeInsets.zero, state.geometry);
      expect(layout.foldMeasured, isFalse);
      expect(layout.seam, isNotNull);

      // Missing or non-list regions read as empty too.
      expect(DuoState.fromMap(const {})!.division, isEmpty);
      expect(DuoState.fromMap(const {'division': 'fold'})!.division, isEmpty);
    });

    test('malformed regions are dropped, the rest kept', () {
      final state = DuoState.fromMap(_report(division: [
        'fold',
        {'x': 1.0, 'y': 2.0, 'width': 3.0}, // no height
        {'x': 1.0, 'y': 2.0, 'width': -3.0, 'height': 4.0},
        {'x': double.nan, 'y': 0.0, 'width': 3.0, 'height': 4.0},
        {..._foldLandscape, 'margins': 'wide'}, // margins ignored, kept
      ]))!;
      expect(
          state.division.single.frame, const Rect.fromLTWH(455.5, 0, 40, 669));
      expect(state.division.single.margins, EdgeInsets.zero);
    });

    test('the fold: an active region first, never one outside the window', () {
      const inactive = {
        'x': 455.5,
        'y': 0.0,
        'width': 40.0,
        'height': 669.0,
        'active': false,
      };
      const active = {
        'x': 450.0,
        'y': 0.0,
        'width': 40.0,
        'height': 669.0,
        'active': true,
      };
      const outside = {
        'x': 2000.0,
        'y': 0.0,
        'width': 40.0,
        'height': 669.0,
        'active': true,
      };
      expect(
          DuoState.fromMap(_report(division: [inactive, active]))!
              .foldRegion!
              .frame
              .left,
          450);
      expect(
          DuoState.fromMap(_report(division: [inactive]))!.foldRegion!.active,
          isFalse);
      expect(
          DuoState.fromMap(_report(division: [outside]))!.foldRegion, isNull);
    });

    // G9: Apple's kit marks the flat division "Inactive, zero width". The
    // bridge keeps that line and widens it to the 40 pt band, so the seam
    // is measured and dialogs keep to one half in flat Spread and Stand.
    test('a flat division reported as a zero-width line: the 40 pt band', () {
      const band = Rect.fromLTRB(455.5, 0, 495.5, 669);
      final state = DuoState.fromMap(_report(division: const [
        {'x': 475.5, 'y': 0.0, 'width': 0.0, 'height': 669.0, 'active': false},
      ]))!;
      expect(state.foldRegion!.frame, const Rect.fromLTWH(475.5, 0, 0, 669));
      expect(state.geometry.fold, band);
      final feature =
          duoDisplayFeatures(state.geometry, const Size(951, 669)).single;
      expect(feature.bounds, band);
      expect(feature.type, DisplayFeatureType.fold);
      expect(feature.state, DisplayFeatureState.postureFlat);

      const padding = EdgeInsets.only(right: 84, bottom: 20);
      final layout =
          computeLayout(const Size(951, 669), padding, state.geometry);
      expect(layout.foldMeasured, isTrue);
      expect(layout.seam, band);
      // FrameGeometry's band and pages do not move: the same as the centre
      // estimate's and the 40 pt fold's.
      final g = FrameGeometry.of(layout);
      for (final other in [
        FrameGeometry.of(computeLayout(const Size(951, 669), padding,
            const DuoGeometry(verticalBarEdge: VerticalBarEdge.unspecified))),
        FrameGeometry.of(computeLayout(const Size(951, 669), padding,
            const DuoGeometry(fold: band, hinge: HingeStatus.flat))),
      ]) {
        expect(g.frame, other.frame);
        expect(g.fold, other.fold);
        expect(g.left, other.left);
        expect(g.right, other.right);
        expect(g.content, other.content);
      }
      expect(g.fold, band);

      // Stand (inner portrait, flat): a horizontal line at y 475.5.
      final stand = DuoState.fromMap(_report(
        window: const [669, 951],
        division: const [
          {'x': 0.0, 'y': 475.5, 'width': 669.0, 'height': 0.0, 'active': false},
        ],
      ))!;
      const standBand = Rect.fromLTRB(0, 455.5, 669, 495.5);
      expect(stand.geometry.fold, standBand);
      expect(
          duoDisplayFeatures(stand.geometry, const Size(669, 951))
              .single
              .bounds,
          standBand);
      final standLayout = computeLayout(const Size(669, 951),
          const EdgeInsets.only(top: 40, bottom: 20), stand.geometry);
      expect(standLayout.foldMeasured, isTrue);
      expect(FrameGeometry.of(standLayout).fold, standBand);

      // A point is no fold.
      final point = DuoState.fromMap(_report(division: const [
        {'x': 475.5, 'y': 10.0, 'width': 0.0, 'height': 0.0, 'active': false},
      ]))!;
      expect(point.foldRegion, isNull);
      expect(point.geometry.fold, isNull);
    });

    test('screen identity: outer, inner or unknown', () {
      DuoDisplay displayOf(double w, double h, double nw, double nh) =>
          DuoScreenInfo(
            size: Size(w, h),
            scale: 3,
            nativeSize: Size(nw, nh),
            id: 'x',
          ).display;
      expect(displayOf(466, 678, 1398, 2034), DuoDisplay.outer);
      expect(displayOf(678, 466, 1398, 2034), DuoDisplay.outer);
      expect(displayOf(669, 951, 2007, 2853), DuoDisplay.inner);
      expect(displayOf(951, 669, 1878, 2670), DuoDisplay.inner);
      expect(displayOf(440, 956, 1320, 2868), DuoDisplay.unknown);
      expect(DuoState.fromMap(_report())!.screen!.display, DuoDisplay.inner);
    });

    test('equality ignores seq', () {
      expect(
          DuoState.fromMap(_report(seq: 1)), DuoState.fromMap(_report(seq: 7)));
      expect(
          DuoState.fromMap(_report(hinge: 'closed')) ==
              DuoState.fromMap(_report(hinge: 'fullyOpen')),
          isFalse);
    });
  });

  group('DuoSceneEvent.fromMap', () {
    test('decodes a forwarded scene callback', () {
      final at = DateTime(2026, 12, 12, 10);
      final event = DuoSceneEvent.fromMap({
        'event': 'willResignActive',
        'time': at.millisecondsSinceEpoch.toDouble(),
        'state': 'foregroundActive',
      }, at.add(const Duration(milliseconds: 4)))!;
      expect(event.name, 'willResignActive');
      expect(event.nativeTime, at);
      expect(event.activationState, 'foregroundActive');
      expect(DuoSceneEvent.fromMap({'event': ''}, at), isNull);
      expect(DuoSceneEvent.fromMap('didBecomeActive', at), isNull);
    });
  });

  group('DuoGeometryService', () {
    test('start: the native report becomes state and geometry', () async {
      final calls = _mockNative(() => _report(verticalBarEdge: 'leading'));
      final service = DuoGeometryService(supported: true);
      addTearDown(service.dispose);
      await service.start();

      expect(calls.single.method, 'start');
      expect(calls.single.arguments, {'sceneEvents': false});
      expect(service.state.value!.hinge, HingeStatus.flat);
      expect(
          service.geometry.value!.fold, const Rect.fromLTWH(455.5, 0, 40, 669));
      expect(service.geometry.value!.verticalBarEdge, VerticalBarEdge.leading);

      // Starting twice asks once.
      await service.start();
      expect(calls, hasLength(1));
    });

    test(
        'channel answers null (iOS < 27.1): no bridge, scene events still '
        'arrive', () async {
      _mockNative(() => null);
      final service = DuoGeometryService(supported: true, sceneEvents: true);
      addTearDown(service.dispose);
      final events = <DuoSceneEvent>[];
      final sub = service.sceneEventStream.listen(events.add);
      addTearDown(sub.cancel);
      await service.start();
      expect(service.state.value, isNull);
      expect(service.geometry.value, isNull);

      await _native('scene', {'event': 'didEnterBackground', 'time': 1.0});
      await pumpEventQueue();
      expect(events.single.name, 'didEnterBackground');
    });

    test('channel absent (no native side): no bridge, nothing thrown',
        () async {
      _messenger.setMockMethodCallHandler(
          _duo, (call) async => throw MissingPluginException());
      final service = DuoGeometryService(supported: true);
      addTearDown(service.dispose);
      await service.start();
      expect(service.state.value, isNull);
      expect(service.geometry.value, isNull);
    });

    test('a failing native side: no bridge, nothing thrown', () async {
      _messenger.setMockMethodCallHandler(
          _duo, (call) async => throw PlatformException(code: 'boom'));
      final service = DuoGeometryService(supported: true);
      addTearDown(service.dispose);
      await service.start();
      expect(service.state.value, isNull);
    });

    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      test('default: talks to the channel only on iOS (${platform.name})',
          () async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final calls = _mockNative(() => null);
        final service = DuoGeometryService();
        addTearDown(service.dispose);
        await service.start();
        expect(calls.map((c) => c.method),
            platform == TargetPlatform.iOS ? ['start'] : isEmpty);
        expect(service.state.value, isNull);
      });
    }

    test(
        'pushed reports: every hinge status, geometry notifies only on '
        'layout changes', () async {
      _mockNative(() => _report(seq: 1, hinge: 'closed'));
      final service = DuoGeometryService(supported: true);
      addTearDown(service.dispose);
      await service.start();
      var stateHits = 0, geometryHits = 0;
      service.state.addListener(() => stateHits++);
      service.geometry.addListener(() => geometryHits++);

      var seq = 1;
      for (final (name, status) in [
        ('partiallyOpen', HingeStatus.halfOpen),
        ('fullyOpen', HingeStatus.flat),
        ('unknown', HingeStatus.unknown),
        ('closed', HingeStatus.closed),
      ]) {
        await _native('state', _report(seq: ++seq, hinge: name));
        expect(service.state.value!.hinge, status, reason: name);
        expect(service.geometry.value!.hinge, status, reason: name);
      }
      expect(stateHits, 4);
      expect(geometryHits, 4);

      // Reduce Transparency reaches the widgets through the layout scope
      // (opaque bar and rail, DUO-33).
      await _native('state',
          _report(seq: ++seq, hinge: 'closed', reduceTransparency: true));
      expect(service.state.value!.reduceTransparency, isTrue);
      expect(service.geometry.value!.reduceTransparency, isTrue);
      expect(stateHits, 5);
      expect(geometryHits, 5);

      // The same report again (a new seq) changes nothing.
      await _native('state',
          _report(seq: ++seq, hinge: 'closed', reduceTransparency: true));
      expect(stateHits, 5);
    });

    test('an older report never replaces a newer one', () async {
      final reply = Completer<Object?>();
      _messenger.setMockMethodCallHandler(_duo, (call) => reply.future);
      final service = DuoGeometryService(supported: true);
      addTearDown(service.dispose);
      final started = service.start();
      // The native side pushes before Dart has the `start` reply.
      await _native('state', _report(seq: 2, hinge: 'partiallyOpen'));
      reply.complete(_report(seq: 1, hinge: 'fullyOpen'));
      await started;
      expect(service.state.value!.hinge, HingeStatus.halfOpen);
    });

    test('a malformed push keeps the last good report', () async {
      _mockNative(() => _report(hinge: 'partiallyOpen'));
      final service = DuoGeometryService(supported: true);
      addTearDown(service.dispose);
      await service.start();
      await _native('state', 'garbage');
      await _native('state', null);
      expect(service.state.value!.hinge, HingeStatus.halfOpen);
    });

    test('verticalBarEdge pushes: unspecified / leading / trailing', () async {
      _mockNative(() => _report());
      final service = DuoGeometryService(supported: true);
      addTearDown(service.dispose);
      await service.start();
      var seq = 1;
      for (final (name, edge) in [
        ('leading', VerticalBarEdge.leading),
        ('trailing', VerticalBarEdge.trailing),
        ('unspecified', VerticalBarEdge.unspecified),
      ]) {
        await _native('state', _report(seq: ++seq, verticalBarEdge: name));
        expect(service.geometry.value!.verticalBarEdge, edge, reason: name);
      }
    });

    test('sceneEvents: asked for and delivered', () async {
      final calls = _mockNative(() => _report());
      final service = DuoGeometryService(supported: true, sceneEvents: true);
      addTearDown(service.dispose);
      final events = <String>[];
      final sub = service.sceneEventStream.listen((e) => events.add(e.name));
      addTearDown(sub.cancel);
      await service.start();
      expect(calls.single.arguments, {'sceneEvents': true});
      for (final name in [
        'willResignActive',
        'didEnterBackground',
        'willEnterForeground',
        'didBecomeActive',
      ]) {
        await _native('scene', {'event': name, 'state': 'background'});
      }
      await pumpEventQueue();
      expect(events, [
        'willResignActive',
        'didEnterBackground',
        'willEnterForeground',
        'didBecomeActive',
      ]);
    });

    test('dispose stops the native side and releases the channel', () async {
      final calls = _mockNative(() => _report());
      final service = DuoGeometryService(supported: true);
      await service.start();
      service.dispose();
      await pumpEventQueue();
      expect(calls.map((c) => c.method), ['start', 'stop']);
      // A late push finds no handler and changes nothing.
      await _native('state', _report(seq: 9));
      // Disposing twice is fine.
      service.dispose();
    });

    test('the provider starts on iOS and stops with its container', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final calls = _mockNative(() => _report());
      final container = ProviderContainer();
      final service = container.read(duoGeometryServiceProvider);
      await pumpEventQueue();
      expect(service.geometry.value, isNotNull);
      expect(service.sceneEvents, kDuoProbe,
          reason: 'scene events only in the DUO_PROBE build');
      container.dispose();
      await pumpEventQueue();
      expect(calls.map((c) => c.method), ['start', 'stop']);
    });
  });

  group('duoDisplayFeatures', () {
    const fold = Rect.fromLTWH(455.5, 0, 40, 669);
    const window = Size(951, 669);

    test('the fold as a DisplayFeature, posture from the hinge', () {
      for (final (hinge, state) in [
        (HingeStatus.halfOpen, DisplayFeatureState.postureHalfOpened),
        (HingeStatus.flat, DisplayFeatureState.postureFlat),
        (HingeStatus.unknown, DisplayFeatureState.unknown),
        (HingeStatus.closed, DisplayFeatureState.unknown),
      ]) {
        final features =
            duoDisplayFeatures(DuoGeometry(fold: fold, hinge: hinge), window);
        expect(features, [
          DisplayFeature(
              bounds: fold, type: DisplayFeatureType.fold, state: state),
        ]);
      }
    });

    test('nothing without a fold in the window', () {
      expect(duoDisplayFeatures(null, window), isEmpty);
      expect(duoDisplayFeatures(const DuoGeometry(), window), isEmpty);
      expect(
          duoDisplayFeatures(
              const DuoGeometry(fold: Rect.fromLTWH(1000, 0, 40, 669)), window),
          isEmpty);
      // Clipped to the window.
      expect(
          duoDisplayFeatures(
                  const DuoGeometry(fold: Rect.fromLTWH(455.5, -10, 40, 700)),
                  window)
              .single
              .bounds,
          fold);
    });
  });

  group('AppFrame with the bridge', () {
    Future<ValueNotifier<DuoGeometry?>> pumpApp(
      WidgetTester tester,
      Size size, {
      List<DisplayFeature> engineFeatures = const [],
      Widget home = const _Home(),
    }) async {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      tester.view.displayFeatures = engineFeatures;
      addTearDown(tester.view.reset);
      final geometry = ValueNotifier<DuoGeometry?>(null);
      addTearDown(geometry.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: appTheme(Brightness.dark),
        builder: (context, child) =>
            AppFrame(duoGeometry: geometry, child: child!),
        home: home,
      ));
      return geometry;
    }

    List<DisplayFeature> featuresIn(WidgetTester tester) =>
        MediaQuery.of(tester.element(find.byType(_Home))).displayFeatures;

    testWidgets('the fold reaches MediaQuery.displayFeatures and the layout',
        (tester) async {
      final geometry = await pumpApp(tester, const Size(951, 669));
      expect(featuresIn(tester), isEmpty);

      geometry.value = const DuoGeometry(
        fold: Rect.fromLTWH(455.5, 0, 40, 669),
        hinge: HingeStatus.halfOpen,
      );
      await tester.pump();
      expect(featuresIn(tester).single.bounds,
          const Rect.fromLTWH(455.5, 0, 40, 669));
      expect(featuresIn(tester).single.state,
          DisplayFeatureState.postureHalfOpened);
      final layout = AdaptiveScope.of(tester.element(find.byType(_Home)));
      expect(layout.foldMeasured, isTrue);
      expect(layout.seam, const Rect.fromLTWH(455.5, 0, 40, 669));
    });

    testWidgets('the engine\'s own display features win', (tester) async {
      const engine = DisplayFeature(
        bounds: Rect.fromLTWH(470, 0, 10, 669),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureFlat,
      );
      final geometry =
          await pumpApp(tester, const Size(951, 669), engineFeatures: [engine]);
      geometry.value =
          const DuoGeometry(fold: Rect.fromLTWH(455.5, 0, 40, 669));
      await tester.pump();
      expect(featuresIn(tester), [engine]);
    });

    testWidgets('the subtree keeps its state when the fold comes and goes',
        (tester) async {
      final geometry = await pumpApp(tester, const Size(951, 669));
      await tester.tap(find.text('count 0'));
      await tester.pump();
      expect(find.text('count 1'), findsOneWidget);
      geometry.value =
          const DuoGeometry(fold: Rect.fromLTWH(455.5, 0, 40, 669));
      await tester.pump();
      expect(find.text('count 1'), findsOneWidget);
      geometry.value = null;
      await tester.pump();
      expect(find.text('count 1'), findsOneWidget);
    });

    for (final (name, size, fold) in [
      (
        'landscape',
        const Size(951, 669),
        const Rect.fromLTWH(455.5, 0, 40, 669)
      ),
      (
        'portrait',
        const Size(669, 951),
        const Rect.fromLTWH(0, 455.5, 669, 40)
      ),
    ]) {
      testWidgets('a substituted fold moves a dialog off it ($name)',
          (tester) async {
        final geometry = await pumpApp(tester, size);
        geometry.value = DuoGeometry(fold: fold, hinge: HingeStatus.halfOpen);
        await tester.pump();
        showDialog<void>(
          context: tester.element(find.byType(_Home)),
          builder: (context) => const AlertDialog(
            title: Text('Dialog'),
            content: Text('Body'),
          ),
        );
        await tester.pumpAndSettle();
        final dialog = tester.getRect(find.byType(AlertDialog));
        expect(dialog.overlaps(fold), isFalse,
            reason: 'dialog $dialog crosses the fold $fold');
        // Without the fold the same dialog sits across it, centred.
        Navigator.of(tester.element(find.byType(AlertDialog))).pop();
        await tester.pumpAndSettle();
        geometry.value = null;
        await tester.pump();
        showDialog<void>(
          context: tester.element(find.byType(_Home)),
          builder: (context) => const AlertDialog(
            title: Text('Dialog'),
            content: Text('Body'),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.getRect(find.byType(AlertDialog)).overlaps(fold), isTrue);
      });
    }
  });
}

/// A home route with a bit of state of its own.
class _Home extends StatefulWidget {
  const _Home();

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  int _count = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => setState(() => _count++),
            child: Text('count $_count'),
          ),
        ),
      );
}
