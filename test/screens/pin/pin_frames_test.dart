// The PIN tools in the five frames (DESIGN.md §4, §9 B12, B36, B44, B53,
// §13 A2), laid out as the shell lays the area out:
// * cover with the number pad up (A2): plate 48–175, base PIN 217–265,
//   vector 307–355, all above the pad at 418 — the plate stays pinned;
// * spread: inputs on the left page, the plate on the right page, nothing
//   in the fold band;
// * Stand / Desk: plate and fields in the page half, the rest below the
//   fold band;
// * every tool in every frame, keyboard up and down, text ×1 and ×2: no
//   overflow.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/screens/pin/pin_prefs.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/theme/ds.dart' show kDsMono;
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/pin/pin_area.dart';

import 'pin_harness.dart';

typedef _Frame = ({
  String name,
  Size size,
  EdgeInsets padding,
  DuoGeometry? geometry,
  double keyboardTop,
});

const _phone = (
  name: 'phone',
  size: Size(402, 874),
  padding: EdgeInsets.only(top: 54, bottom: 34),
  geometry: null,
  keyboardTop: 583.0,
);
const _cover = (
  name: 'cover',
  size: Size(466, 678),
  padding: EdgeInsets.only(right: 91, bottom: 21),
  geometry: DuoGeometry(
      verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
  keyboardTop: 418.0,
);
const _spread = (
  name: 'spread',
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
  name: 'stand',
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

/// Places the area as lib/ui/home/home_shell.dart does in each frame.
class _ShellLike extends StatelessWidget {
  const _ShellLike({required this.tool});

  final PinTool? tool;

  @override
  Widget build(BuildContext context) {
    final layout = computeLayout(MediaQuery.sizeOf(context),
        MediaQuery.paddingOf(context), _geometry);
    final g = FrameGeometry.of(layout);
    final pad = MediaQuery.paddingOf(context);
    final area = PinArea(
      frame: g.frame,
      geometry: g,
      tool: tool?.name,
      onOpenTool: (_) {},
      onBack: () {},
    );
    switch (g.frame) {
      case UiFrame.phone:
        return Column(children: [
          SizedBox(height: pad.top),
          Expanded(
            child: MediaQuery.removePadding(
                context: context, removeTop: true, child: area),
          ),
        ]);
      case UiFrame.cover:
      case UiFrame.spread:
        return Stack(children: [
          Positioned.fromRect(
            rect: Rect.fromLTRB(g.content.left, 0, g.content.right,
                g.size.height - pad.bottom),
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              removeBottom: true,
              removeRight: true,
              removeLeft: g.frame == UiFrame.cover,
              child: area,
            ),
          ),
        ]);
      case UiFrame.stand:
      case UiFrame.desk:
        return Padding(
          padding: EdgeInsets.only(top: pad.top, bottom: pad.bottom),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: true,
            child: area,
          ),
        );
    }
  }
}

DuoGeometry? _geometry;

Future<void> _pump(WidgetTester tester, _Frame f, PinTool? tool,
    {bool keyboard = false, double scale = 1}) async {
  tester.view.physicalSize = f.size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding(
    left: f.padding.left,
    top: f.padding.top,
    right: f.padding.right,
    bottom: f.padding.bottom,
  );
  addTearDown(tester.view.reset);
  _geometry = f.geometry;
  await pumpPin(
    tester,
    overrides: [pinDemoFillProvider.overrideWithValue(true)],
    child: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: _ShellLike(tool: tool),
      ),
    ),
  );
  if (keyboard) {
    tester.view.viewInsets =
        FakeViewPadding(bottom: f.size.height - f.keyboardTop);
    addTearDown(tester.view.resetViewInsets);
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 400));
}

Rect _rect(WidgetTester tester, String id) => tester.getRect(byId(id).first);

/// The box of a field (its Semantics wraps the box and any line under it).
Rect _field(WidgetTester tester, String id) =>
    tester.getRect(find.ancestor(
        of: fieldById(id),
        matching: find.byWidgetPredicate(
            (w) => w is Container && w.constraints?.minHeight == 48)).first);

/// The plate's digits are JetBrains Mono: with the test font (Ahem, every
/// glyph 1 em wide) "•••• ••••" would wrap and the geometry would not be
/// the device's.
Future<void> _loadMono() async {
  final loader = FontLoader(kDsMono)
    ..addFont(Future.value(ByteData.sublistView(File(
            'assets/fonts/JetBrainsMono/JetBrainsMono-Variable.ttf')
        .readAsBytesSync())));
  await loader.load();
  // Text in Roboto (the test theme's family) rather than Ahem, so labels
  // are about as wide as on the device.
  final root = Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable)
          .parent.parent.parent.parent.parent.parent.path;
  final roboto =
      File('$root/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf');
  if (roboto.existsSync()) {
    await (FontLoader('Roboto')
          ..addFont(Future.value(ByteData.sublistView(roboto.readAsBytesSync()))))
        .load();
  }
}

void main() {
  setUpAll(_loadMono);
  setUp(() => setPinPrefs({PinPrefs.kShowLegacy: true}));

  testWidgets('A2: on the cover the plate, base PIN and vector stay above '
      'the number pad', (tester) async {
    mockPrivacyChannel(tester, screenshotsAllowedBuild: false);
    await _pump(tester, _cover, PinTool.pinShift, keyboard: true);
    await tester.showKeyboard(fieldById('pin_shift_vector'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);

    const tolerance = 6.0;
    final plate = _rect(tester, 'pin_shift_output');
    expect(plate.top, greaterThanOrEqualTo(48));
    final base = _field(tester, 'pin_shift_pin');
    final vector = _field(tester, 'pin_shift_vector');
    expect(base.top, moreOrLessEquals(217, epsilon: tolerance));
    expect(base.bottom, moreOrLessEquals(265, epsilon: tolerance));
    expect(vector.top, moreOrLessEquals(307, epsilon: tolerance));
    expect(vector.bottom, moreOrLessEquals(355, epsilon: tolerance));
    expect(vector.bottom, lessThan(418));
    expect(plate.bottom, lessThan(base.top));
  });

  testWidgets('cover, keyboard down: the plate scrolls with the page (B36)',
      (tester) async {
    mockPrivacyChannel(tester, screenshotsAllowedBuild: false);
    await _pump(tester, _cover, PinTool.pinShift);
    final base = _field(tester, 'pin_shift_pin');
    final plate = _rect(tester, 'pin_shift_output');
    expect(base.top, moreOrLessEquals(217, epsilon: 6));
    await tester.drag(byId('pin_shift_view'), const Offset(0, -200));
    await tester.pump();
    final moved = base.top - _field(tester, 'pin_shift_pin').top;
    expect(moved, greaterThan(50));
    expect(plate.top - _rect(tester, 'pin_shift_output').top,
        moreOrLessEquals(moved, epsilon: 4),
        reason: 'not pinned while the keyboard is down');
  });

  testWidgets('spread: inputs on the left page, the plate on the right page',
      (tester) async {
    mockPrivacyChannel(tester, screenshotsAllowedBuild: false);
    await _pump(tester, _spread, PinTool.pinShift);
    const fold = Rect.fromLTRB(455.5, 0, 495.5, 669);
    final plate = _rect(tester, 'pin_shift_output');
    expect(plate.left, greaterThanOrEqualTo(fold.right));
    for (final id in ['pin_shift_pin', 'pin_shift_vector', 'pin_wipe']) {
      expect(_rect(tester, id).right, lessThanOrEqualTo(fold.left), reason: id);
    }
    expect(find.text(l10n(tester).pinIntro), findsOneWidget);
  });

  for (final f in [_stand, _desk]) {
    testWidgets('${f.name}: plate and fields in the page half, the rest '
        'under the fold band', (tester) async {
      mockPrivacyChannel(tester, screenshotsAllowedBuild: false);
      await _pump(tester, f, PinTool.pinShift);
      final clear = f == _desk ? 32.0 : 20.0;
      final foldTop = 475.5 - clear;
      final foldBottom = 475.5 + clear;
      for (final id in ['pin_shift_output', 'pin_shift_pin', 'pin_shift_vector']) {
        expect(_rect(tester, id).bottom, lessThanOrEqualTo(foldTop), reason: id);
      }
      expect(_rect(tester, 'pin_shift_encode').top,
          greaterThanOrEqualTo(foldBottom));
      expect(_rect(tester, 'pin_wipe').top, lessThan(92));
    });
  }

  for (final f in [_phone, _cover, _spread, _stand, _desk]) {
    for (final tool in [null, ...PinTool.values]) {
      for (final keyboard in [false, true]) {
        for (final scale in [1.0, 2.0]) {
          testWidgets(
              '${f.name} ${tool?.name ?? 'list'} keyboard=$keyboard ×$scale: '
              'no overflow', (tester) async {
            mockPrivacyChannel(tester, screenshotsAllowedBuild: false);
            await _pump(tester, f, tool, keyboard: keyboard, scale: scale);
            if (!const bool.fromEnvironment('PIN_DEBUG')) {
              expect(tester.takeException(), isNull);
            }
          });
        }
      }
    }
  }

  testWidgets('a tool keeps its values when the cover unfolds (§8.2)',
      (tester) async {
    mockPrivacyChannel(tester, screenshotsAllowedBuild: false);
    await _pump(tester, _cover, PinTool.pinShift);
    await tester.enterText(fieldById('pin_shift_pin'), '4444');
    await tester.pump();
    tester.view.physicalSize = _spread.size;
    tester.view.padding = const FakeViewPadding(right: 84, bottom: 20);
    _geometry = _spread.geometry;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(fieldText(tester, 'pin_shift_pin'), '4444');
    expect(_rect(tester, 'pin_shift_pin').right, lessThanOrEqualTo(455.5));
  });
}
