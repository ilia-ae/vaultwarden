// Verify with the type-word keyboard up, in the frames §5.9 did not draw
// (Duo audit G3 / O1 / O3): the cover and the iPhone in landscape, the
// spread, the iPad in landscape, Stand and Desk. The field being typed into
// and Deny | Approve stay above the keyboard (§1.6: Deny is always one tap),
// nothing tappable enters the fold band, and the cover and the iPhone in
// portrait keep what §5.9 draws (the dock right under the field). The
// keyboard stays up while the layout changes around the field (it is moved,
// not rebuilt), and a keyboard that changes height re-arms Approve (the dock
// rides on it).
//
// And (O4) the one PIN sheet that takes the keyboard as it opens, PIN
// Shift's vector form: on Stand / Desk it opens in the top half, clear of
// the keyboard in the bottom half.
//
// The keyboard is raised as on iOS: the view gets the inset and loses the
// bottom safe area it covers (board_shots_test.dart does the same).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/services/shift_vectors.dart';
import 'package:vault_approver/ui/frame.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';
import 'package:vault_approver/ui/kit/decision.dart';
import 'package:vault_approver/ui/kit/phrase.dart';
import 'package:vault_approver/ui/kit/signal.dart';
import 'package:vault_approver/ui/requests/requests_list.dart' show AlsoWaiting;

import 'ui_harness.dart';

/// The Duo closed, on its side: the bar (and the strip) on the right.
const coverLandscape = UiWindow(
  'cover landscape 678×466',
  Size(678, 466),
  EdgeInsets.only(right: 84, bottom: 21),
  DuoGeometry(
      verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
);

/// An iPhone on its side: still the phone frame (plan RD-30a).
const phoneLandscape = UiWindow('phone landscape 874×402', Size(874, 402),
    EdgeInsets.only(left: 62, right: 62, bottom: 21));

/// The type-word field (its 48 pt box).
final Finder _field = find.byType(TypeWordField);
final Finder _textField =
    find.descendant(of: _field, matching: find.byType(TextField));

Rect _rect(WidgetTester tester, String id) => tester.getRect(byId(id).last);

FrameGeometry _geometry(WidgetTester tester) =>
    FrameGeometry.fromContext(tester.element(find.byType(HomeShell)));

DockState _dock(WidgetTester tester) =>
    tester.widget<DecisionDock>(find.byType(DecisionDock).last).state;

/// Raises (or, with 0, lowers) a keyboard [kb] tall in [w].
void _keyboard(WidgetTester tester, UiWindow w, double kb) {
  tester.view.padding = FakeViewPadding(
    left: w.padding.left * 3,
    top: w.padding.top * 3,
    right: w.padding.right * 3,
    bottom: kb > 0 ? 0 : w.padding.bottom * 3,
  );
  tester.view.viewInsets = FakeViewPadding(bottom: kb * 3);
}

/// Opens Verify for list row 0 of [n] requests (each asks for word 3),
/// focuses its type-word field and raises a keyboard [kb] tall.
Future<Ui> _typing(WidgetTester tester, UiWindow w, double kb,
    {int n = 1, double textScale = 1}) async {
  final requests = [for (var i = 1; i <= n; i++) pendingRequest('r$i')];
  final ui = await pumpShell(tester,
      window: w,
      requests: requests,
      textScale: textScale,
      words: {for (final r in requests) r.id: 3});
  addTearDown(tester.view.resetViewInsets);
  await tester.ensureVisible(byId('request_row_0').first);
  await tester.pump();
  await tester.tap(byId('request_row_0').first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.showKeyboard(_textField);
  _keyboard(tester, w, kb);
  await tester.pump();
  // Past the guard the keyboard re-armed (and the caret's scroll into view).
  await tester.pump(const Duration(milliseconds: 700));
  return ui;
}

/// Whether a tap at the centre of [f] reaches it (nothing drawn over it).
bool _hittable(WidgetTester tester, Finder f) {
  final target = tester.renderObject(f.last);
  final hits = tester.hitTestOnBinding(tester.getCenter(f.last));
  return hits.path.any((e) => e.target == target);
}

/// The field and Deny | Approve above a keyboard whose top is [kbTop]: the
/// field under the band (not scrolled under it), the dock under the field,
/// Approve trailing, both live; the keyboard still up.
void _expectAboveKeyboard(WidgetTester tester, double kbTop) {
  final band = tester.getRect(find.byType(SignalBand));
  final field = tester.getRect(_field);
  final deny = _rect(tester, 'btn_deny');
  final approve = _rect(tester, 'btn_approve');
  expect(field.top, greaterThanOrEqualTo(band.bottom),
      reason: 'the field is in view, not under the band');
  expect(field.bottom, lessThanOrEqualTo(kbTop), reason: 'field $field');
  expect(deny.top, greaterThanOrEqualTo(field.bottom + 12),
      reason: 'the dock is under the field');
  expect(deny.bottom, lessThanOrEqualTo(kbTop), reason: 'Deny $deny');
  expect(approve.bottom, lessThanOrEqualTo(kbTop), reason: 'Approve $approve');
  expect(deny.top, approve.top);
  expect(deny.right, lessThan(approve.left), reason: 'R2: Approve trailing');
  expect(_hittable(tester, _textField), isTrue, reason: 'the field');
  expect(_hittable(tester, byId('btn_deny')), isTrue, reason: 'Deny');
  expect(tester.testTextInput.isVisible, isTrue, reason: 'the keyboard');
  expect(tester.takeException(), isNull);
}

/// Deny takes one tap (§1.6), keyboard up.
Future<void> _denyOneTap(WidgetTester tester, Ui ui) async {
  await tester.tap(byId('btn_deny').last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  expect(ui.spy.denied, hasLength(1));
}

/// PIN Shift's add form on [w], its name field focused, the keyboard [kb]
/// tall.
Future<Ui> _shiftForm(WidgetTester tester, UiWindow w, double kb) async {
  final ui = await pumpShell(tester,
      window: w,
      nav: HomeNav(
          tab: HomeTab.pin,
          pin: [const PinRoot(), PinToolPage(PinTool.pinShift.name)]),
      overrides: [
        shiftVectorStoreProvider.overrideWithValue(InMemoryShiftVectorStore()),
      ]);
  addTearDown(tester.view.resetViewInsets);
  await tester.ensureVisible(byId('pin_shift_saved'));
  await tester.pump();
  await tester.tap(byId('pin_shift_saved'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.tap(byId('pin_shift_add'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  _keyboard(tester, w, kb);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  return ui;
}

void main() {
  group(
      'G3 · compare-and-type with little room: the cover and the iPhone '
      'on their side', () {
    for (final n in [1, 2]) {
      testWidgets(
          'cover landscape, $n waiting, a 200 pt keyboard: the field and the '
          'dock above it, no pace strip', (tester) async {
        final ui = await _typing(tester, coverLandscape, 200, n: n);
        _expectAboveKeyboard(tester, 266);
        // The dock is pinned above the keyboard: 8 from its top.
        expect(_rect(tester, 'btn_approve').bottom, 258);
        expect(find.byType(PaceStrip), findsNothing);
        // The strip keeps Back.
        expect(_rect(tester, 'btn_back').left,
            greaterThanOrEqualTo(_rect(tester, 'btn_approve').right));
        await _denyOneTap(tester, ui);
        await finish(tester, ui);
      });

      testWidgets(
          'iPhone landscape, $n waiting, a 170 pt keyboard: the field and '
          'the dock above it, nothing overflows', (tester) async {
        final ui = await _typing(tester, phoneLandscape, 170, n: n);
        _expectAboveKeyboard(tester, 232);
        expect(_rect(tester, 'btn_approve').bottom, 224);
        expect(find.byType(PaceStrip), findsNothing);
        await _denyOneTap(tester, ui);
        await finish(tester, ui);
      });
    }

    for (final n in [1, 2]) {
      testWidgets(
          'iPhone landscape at accessibility sizes, $n waiting: the band '
          'scrolls with the body, the field stays in view above the two-row '
          'dock', (tester) async {
        final ui = await _typing(tester, phoneLandscape, 170,
            n: n, textScale: 2);
        final field = tester.getRect(_field);
        final deny = _rect(tester, 'btn_deny');
        final approve = _rect(tester, 'btn_approve');
        // Before, the band stayed pinned: the column overflowed by 4 pt and
        // the field sat under the band.
        expect(tester.takeException(), isNull);
        expect(field.top, greaterThanOrEqualTo(0));
        expect(field.bottom, lessThanOrEqualTo(deny.top - 12));
        // AX: Deny on top, Approve below it, 8 above the keyboard.
        expect(approve.top, greaterThanOrEqualTo(deny.bottom));
        expect(approve.bottom, 224);
        expect(_hittable(tester, _textField), isTrue, reason: 'the field');
        expect(_hittable(tester, byId('btn_deny')), isTrue, reason: 'Deny');
        expect(tester.testTextInput.isVisible, isTrue);
        await _denyOneTap(tester, ui);
        await finish(tester, ui);
      });
    }

    testWidgets(
        'cover landscape: a keyboard that changes height moves the dock and '
        're-arms Approve', (tester) async {
      final ui = await _typing(tester, coverLandscape, 200);
      await tester.enterText(_textField, 'charlie');
      await tester.pump(const Duration(milliseconds: 600));
      expect(_dock(tester), DockState.ready);
      final before = _rect(tester, 'btn_approve');
      _keyboard(tester, coverLandscape, 240);
      await tester.pump();
      expect(_rect(tester, 'btn_approve').bottom, before.bottom - 40);
      expect(_dock(tester), DockState.arming);
      await tester.tap(byId('btn_approve').last, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 499));
      await tester.tap(byId('btn_approve').last, warnIfMissed: false);
      await tester.pump();
      expect(ui.spy.approved, isEmpty);
      expect(ui.bio.reasons, isEmpty);
      await tester.pump(const Duration(milliseconds: 2));
      expect(_dock(tester), DockState.ready);
      expect(tester.takeException(), isNull);
      await finish(tester, ui);
    });
  });

  group(
      'O1 · the spread and the iPad in landscape: the page ends at the '
      'keyboard', () {
    for (final n in [1, 2]) {
      testWidgets(
          'spread, $n waiting, keyboard top 369: the field and the dock '
          'above it, off the fold band', (tester) async {
        final ui = await _typing(tester, spread, 300, n: n);
        _expectAboveKeyboard(tester, 369);
        final fold = _geometry(tester).fold!;
        for (final r in [
          tester.getRect(_field),
          _rect(tester, 'btn_deny'),
          _rect(tester, 'btn_approve'),
        ]) {
          expect(r.left, greaterThanOrEqualTo(fold.right), reason: '$r');
        }
        // The dock rides on the keyboard: 8 above it.
        expect(_rect(tester, 'btn_approve').bottom, 361);
        await _denyOneTap(tester, ui);
        await finish(tester, ui);
      });
    }

    testWidgets('iPad landscape, keyboard top 420', (tester) async {
      final ui = await _typing(tester, ipadLandscape, 400);
      _expectAboveKeyboard(tester, 420);
      expect(_rect(tester, 'btn_approve').bottom, 412);
      await _denyOneTap(tester, ui);
      await finish(tester, ui);
    });
  });

  group(
      'O3 · Stand and Desk: the field in the read zone, the dock 12 above '
      'the keyboard, below the fold band', () {
    for (final w in [stand, desk]) {
      for (final kb in [340.0, 270.0]) {
        final kbTop = w.size.height - kb;
        testWidgets(
            '$w, keyboard top $kbTop, 2 waiting: compare-and-type in the '
            'read zone; "Also waiting" and the hint hide', (tester) async {
          final ui = await _typing(tester, w, kb, n: 2);
          final fold = _geometry(tester).fold!;
          final band = tester.getRect(find.byType(SignalBand));
          final field = tester.getRect(_field);
          final deny = _rect(tester, 'btn_deny');
          final approve = _rect(tester, 'btn_approve');
          expect(field.top, greaterThanOrEqualTo(band.bottom));
          expect(field.bottom, lessThanOrEqualTo(fold.top - 16),
              reason: 'the field keeps 16 off the fold band: $field');
          expect(deny.bottom, kbTop - 12);
          expect(approve.bottom, kbTop - 12);
          expect(deny.top, greaterThanOrEqualTo(fold.bottom),
              reason: 'nothing tappable in the fold band: $deny');
          expect(deny.right, lessThan(approve.left));
          expect(find.byType(AlsoWaiting), findsNothing);
          expect(byId('text_approve_caption'), findsNothing);
          // Compare-and-type (§5.9): compact band, no question.
          expect(band.height, 44);
          expect(byId('text_verify_question'), findsNothing);
          expect(_hittable(tester, _textField), isTrue);
          expect(_hittable(tester, byId('btn_deny')), isTrue);
          expect(tester.testTextInput.isVisible, isTrue);
          expect(tester.takeException(), isNull);
          await _denyOneTap(tester, ui);
          await finish(tester, ui);
        });
      }

      testWidgets(
          '$w, a keyboard too tall for the dock below the band: the dock at '
          'the foot of the read zone', (tester) async {
        final ui = await _typing(tester, w, 420);
        final fold = _geometry(tester).fold!;
        final field = tester.getRect(_field);
        final deny = _rect(tester, 'btn_deny');
        final approve = _rect(tester, 'btn_approve');
        expect(deny.bottom, fold.top - 16);
        expect(approve.bottom, fold.top - 16);
        expect(field.bottom, lessThanOrEqualTo(deny.top - 12));
        expect(deny.right, lessThan(approve.left));
        expect(_hittable(tester, byId('btn_deny')), isTrue);
        expect(tester.takeException(), isNull);
        await _denyOneTap(tester, ui);
        await finish(tester, ui);
      });

      testWidgets(
          '$w: the keyboard goes, the field and "Also waiting" are back below '
          'the band', (tester) async {
        final ui = await _typing(tester, w, 340, n: 2);
        FocusManager.instance.primaryFocus?.unfocus();
        _keyboard(tester, w, 0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        final fold = _geometry(tester).fold!;
        // V-INP: the field 16 below the fold band (Stand 511.5, Desk 523.5).
        expect(tester.getRect(_field).top, fold.bottom + 16);
        expect(find.byType(AlsoWaiting), findsOneWidget);
        expect(byId('text_verify_question'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }
  });

  group(
      '§5.9 in portrait: the cover and the iPhone keep the dock under the '
      'field', () {
    // With the test font (its label wraps to two lines, so the numbers are
    // below DESIGN's B27 ones); the signal card and the plate of §13 A11.
    final cases = [
      (
        w: cover,
        kb: 260.0,
        n: 1,
        field: const Rect.fromLTRB(16, 214.5, 359, 262.5),
        approve: const Rect.fromLTRB(193.5, 274.5, 359, 324.5),
      ),
      (
        w: cover,
        kb: 260.0,
        n: 2,
        field: const Rect.fromLTRB(16, 262.5, 359, 310.5),
        approve: const Rect.fromLTRB(193.5, 322.5, 359, 372.5),
      ),
      (
        w: phone,
        kb: 336.0,
        n: 1,
        field: const Rect.fromLTRB(16, 324.2, 386, 372.2),
        approve: const Rect.fromLTRB(207, 384.2, 386, 434.2),
      ),
      (
        w: phone,
        kb: 336.0,
        n: 2,
        field: const Rect.fromLTRB(16, 372.2, 386, 420.2),
        approve: const Rect.fromLTRB(207, 432.2, 386, 482.2),
      ),
    ];
    for (final c in cases) {
      testWidgets('${c.w}, ${c.n} waiting: unchanged, the pace strip stays',
          (tester) async {
        final ui = await _typing(tester, c.w, c.kb, n: c.n);
        expect(tester.getRect(_field), rectMoreOrLessEquals(c.field, epsilon: 0.1));
        expect(_rect(tester, 'btn_approve'),
            rectMoreOrLessEquals(c.approve, epsilon: 0.1));
        expect(
            find.byType(PaceStrip), c.n >= 2 ? findsOneWidget : findsNothing);
        _expectAboveKeyboard(tester, c.w.size.height - c.kb);
        await finish(tester, ui);
      });
    }
  });

  group('the keyboard stays up when the layout changes around the field', () {
    for (final (w, kb) in [(cover, 260.0), (phone, 336.0), (stand, 340.0)]) {
      testWidgets(
          '$w: compare-and-type moves the field, it keeps its input '
          'connection', (tester) async {
        final ui = await pumpShell(tester, window: w, words: {'r1': 3});
        addTearDown(tester.view.resetViewInsets);
        await tester.tap(byId('request_row_0').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        await tester.showKeyboard(_textField);
        final editable =
            find.descendant(of: _field, matching: find.byType(EditableText));
        final before = tester.state(editable);
        _keyboard(tester, w, kb);
        await tester.pump();
        expect(identical(tester.state(editable), before), isTrue);
        expect(tester.testTextInput.hasAnyClients, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(tester.testTextInput.log.map((m) => m.method),
            isNot(contains('TextInput.hide')));
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }
  });

  group('O4 · PIN Shift\'s vector form on Stand / Desk opens in the top half',
      () {
    for (final w in [stand, desk]) {
      testWidgets(
          '$w, keyboard top 611: the name field and Save above the '
          'fold band', (tester) async {
        final ui = await _shiftForm(tester, w, 340);
        final fold = _geometry(tester).fold!;
        expect(
            FocusManager.instance.primaryFocus?.debugLabel, 'pin_shift_name');
        expect(_rect(tester, 'pin_shift_name').bottom,
            lessThanOrEqualTo(fold.top));
        await tester.ensureVisible(byId('pin_shift_vector_save').last);
        await tester.pump();
        final save = _rect(tester, 'pin_shift_vector_save');
        expect(save.top, greaterThanOrEqualTo(0));
        expect(save.bottom, lessThanOrEqualTo(fold.top));
        expect(_hittable(tester, byId('pin_shift_vector_save')), isTrue);
        expect(tester.takeException(), isNull);
        await finish(tester, ui);
      });
    }
  });
}
