// The App wires the iPhone Duo bridge (plan DUO-29/30): the fold the native
// side reports reaches every route's MediaQuery.displayFeatures and the
// AdaptiveScope; without a native side nothing changes.
import 'dart:ui' show DisplayFeatureState;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/debug/duo_probe.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/user_session.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/services/secure_storage_service.dart';
import 'package:vault_approver/services/settings_service.dart';

class _NoSession extends SecureStorageService {
  @override
  Future<UserSession?> loadSession() async => null;
}

const _duo = MethodChannel(DuoGeometryService.channelName);

Future<void> _pumpApp(WidgetTester tester, {required bool ios}) async {
  tester.view.physicalSize = const Size(951, 669) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final settings = SettingsService(await SharedPreferences.getInstance());
  await tester.pumpWidget(ProviderScope(
    overrides: [
      settingsServiceProvider.overrideWithValue(settings),
      secureStorageProvider.overrideWithValue(_NoSession()),
      duoGeometryServiceProvider.overrideWith((ref) {
        final service = DuoGeometryService(supported: ios);
        service.start();
        ref.onDispose(service.dispose);
        return service;
      }),
    ],
    child: const App(),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Vault Approver',
      packageName: 'com.vaultapprover.app',
      version: '1.0.5',
      buildNumber: '35',
      buildSignature: '',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(
      _duo,
      (call) async => call.method == 'start'
          ? {
              'seq': 1,
              'hinge': 'partiallyOpen',
              'division': [
                {
                  'x': 455.5,
                  'y': 0.0,
                  'width': 40.0,
                  'height': 669.0,
                  'active': true,
                },
              ],
              'verticalBarEdge': 'trailing',
              'window': [951.0, 669.0],
            }
          : null,
    );
  });

  tearDown(() => TestDefaultBinaryMessengerBinding
      .instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_duo, null));

  testWidgets('the reported fold reaches the routes and the layout',
      (tester) async {
    await _pumpApp(tester, ios: true);
    final context = tester.element(find.byType(SetupScreen));
    final feature = MediaQuery.of(context).displayFeatures.single;
    expect(feature.bounds, const Rect.fromLTWH(455.5, 0, 40, 669));
    expect(feature.state, DisplayFeatureState.postureHalfOpened);
    final layout = AdaptiveScope.of(context);
    expect(layout.foldMeasured, isTrue);
    expect(layout.railEdge, RailEdge.right);
  });

  testWidgets('without a native side: no display features, estimated seam',
      (tester) async {
    await _pumpApp(tester, ios: false);
    final context = tester.element(find.byType(SetupScreen));
    expect(MediaQuery.of(context).displayFeatures, isEmpty);
    final layout = AdaptiveScope.of(context);
    expect(layout.foldMeasured, isFalse);
    expect(layout.railEdge, RailEdge.none);
  });

  testWidgets('without DUO_PROBE the App has no probe', (tester) async {
    await _pumpApp(tester, ios: true);
    expect(find.byType(DuoProbeHost), findsNothing);
  }, skip: kDuoProbe);

  testWidgets(
      'DUO_PROBE build: the probe wraps the routes and three fingers open '
      'it before login', (tester) async {
    addTearDown(() => DuoProbe.visible.value = false);
    await _pumpApp(tester, ios: true);
    expect(find.byType(DuoProbeHost), findsOneWidget);
    // The setup screen has no GlassTopBar: the three-finger touch is the
    // way in there.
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
    // The engine reports no fold; the app's routes get the bridge's.
    final dump = DuoProbe.log.dump();
    expect(dump, contains('engineDisplayFeatures none'));
    expect(dump, isNot(contains('engineDisplayFeatures none →')));
    expect(dump,
        contains('appDisplayFeatures none → fold/postureHalfOpened 455.5,0'));
  }, skip: !kDuoProbe);
}
