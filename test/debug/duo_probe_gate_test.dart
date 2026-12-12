// The diagnostics probe at run time (plan DUO-04): on in the DUO_PROBE
// build and in a TestFlight install of a release build, off in App Store
// installs, on Android and without a native side.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/debug/duo_probe.dart';
import 'package:vault_approver/models/user_session.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/services/secure_storage_service.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/widgets/glass_top_bar.dart';

const _duo = MethodChannel(DuoGeometryService.channelName);

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

/// Mocks the native Duo channel: `isTestFlight` answers [testFlight] (or
/// throws it, when it is an exception); `start` answers no report (iOS
/// below 27.1). Returns the calls.
List<MethodCall> _mockNative(Object? testFlight) {
  final calls = <MethodCall>[];
  _messenger.setMockMethodCallHandler(_duo, (call) async {
    calls.add(call);
    if (call.method == 'isTestFlight') {
      if (testFlight is Exception) throw testFlight;
      return testFlight;
    }
    return null;
  });
  addTearDown(() => _messenger.setMockMethodCallHandler(_duo, null));
  return calls;
}

class _NoSession extends SecureStorageService {
  @override
  Future<UserSession?> loadSession() async => null;
}

Future<void> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(951, 669) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final settings = SettingsService(await SharedPreferences.getInstance());
  await tester.pumpWidget(ProviderScope(
    overrides: [
      settingsServiceProvider.overrideWithValue(settings),
      secureStorageProvider.overrideWithValue(_NoSession()),
      duoGeometryServiceProvider.overrideWith((ref) {
        final service = DuoGeometryService(supported: false);
        ref.onDispose(service.dispose);
        return service;
      }),
    ],
    child: const App(),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _pumpTopBar(WidgetTester tester) async {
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
}

bool _titleHasLongPress(WidgetTester tester) => find
    .ancestor(
        of: find.text('Vault').first, matching: find.byType(GestureDetector))
    .evaluate()
    .any((e) => (e.widget as GestureDetector).onLongPress != null);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Vault Approver',
      packageName: 'com.vaultapprover.app',
      version: '1.0.5',
      buildNumber: '35',
      buildSignature: '',
    );
    _messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (_) async => null,
    );
  });

  tearDown(() {
    duoProbeEnabled.value = kDuoProbe;
    DuoProbe.visible.value = false;
  });

  test('by default (App Store, tests) the probe follows the define only', () {
    expect(duoProbeEnabled.value, kDuoProbe);
  });

  group('initDuoProbe', () {
    test('a TestFlight release build turns the probe on', () async {
      final calls = _mockNative(true);
      expect(await initDuoProbe(releaseBuild: true, supported: true), isTrue);
      expect(duoProbeEnabled.value, isTrue);
      // The DUO_PROBE build is on without asking.
      expect(
          calls.map((c) => c.method), kDuoProbe ? isEmpty : ['isTestFlight']);
      // The toggle works now.
      DuoProbe.toggle();
      expect(DuoProbe.visible.value, isTrue);
      DuoProbe.toggle();
      expect(DuoProbe.visible.value, isFalse);
    });

    test('an App Store install (false) keeps it off', () async {
      _mockNative(false);
      expect(
          await initDuoProbe(releaseBuild: true, supported: true), kDuoProbe);
      expect(duoProbeEnabled.value, kDuoProbe);
      DuoProbe.toggle();
      expect(DuoProbe.visible.value, kDuoProbe);
    });

    test('no native side (MissingPluginException) keeps it off', () async {
      // No mock handler: the channel throws MissingPluginException.
      expect(await DuoGeometryService.isTestFlight(supported: true), isFalse);
      expect(
          await initDuoProbe(releaseBuild: true, supported: true), kDuoProbe);
    });

    test('an error or an unexpected reply keeps it off', () async {
      _mockNative(PlatformException(code: 'boom'));
      expect(await DuoGeometryService.isTestFlight(supported: true), isFalse);
      _mockNative('yes');
      expect(await DuoGeometryService.isTestFlight(supported: true), isFalse);
      _mockNative(null);
      expect(await DuoGeometryService.isTestFlight(supported: true), isFalse);
      expect(duoProbeEnabled.value, kDuoProbe);
    });

    test('a native side that never answers times out to off', () async {
      _messenger.setMockMethodCallHandler(
          _duo, (_) => Completer<Object?>().future);
      addTearDown(() => _messenger.setMockMethodCallHandler(_duo, null));
      expect(
          await DuoGeometryService.isTestFlight(
              supported: true, timeout: const Duration(milliseconds: 10)),
          isFalse);
    });

    test('Android never asks the channel', () async {
      final calls = _mockNative(true);
      // Tests run as Android: not supported by default.
      expect(await initDuoProbe(releaseBuild: true), kDuoProbe);
      expect(calls, isEmpty);
    });

    test('a debug or profile build never asks: the define is the switch',
        () async {
      final calls = _mockNative(true);
      expect(
          await initDuoProbe(releaseBuild: false, supported: true), kDuoProbe);
      expect(calls, isEmpty);
    });
  });

  group('the toggles follow the runtime switch', () {
    testWidgets('on: a long press on the top bar title toggles the overlay',
        (tester) async {
      duoProbeEnabled.value = true;
      await _pumpTopBar(tester);
      expect(_titleHasLongPress(tester), isTrue);
      await tester.longPress(find.text('Vault').first);
      expect(DuoProbe.visible.value, isTrue);
    });

    testWidgets('off: the title has no long press', (tester) async {
      duoProbeEnabled.value = false;
      await _pumpTopBar(tester);
      expect(_titleHasLongPress(tester), isFalse);
      DuoProbe.toggle();
      expect(DuoProbe.visible.value, isFalse);
    });

    testWidgets('on: the App wraps the routes, three fingers open the overlay',
        (tester) async {
      duoProbeEnabled.value = true;
      await _pumpApp(tester);
      expect(find.byType(DuoProbeHost), findsOneWidget);
      expect(find.byType(SetupScreen), findsOneWidget);
      final fingers = [
        for (final x in [200.0, 300.0, 400.0])
          await tester.startGesture(Offset(x, 600)),
      ];
      await tester.pump();
      for (final f in fingers) {
        await f.up();
      }
      await tester.pump();
      await tester.pump();
      expect(DuoProbe.visible.value, isTrue);
      expect(find.text('Copy'), findsOneWidget);
    });

    testWidgets('off: no probe in the App', (tester) async {
      duoProbeEnabled.value = false;
      await _pumpApp(tester);
      expect(find.byType(DuoProbeHost), findsNothing);
      DuoProbe.toggle();
      await tester.pump();
      expect(DuoProbe.visible.value, isFalse);
      expect(find.text('Copy'), findsNothing);
    });

    testWidgets('switching at run time keeps the navigator and its state',
        (tester) async {
      duoProbeEnabled.value = false;
      await _pumpApp(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      final setup = tester.state(find.byType(SetupScreen));

      duoProbeEnabled.value = true;
      await tester.pump();
      expect(find.byType(DuoProbeHost), findsOneWidget);
      expect(tester.state(find.byType(Navigator)), same(navigator));
      expect(tester.state(find.byType(SetupScreen)), same(setup));

      DuoProbe.visible.value = true;
      duoProbeEnabled.value = false;
      await tester.pump();
      expect(find.byType(DuoProbeHost), findsNothing);
      expect(DuoProbe.visible.value, isFalse);
      expect(tester.state(find.byType(Navigator)), same(navigator));
      expect(tester.state(find.byType(SetupScreen)), same(setup));
    });
  });

  test('the bridge forwards scene events only while the probe is on', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    duoProbeEnabled.value = false;
    final calls = _mockNative(false);
    final container = ProviderContainer();
    final service = container.read(duoGeometryServiceProvider);
    await pumpEventQueue();
    expect(calls.single.arguments, {'sceneEvents': false});
    expect(service.sceneEvents, isFalse);

    duoProbeEnabled.value = true;
    await pumpEventQueue();
    expect(service.sceneEvents, isTrue);
    expect(calls.last.method, 'sceneEvents');
    expect(calls.last.arguments, {'enabled': true});

    duoProbeEnabled.value = false;
    await pumpEventQueue();
    expect(calls.last.arguments, {'enabled': false});

    container.dispose();
    await pumpEventQueue();
    expect(calls.map((c) => c.method),
        ['start', 'sceneEvents', 'sceneEvents', 'stop']);
    // A disposed container no longer follows the switch.
    duoProbeEnabled.value = true;
    await pumpEventQueue();
    expect(calls, hasLength(4));
  });
}
