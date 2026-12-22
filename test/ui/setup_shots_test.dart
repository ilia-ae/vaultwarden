// Renders the Setup flow (DESIGN.md §9.3 B17–B22, B38, B46) in every frame
// with real fonts, for a side-by-side check against docs/design/boards.
// Off by default:
//   flutter test test/ui/setup_shots_test.dart --dart-define=SHOTS_DIR=/abs/dir
// writes <dir>/<frame>-setup-<scene>.png (2×).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/screens/setup_screen.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/ui/requests/request_view.dart';

import '../screens/pin/pin_harness.dart' show mockPrivacyChannel;
import '../screens/screen_harness.dart' show FakeBiometrics;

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
  geometry: DuoGeometry(
      verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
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
  geometry: DuoGeometry(
      fold: Rect.fromLTRB(0, 455.5, 669, 495.5), hinge: HingeStatus.flat),
);
const _desk = (
  name: 'desk',
  size: Size(669, 951),
  padding: EdgeInsets.only(top: 40, bottom: 20),
  geometry: DuoGeometry(
      fold: Rect.fromLTRB(0, 455.5, 669, 495.5), hinge: HingeStatus.halfOpen),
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
  for (final fam in [
    'Roboto',
    '.SF UI Text',
    '.SF UI Display',
    'CupertinoSystemText',
    'CupertinoSystemDisplay'
  ]) {
    await load(fam, sf);
  }
  await load('JetBrains Mono',
      ['assets/fonts/JetBrainsMono/JetBrainsMono-Variable.ttf']);
}

Future<void> _shot(
  WidgetTester tester,
  _Frame f,
  String scene,
  SetupPreview preview, {
  Brightness brightness = Brightness.dark,
  Locale locale = const Locale('en'),
  double keyboard = 0,
}) async {
  tester.view.physicalSize = f.size * 2;
  tester.view.devicePixelRatio = 2;
  tester.view.padding = FakeViewPadding(
    left: f.padding.left * 2,
    top: f.padding.top * 2,
    right: f.padding.right * 2,
    bottom: f.padding.bottom * 2,
  );
  if (keyboard > 0) {
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 2);
  }
  addTearDown(tester.view.reset);
  mockPrivacyChannel(tester);
  final prefs = await SharedPreferences.getInstance();
  final key = GlobalKey();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      settingsServiceProvider.overrideWithValue(SettingsService(prefs)),
      biometricServiceProvider.overrideWithValue(FakeBiometrics()),
      biometricKindProvider.overrideWithValue(
          f.geometry == null ? BiometricKind.faceId : BiometricKind.touchId),
    ],
    child: RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        themeMode:
            brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        builder: (context, child) => AppFrame(
          duoGeometry: ValueNotifier<DuoGeometry?>(f.geometry),
          child: child!,
        ),
        home: SetupScreen(preview: preview),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 600));
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final suffix = [
    if (brightness == Brightness.light) 'light',
    if (locale.languageCode != 'en') locale.languageCode,
  ].map((s) => '-$s').join();
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('$_dir/${f.name}-setup-$scene$suffix.png');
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

  const version = '1.2.0 (42)';
  final cert = SetupPreview.demoCertificate();
  final scenes = <(String, SetupPreview)>[
    ('welcome', const SetupPreview(page: SetupPage.welcome, version: version)),
    (
      'server',
      SetupPreview(page: SetupPage.server, certificate: cert, version: version)
    ),
    (
      'cert',
      SetupPreview(
          page: SetupPage.certificate, certificate: cert, version: version)
    ),
    (
      'account',
      const SetupPreview(
          page: SetupPage.account,
          email: 'alex@example.com',
          password: 'correct horse',
          version: version)
    ),
    (
      'account-error',
      const SetupPreview(
          page: SetupPage.account,
          email: 'alex@example.com',
          password: 'correct horse',
          wrongPassword: true,
          version: version)
    ),
    (
      '2fa-method',
      const SetupPreview(page: SetupPage.twoStepMethod, version: version)
    ),
    (
      '2fa-code',
      const SetupPreview(page: SetupPage.code, code: '481', version: version)
    ),
    // Step 4 (§8.3; no board of its own: the §9.3 step layout).
    (
      'touchid',
      const SetupPreview(page: SetupPage.biometric, version: version)
    ),
  ];

  for (final f in [_phone, _cover, _spread, _stand, _desk]) {
    for (final (name, preview) in scenes) {
      testWidgets('${f.name} $name', (tester) async {
        await _shot(tester, f, name, preview);
        expect(tester.takeException(), isNull);
      }, skip: _dir.isEmpty);
    }
  }
  testWidgets('ph account, keyboard up', (tester) async {
    await _shot(
        tester,
        _phone,
        'account-keyboard',
        const SetupPreview(
            page: SetupPage.account,
            email: 'alex@example.com',
            password: 'correct horse',
            version: version),
        keyboard: 336);
  }, skip: _dir.isEmpty);
  testWidgets('out server, keyboard up', (tester) async {
    await _shot(
        tester,
        _cover,
        'server-keyboard',
        SetupPreview(
            page: SetupPage.server, certificate: cert, version: version),
        keyboard: 260);
  }, skip: _dir.isEmpty);
  for (final f in [_phone, _spread]) {
    testWidgets('${f.name} light', (tester) async {
      await _shot(
          tester,
          f,
          'server',
          SetupPreview(
              page: SetupPage.server, certificate: cert, version: version),
          brightness: Brightness.light);
      await _shot(
          tester,
          f,
          '2fa-code',
          const SetupPreview(
              page: SetupPage.code, code: '481', version: version),
          brightness: Brightness.light);
    }, skip: _dir.isEmpty);
  }
  for (final f in [_phone, _spread]) {
    testWidgets('${f.name} arabic', (tester) async {
      await _shot(
          tester,
          f,
          'account-error',
          const SetupPreview(
              page: SetupPage.account,
              email: 'alex@example.com',
              password: 'correct horse',
              wrongPassword: true,
              version: version),
          locale: const Locale('ar'));
    }, skip: _dir.isEmpty);
  }
}
