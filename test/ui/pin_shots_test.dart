// Renders the PIN tab (DESIGN.md §9 B11–B15, B36, B44, B53, §13 A2) in
// every frame with real fonts, for a side-by-side check against
// docs/design/boards. Off by default:
//   flutter test test/ui/pin_shots_test.dart --dart-define=SHOTS_DIR=/abs/dir
// writes <dir>/<frame>-pin-<scene>.png (2×). The harness is the one of
// test/ui/shots_test.dart.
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
import 'package:vault_approver/screens/pin/pin_prefs.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/services/privacy_service.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';

import '../screens/pin/pin_harness.dart'
    show byId, fieldById, inlineRunner, mockPrivacyChannel;

const _dir = String.fromEnvironment('SHOTS_DIR');

typedef _Frame = ({
  String name,
  Size size,
  EdgeInsets padding,
  DuoGeometry? geometry,
  double keyboardTop,
});

const _phone = (
  name: 'ph',
  size: Size(402, 874),
  padding: EdgeInsets.only(top: 54, bottom: 34),
  geometry: null,
  keyboardTop: 583.0,
);
const _cover = (
  name: 'out',
  size: Size(466, 678),
  padding: EdgeInsets.only(right: 91, bottom: 21),
  geometry: DuoGeometry(
      verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
  keyboardTop: 418.0,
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
  keyboardTop: 369.0,
);
const _stand = (
  name: 'inP',
  size: Size(669, 951),
  padding: EdgeInsets.only(top: 40, bottom: 20),
  geometry: DuoGeometry(
      fold: Rect.fromLTRB(0, 455.5, 669, 495.5), hinge: HingeStatus.flat),
  keyboardTop: 611.0,
);
const _desk = (
  name: 'desk',
  size: Size(669, 951),
  padding: EdgeInsets.only(top: 40, bottom: 20),
  geometry: DuoGeometry(
      fold: Rect.fromLTRB(0, 455.5, 669, 495.5), hinge: HingeStatus.halfOpen),
  keyboardTop: 611.0,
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

/// One scene of the PIN tab.
typedef _Scene = ({
  String name,
  String? tool,
  bool demoFill,
  bool keyboard,
  String? focus,
  Future<void> Function(WidgetTester tester)? act,
});

Future<void> _shot(WidgetTester tester, _Frame f, _Scene scene,
    {Brightness brightness = Brightness.dark}) async {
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
  // A release build: no "test build" banner in the shots.
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel(PrivacyService.channelName),
    (call) async => switch (call.method) {
      'isScreenCaptured' || 'isScreenshotsAllowedBuild' => false,
      'systemShowsCopyConfirmation' => false,
      _ => true,
    },
  );
  SharedPreferences.setMockInitialValues({
    PinPrefs.kPin24BannerAck: true,
    PinPrefs.kShowLegacy: true,
  });
  final prefs = await SharedPreferences.getInstance();
  final key = GlobalKey();
  final nav = HomeNav(
    tab: HomeTab.pin,
    pin: [const PinRoot(), if (scene.tool != null) PinToolPage(scene.tool!)],
  );
  await tester.pumpWidget(ProviderScope(
    overrides: [
      settingsServiceProvider.overrideWithValue(SettingsService(prefs)),
      ...runtimeDemoOverrides(),
      pinComputeRunnerProvider.overrideWithValue(inlineRunner),
      pinDemoFillProvider.overrideWithValue(scene.demoFill),
      homeNavProvider.overrideWith((ref) => HomeNavNotifier(nav)),
    ],
    child: RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        themeMode:
            brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        builder: (context, child) => AppFrame(
          duoGeometry: ValueNotifier<DuoGeometry?>(f.geometry),
          child: child!,
        ),
        home: const HomeShell(),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  if (scene.act != null) await scene.act!(tester);
  if (scene.focus != null) {
    final field = fieldById(scene.focus!);
    if (field.evaluate().isNotEmpty) {
      await tester.showKeyboard(field);
      await tester.pump();
    }
  }
  if (scene.keyboard) {
    tester.view.viewInsets =
        FakeViewPadding(bottom: (f.size.height - f.keyboardTop) * 2);
    addTearDown(tester.view.resetViewInsets);
  }
  await tester.pump(const Duration(milliseconds: 600));
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('$_dir/${f.name}-pin-${scene.name}'
        '${brightness == Brightness.light ? '-light' : ''}.png');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
  await tester.pumpWidget(const SizedBox());
}

Future<void> _reveal(WidgetTester tester) async {
  final show = byId('pin_result_show');
  if (show.evaluate().isNotEmpty) {
    await tester.tap(show.first);
    await tester.pump();
  }
}

void main() {
  setUpAll(() async {
    if (_dir.isNotEmpty) await _loadFonts();
  });

  final scenes = <_Scene>[
    (name: 'tools', tool: null, demoFill: false, keyboard: false, focus: null, act: null),
    (name: 'shift', tool: 'pinShift', demoFill: true, keyboard: false, focus: null, act: _reveal),
    (name: 'shift-keyboard', tool: 'pinShift', demoFill: true, keyboard: true, focus: 'pin_shift_vector', act: null),
    (name: 'pin24', tool: 'pin24', demoFill: true, keyboard: false, focus: null, act: null),
    (name: 'pin24-keyboard', tool: 'pin24', demoFill: true, keyboard: true, focus: 'pin24_nickname', act: null),
    (name: 'yubikey', tool: 'yubikey', demoFill: false, keyboard: false, focus: null, act: null),
    (name: 'legacy', tool: 'legacyMask', demoFill: false, keyboard: false, focus: null, act: null),
  ];

  for (final f in [_phone, _cover, _spread, _stand, _desk]) {
    for (final scene in scenes) {
      testWidgets('${f.name} pin ${scene.name}', (tester) async {
        await _shot(tester, f, scene);
        expect(tester.takeException(), isNull);
      }, skip: _dir.isEmpty);
    }
  }
  for (final f in [_phone, _cover, _spread]) {
    testWidgets('${f.name} pin light', (tester) async {
      await _shot(tester, f, scenes[1], brightness: Brightness.light);
      expect(tester.takeException(), isNull);
    }, skip: _dir.isEmpty);
  }
}
