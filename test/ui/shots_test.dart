// Renders the new UI (DESIGN.md §9) in every frame with real fonts, for a
// side-by-side check against docs/design/boards. Off by default:
//   flutter test test/ui/shots_test.dart --dart-define=SHOTS_DIR=/abs/dir
// writes <dir>/<frame>-<scene>.png (2×).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_fixtures.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/widgets/unlock_shell.dart';

import '../screens/pin/pin_harness.dart' show inlineRunner, mockPrivacyChannel;

const _dir = String.fromEnvironment('SHOTS_DIR');

typedef _Frame = ({
  String name,
  Size size,
  EdgeInsets padding,
  DuoGeometry? geometry,
});

const _phone = (
  name: 'ph',
  size: Size(402, 874),
  padding: EdgeInsets.only(top: 54, bottom: 34),
  geometry: null,
);
const _cover = (
  name: 'out',
  size: Size(466, 678),
  padding: EdgeInsets.only(right: 91, bottom: 21),
  geometry: DuoGeometry(verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
);
const _spread = (
  name: 'inL',
  size: Size(951, 669),
  padding: EdgeInsets.only(right: 84, bottom: 20),
  geometry: DuoGeometry(
    fold: Rect.fromLTRB(455.5, 0, 495.5, 669),
    verticalBarEdge: VerticalBarEdge.trailing,
    hinge: HingeStatus.flat,
  ),
);
const _stand = (
  name: 'inP',
  size: Size(669, 951),
  padding: EdgeInsets.only(top: 40, bottom: 20),
  geometry: DuoGeometry(fold: Rect.fromLTRB(0, 455.5, 669, 495.5), hinge: HingeStatus.flat),
);
const _desk = (
  name: 'desk',
  size: Size(669, 951),
  padding: EdgeInsets.only(top: 40, bottom: 20),
  geometry: DuoGeometry(fold: Rect.fromLTRB(0, 455.5, 669, 495.5), hinge: HingeStatus.halfOpen),
);

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final p in paths) {
      final f = File(p);
      if (f.existsSync()) {
        loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      }
    }
    await loader.load();
  }

  const sf = ['/System/Library/Fonts/SFNS.ttf'];
  for (final fam in ['Roboto', '.SF UI Text', '.SF UI Display', 'CupertinoSystemText', 'CupertinoSystemDisplay']) {
    await load(fam, sf);
  }
  await load('JetBrains Mono', ['assets/fonts/JetBrainsMono/JetBrainsMono-Variable.ttf']);
}

Future<void> _shot(WidgetTester tester, _Frame f, String scene,
    {HomeNav? nav, Brightness brightness = Brightness.dark,
    Future<void> Function()? act, Widget? home}) async {
  tester.view.physicalSize = f.size * 2;
  tester.view.devicePixelRatio = 2;
  tester.view.padding = FakeViewPadding(
    left: f.padding.left * 2,
    top: f.padding.top * 2,
    right: f.padding.right * 2,
    bottom: f.padding.bottom * 2,
  );
  addTearDown(tester.view.reset);
  mockPrivacyChannel(tester);
  final prefs = await SharedPreferences.getInstance();
  final key = GlobalKey();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      settingsServiceProvider.overrideWithValue(SettingsService(prefs)),
      ...runtimeDemoOverrides(),
      pinComputeRunnerProvider.overrideWithValue(inlineRunner),
      if (nav != null) homeNavProvider.overrideWith((ref) => HomeNavNotifier(nav)),
    ],
    child: RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        builder: (context, child) => AppFrame(
          duoGeometry: ValueNotifier<DuoGeometry?>(f.geometry),
          child: child!,
        ),
        home: home ?? const HomeShell(),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  if (act != null) await act();
  await tester.pump(const Duration(milliseconds: 600));
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('$_dir/${f.name}-$scene${brightness == Brightness.light ? '-light' : ''}.png');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
  await tester.pumpWidget(const SizedBox());
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    if (_dir.isNotEmpty) await _loadFonts();
  });

  const requests = HomeNav();
  const verifyA = HomeNav(requests: [RequestsRoot(), VerifyPage('demo-a')]);
  const verifyB = HomeNav(requests: [RequestsRoot(), VerifyPage('demo-b')]);
  const verifyC = HomeNav(requests: [RequestsRoot(), VerifyPage('demo-c')]);
  const history = HomeNav(requests: [RequestsRoot(), HistoryPage()]);
  const historyDetail =
      HomeNav(requests: [RequestsRoot(), HistoryPage(), HistoryDetailPage('demo-h-1')]);
  const settings = HomeNav(tab: HomeTab.settings);
  const pin = HomeNav(tab: HomeTab.pin);

  final scenes = <(String, HomeNav)>[
    ('requests', requests),
    ('verify-a', verifyA),
    ('verify-b', verifyB),
    ('verify-c', verifyC),
    ('history', history),
    ('history-detail', historyDetail),
    ('settings', settings),
    ('pin', pin),
  ];

  for (final f in [_phone, _cover, _spread, _stand, _desk]) {
    for (final (name, nav) in scenes) {
      testWidgets('${f.name} $name', (tester) async {
        await _shot(tester, f, name, nav: nav);
        expect(tester.takeException(), isNull);
      }, skip: _dir.isEmpty);
    }
  }
  for (final f in [_phone, _cover, _spread, _stand]) {
    testWidgets('${f.name} lock', (tester) async {
      await _shot(tester, f, 'lock',
          home: const UnlockShell(locked: true, child: LockSkeleton()));
    }, skip: _dir.isEmpty);
  }
  for (final f in [_phone, _cover, _spread]) {
    testWidgets('${f.name} light', (tester) async {
      await _shot(tester, f, 'verify-a', nav: verifyA, brightness: Brightness.light);
      await _shot(tester, f, 'requests', nav: requests, brightness: Brightness.light);
    }, skip: _dir.isEmpty);
  }
}
